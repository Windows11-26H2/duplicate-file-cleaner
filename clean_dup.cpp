#define NOMINMAX
#ifdef _WIN32
#include <windows.h>
#include <wincrypt.h>
#include <tlhelp32.h>
#endif
#include <filesystem>
#include <iostream>
#include <string>
#include <vector>
#include <map>
#include <regex>
#include <algorithm>
#include <cstdint>
#include <ctime>
#include <cstdio>
#include <cstdlib>
#include <cwctype>
#ifndef _WIN32
#include <clocale>
#include <sys/stat.h>
#endif

namespace fs = std::filesystem;

// ================= 基础工具 =================
static std::string u8s(const fs::path& p) { return p.u8string(); }

static std::string lowerAscii(std::string s) {
    for (auto& c : s) if (c >= 'A' && c <= 'Z') c = (char)(c - 'A' + 'a');
    return s;
}

static std::string trimAscii(std::string s) {
    while (!s.empty() && (s.front() == ' ' || s.front() == '\t')) s.erase(s.begin());
    while (!s.empty() && (s.back() == ' ' || s.back() == '\t' || s.back() == '\r')) s.pop_back();
    return s;
}

static std::string normalizeParen(std::string s) {
    auto repl = [](std::string& str, const std::string& from, const std::string& to) {
        size_t pos = 0;
        while ((pos = str.find(from, pos)) != std::string::npos) {
            str.replace(pos, from.size(), to);
            pos += to.size();
        }
    };
    repl(s, "\xEF\xBC\x88", "(");
    repl(s, "\xEF\xBC\x89", ")");
    return s;
}

static std::string humanSize(uintmax_t b) {
    char buf[64];
    if (b >= 1024ULL * 1024 * 1024)
        snprintf(buf, sizeof(buf), "%.2f GB", (double)b / (1024.0 * 1024 * 1024));
    else if (b >= 1024ULL * 1024)
        snprintf(buf, sizeof(buf), "%.2f MB", (double)b / (1024.0 * 1024));
    else if (b >= 1024ULL)
        snprintf(buf, sizeof(buf), "%.1f KB", (double)b / 1024.0);
    else
        snprintf(buf, sizeof(buf), "%llu B", (unsigned long long)b);
    return std::string(buf);
}

static size_t displayWidth(const std::string& utf8) {
    size_t w = 0;
    for (size_t i = 0; i < utf8.size();) {
        unsigned char c = (unsigned char)utf8[i];
        if (c < 0x80) { w += 1; i += 1; }
        else if ((c >> 5) == 0x6) { w += 1; i += 2; }
        else if ((c >> 4) == 0xE) { w += 2; i += 3; }
        else { w += 2; i += 4; }
    }
    return w;
}

static void padRight(const std::string& s, size_t width) {
    std::cout << s;
    size_t w = displayWidth(s);
    if (w < width) std::cout << std::string(width - w, ' ');
    else std::cout << "  ";
}


// 文件修改时间
static bool fileMTime(const fs::path& p, time_t& t) {
#ifdef _WIN32
    WIN32_FILE_ATTRIBUTE_DATA d;
    if (!GetFileAttributesExW(p.wstring().c_str(), GetFileExInfoStandard, &d)) return false;
    ULARGE_INTEGER u;
    u.LowPart = d.ftLastWriteTime.dwLowDateTime;
    u.HighPart = d.ftLastWriteTime.dwHighDateTime;
    if (u.QuadPart == 0) return false;
    t = (time_t)((u.QuadPart / 10000000ULL) - 11644473600ULL);
    return true;
#else
    struct stat st;
    if (stat(u8s(p).c_str(), &st) != 0) return false;
    t = st.st_mtime;
    return true;
#endif
}

static std::string fmtTime(time_t t) {
    if (t <= 0) return "时间未知";
    std::tm tm{};
#ifdef _WIN32
    localtime_s(&tm, &t);
#else
    localtime_r(&t, &tm);
#endif
    char b[32];
    strftime(b, sizeof(b), "%Y-%m-%d %H:%M", &tm);
    return std::string(b);
}

// 检测 Blender 是否正在运行（运行时禁止改动 .blend / .blend1）
#ifdef _WIN32
static bool isBlenderRunning() {
    HANDLE snap = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
    if (snap == INVALID_HANDLE_VALUE) return false;
    PROCESSENTRY32W pe;
    pe.dwSize = sizeof(pe);
    bool found = false;
    if (Process32FirstW(snap, &pe)) {
        do {
            std::wstring n = pe.szExeFile;
            for (auto& c : n) c = (wchar_t)towlower(c);
            if (n == L"blender.exe") { found = true; break; }
        } while (Process32NextW(snap, &pe));
    }
    CloseHandle(snap);
    return found;
}
#else
static bool isBlenderRunning() {
    FILE* f = popen("pgrep -x blender 2>/dev/null", "r");
    if (!f) return false;
    char buf[64];
    bool found = fgets(buf, sizeof(buf), f) != nullptr;
    pclose(f);
    return found;
}
#endif

// ================= SHA-256 =================
#ifdef _WIN32
static bool sha256File(const fs::path& p, std::string& hexOut) {
    HANDLE h = CreateFileW(p.wstring().c_str(), GENERIC_READ,
                           FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                           nullptr, OPEN_EXISTING,
                           FILE_FLAG_SEQUENTIAL_SCAN, nullptr);
    if (h == INVALID_HANDLE_VALUE) return false;

    HCRYPTPROV prov = 0;
    HCRYPTHASH hash = 0;
    bool ok = false;
    if (CryptAcquireContext(&prov, nullptr, nullptr, PROV_RSA_AES, CRYPT_VERIFYCONTEXT)) {
        if (CryptCreateHash(prov, CALG_SHA_256, 0, 0, &hash)) {
            std::vector<unsigned char> buf(1 << 20);
            DWORD read = 0;
            bool good = true;
            while (ReadFile(h, buf.data(), (DWORD)buf.size(), &read, nullptr) && read > 0) {
                if (!CryptHashData(hash, buf.data(), read, 0)) { good = false; break; }
            }
            if (good) {
                BYTE digest[32];
                DWORD len = sizeof(digest);
                if (CryptGetHashParam(hash, HP_HASHVAL, digest, &len, 0)) {
                    char tmp[8];
                    hexOut.clear();
                    for (DWORD i = 0; i < len; ++i) {
                        snprintf(tmp, sizeof(tmp), "%02x", digest[i]);
                        hexOut += tmp;
                    }
                    ok = true;
                }
            }
            CryptDestroyHash(hash);
        }
        CryptReleaseContext(prov, 0);
    }
    CloseHandle(h);
    return ok;
}
#else
// 仅用于本机（Linux）测试逻辑，Windows 版走上面的 CryptoAPI
static bool sha256File(const fs::path& p, std::string& hexOut) {
    std::string cmd = "sha256sum -- '" + u8s(p) + "' 2>/dev/null";
    FILE* f = popen(cmd.c_str(), "r");
    if (!f) return false;
    char buf[128];
    bool ok = false;
    if (fgets(buf, sizeof(buf), f)) {
        std::string s(buf);
        size_t sp = s.find(' ');
        if (sp == 64) { hexOut = s.substr(0, 64); ok = true; }
    }
    pclose(f);
    return ok;
}
#endif

// ================= 识别规则 =================
static const std::regex reParen("^(.*?)\\s*[((]\\s*(\\d+)\\s*[))]\\s*$");
static const std::regex reCopy("^(.*?)\\s*[-—–_]?\\s*副本\\s*$");

static bool stripDupMark(const std::string& stemUtf8, std::string& base) {
    std::string s = normalizeParen(stemUtf8);
    std::smatch m;
    if (std::regex_match(s, m, reParen)) { base = trimAscii(m[1].str()); return !base.empty(); }
    if (std::regex_match(s, m, reCopy))  { base = trimAscii(m[1].str()); return !base.empty(); }
    return false;
}

static const char* kBackupPrefix = "_疑似重复_备份";

// ================= 数据结构 =================
struct FileRec { fs::path path; uintmax_t size; };

struct DupItem {         // A 组：编号副本
    fs::path file, origin;
    uintmax_t size, originSize;
    bool sameContent;    // SHA-256 一致
    bool hashFailed;
};

struct BlendItem {       // B 组：.blend1 备份
    fs::path file, origin;
    uintmax_t size, originSize;
    bool originExists;
    bool mtOk = false;
    time_t mtBackup = 0;   // .blend1 的修改时间
    time_t mtOrigin = 0;   // .blend 的修改时间
};

// ================= 扫描 =================
static void collectFiles(const fs::path& root, bool recursive,
                         std::vector<FileRec>& out, int depth = 0) {
    if (depth > 64) return;
    std::error_code ec;
    fs::directory_iterator it(root, fs::directory_options::skip_permission_denied, ec);
    if (ec) return;
    for (; it != fs::directory_iterator(); it.increment(ec)) {
        if (ec) break;
        std::string name = u8s(it->path().filename());
        if (name.rfind(kBackupPrefix, 0) == 0) continue;
        std::error_code e2;
        if (it->is_directory(e2)) {
            if (recursive) collectFiles(it->path(), true, out, depth + 1);
        } else if (it->is_regular_file(e2)) {
            std::error_code e3;
            uintmax_t sz = fs::file_size(it->path(), e3);
            out.push_back({it->path(), e3 ? 0 : sz});
        }
    }
}

static std::string indexKey(const fs::path& dir, const std::string& nameUtf8) {
    return lowerAscii(u8s(dir)) + "|" + lowerAscii(nameUtf8);
}

static std::string baseNameOf(const std::string& fn, std::string& stem, std::string& ext) {
    size_t dot = fn.find_last_of('.');
    if (dot == std::string::npos || dot == 0) { stem = fn; ext.clear(); }
    else { stem = fn.substr(0, dot); ext = fn.substr(dot); }
    return stem + ext;
}

// ================= 备份目录 =================
static fs::path makeBackupDir(const fs::path& root) {
    std::time_t t = std::time(nullptr);
    std::tm tm{};
#ifdef _WIN32
    localtime_s(&tm, &t);
#else
    localtime_r(&t, &tm);
#endif
    char ts[32];
    snprintf(ts, sizeof(ts), "%04d%02d%02d_%02d%02d%02d",
             tm.tm_year + 1900, tm.tm_mon + 1, tm.tm_mday,
             tm.tm_hour, tm.tm_min, tm.tm_sec);
    std::string name = std::string(kBackupPrefix) + "_" + ts;
#ifdef _WIN32
    int len = MultiByteToWideChar(CP_UTF8, 0, name.c_str(), (int)name.size(), nullptr, 0);
    std::wstring w(len, 0);
    MultiByteToWideChar(CP_UTF8, 0, name.c_str(), (int)name.size(), w.data(), len);
    fs::path dir = root / fs::path(w);
#else
    fs::path dir = root / name;
#endif
    std::error_code ec;
    fs::create_directories(dir, ec);
    return dir;
}

static fs::path uniqueTarget(const fs::path& dir, const fs::path& src) {
    fs::path t = dir / src.filename();
    std::error_code ec;
    if (!fs::exists(t, ec)) return t;
    std::string fn = u8s(src.filename());
    std::string stem, ext;
    size_t dot = fn.find_last_of('.');
    if (dot == std::string::npos || dot == 0) { stem = fn; ext.clear(); }
    else { stem = fn.substr(0, dot); ext = fn.substr(dot); }
    for (int i = 2; i < 1000; ++i) {
        fs::path cand = dir / (stem + "_" + std::to_string(i) + ext);
        std::error_code e2;
        if (!fs::exists(cand, e2)) return cand;
    }
    return t;
}

// ================= 主流程 =================
static int run(const std::vector<fs::path>& rawArgs, const fs::path& exeDir) {
#if defined(_WIN32)
    SetConsoleOutputCP(CP_UTF8);
    SetConsoleTitleW(L"重复文件清理器");
#endif
    bool recursive = false, hardDelete = false;
    fs::path target;

    for (size_t i = 1; i < rawArgs.size(); ++i) {
        std::string a = lowerAscii(u8s(rawArgs[i]));
        if (a == "-r" || a == "--recursive" || a == "/s") recursive = true;
        else if (a == "--delete") hardDelete = true;
        else if (!a.empty() && a[0] == '-') { /* ignore */ }
        else target = rawArgs[i];
    }

    std::cout << "\n================ 重复文件清理器 v2 ================\n";
    std::cout << "判定标准：文件名编号 + 同目录原件 + SHA-256 内容比对\n";
    std::cout << "另外识别：Blender 自动备份 .blend1（仅当同名 .blend 存在时才可清）\n";
    std::cout << "安全机制：默认只预览；执行默认移入备份文件夹，可撤回。\n";
    std::cout << "===================================================\n\n";

    if (target.empty()) {
#ifdef _WIN32
        if (!exeDir.empty())
            std::cout << "提示：什么都不填直接回车 = 清理本程序所在的文件夹\n";
#endif
        std::cout << "请输入要清理的文件夹路径（也可把文件夹拖到本程序图标上）：\n> ";
        std::string line;
        if (!std::getline(std::cin, line)) return 0;
        line = trimAscii(line);
        if (line.empty()) target = exeDir;
        if (target.empty()) { std::cout << "未输入路径，已退出。\n"; return 0; }
        if (!line.empty()) {
            if (line.size() >= 2 && line.front() == '"' && line.back() == '"')
                line = line.substr(1, line.size() - 2);
#ifdef _WIN32
            int len = MultiByteToWideChar(CP_UTF8, 0, line.c_str(), (int)line.size(), nullptr, 0);
            std::wstring w(len, 0);
            MultiByteToWideChar(CP_UTF8, 0, line.c_str(), (int)line.size(), w.data(), len);
            target = fs::path(w);
#else
            target = fs::path(line);
#endif
        }
    }

    std::error_code ec;
    if (fs::is_regular_file(target, ec)) target = target.parent_path();
    if (!fs::exists(target, ec) || !fs::is_directory(target, ec)) {
        std::cout << "✘ 路径不存在或不是文件夹：" << u8s(target) << "\n\n按回车键退出…";
        std::cin.get();
        return 1;
    }

    std::cout << "目录：" << u8s(fs::absolute(target, ec)) << "\n";
    std::cout << "范围：" << (recursive ? "含全部子文件夹" : "仅当前文件夹") << "\n";
    std::cout << "扫描中…\n\n";

    std::vector<FileRec> files;
    collectFiles(target, recursive, files);

    bool blenderRun = isBlenderRunning();
    if (blenderRun) {
        std::cout << "⚠ 检测到 Blender 正在运行：与 .blend / .blend1 相关的清理和改名已自动禁用。\n";
        std::cout << "   请先保存工程并完全退出 Blender，再运行本程序。\n\n";
    }

    std::map<std::string, FileRec> index;
    for (auto& f : files)
        index[indexKey(f.path.parent_path(), u8s(f.path.filename()))] = f;

    // ---- A 组：编号副本（内容校验）----
    std::vector<DupItem> dupList;
    std::map<std::string, std::string> hashCache;   // absPath -> sha256

    auto getHash = [&](const fs::path& p, bool& failed) -> std::string {
        std::string key = u8s(p);
        auto it = hashCache.find(key);
        if (it != hashCache.end()) { failed = it->second.empty(); return it->second; }
        std::string h;
        bool ok = sha256File(p, h);
        hashCache[key] = ok ? h : std::string();
        failed = !ok;
        return h;
    };

    for (auto& f : files) {
        std::string fn = u8s(f.path.filename());
        std::string stem, ext;
        baseNameOf(fn, stem, ext);
        if (lowerAscii(ext) == ".blend1") continue;   // 归入 B 组

        std::string base;
        if (!stripDupMark(stem, base)) continue;

        auto it = index.find(indexKey(f.path.parent_path(), base + ext));
        if (it == index.end()) continue;
        if (it->second.path == f.path) continue;

        DupItem d;
        d.file = f.path; d.origin = it->second.path;
        d.size = f.size; d.originSize = it->second.size;
        d.sameContent = false; d.hashFailed = false;

        if (d.size == d.originSize) {
            bool f1 = false, f2 = false;
            std::string h1 = getHash(f.path, f1);
            std::string h2 = getHash(it->second.path, f2);
            d.hashFailed = f1 || f2;
            d.sameContent = (!d.hashFailed && h1 == h2);
        }
        dupList.push_back(d);
    }

    // ---- B 组：.blend1 备份 ----
    std::vector<BlendItem> blendList;
    size_t blendNoOrigin = 0;
    for (auto& f : files) {
        std::string fn = u8s(f.path.filename());
        std::string stem, ext;
        baseNameOf(fn, stem, ext);
        if (lowerAscii(ext) != ".blend1") continue;

        BlendItem b;
        b.file = f.path; b.size = f.size; b.originExists = false; b.originSize = 0;
        auto it = index.find(indexKey(f.path.parent_path(), stem + ".blend"));
        if (it != index.end() && it->second.path != f.path) {
            b.origin = it->second.path;
            b.originSize = it->second.size;
            b.originExists = true;
        } else {
            ++blendNoOrigin;
        }
        time_t t1 = 0, t2 = 0;
        bool ok1 = fileMTime(b.file, t1);
        b.mtOk = ok1;
        b.mtBackup = ok1 ? t1 : 0;
        if (b.originExists && fileMTime(b.origin, t2)) b.mtOrigin = t2;
        blendList.push_back(b);
    }

    // ---- 排序 ----
    std::sort(dupList.begin(), dupList.end(), [](const DupItem& a, const DupItem& b) {
        if (a.sameContent != b.sameContent) return a.sameContent > b.sameContent;
        return u8s(a.file.filename()) < u8s(b.file.filename());
    });
    std::sort(blendList.begin(), blendList.end(), [](const BlendItem& a, const BlendItem& b) {
        if (a.originExists != b.originExists) return a.originExists > b.originExists;
        return u8s(a.file.filename()) < u8s(b.file.filename());
    });

    size_t dupSafe = 0, dupDiff = 0, dupNoHash = 0;
    uintmax_t dupSafeBytes = 0;
    for (auto& d : dupList) {
        if (d.sameContent) { ++dupSafe; dupSafeBytes += d.size; }
        else if (d.hashFailed) ++dupNoHash;
        else ++dupDiff;
    }
    size_t blendSafe = 0;
    uintmax_t blendSafeBytes = 0;
    for (auto& b : blendList) if (b.originExists) { ++blendSafe; blendSafeBytes += b.size; }

    if (dupList.empty() && blendList.empty()) {
        std::cout << "✔ 共扫描 " << files.size() << " 个文件，没有发现可清理的副本。\n";
        std::cout << "\n按回车键退出…";
        std::cin.get();
        return 0;
    }

    // ---- 输出 A 组 ----
    std::cout << "扫描 " << files.size() << " 个文件。\n\n";
    if (!dupList.empty()) {
        std::cout << "【A】编号副本（同名原件 + SHA-256 校验）\n";
        std::cout << "----------------------------------------------------------------------\n";
        for (size_t i = 0; i < dupList.size(); ++i) {
            auto& d = dupList[i];
            char idx[32];
            snprintf(idx, sizeof(idx), " [%2d] ", (int)(i + 1));
            std::cout << idx;
            padRight(u8s(d.file.filename()), 38);
            padRight(humanSize(d.size), 11);
            if (d.sameContent) std::cout << "✔ 内容完全相同，可清理";
            else if (d.hashFailed) std::cout << "⚠ 无法读取校验，保留";
            else std::cout << "✘ 同名但内容不同，保留";
            std::cout << "\n      原件：" << u8s(d.origin.filename()) << "\n";
        }
        std::cout << "----------------------------------------------------------------------\n";
        std::cout << "A 组共 " << dupList.size() << " 个：内容相同 " << dupSafe
                  << " 个（可释放 " << humanSize(dupSafeBytes) << "）";
        if (dupDiff) std::cout << "，内容不同 " << dupDiff << " 个（不动）";
        if (dupNoHash) std::cout << "，无法校验 " << dupNoHash << " 个（不动）";
        std::cout << "\n\n";
    }

    // ---- 输出 B 组 ----
    if (!blendList.empty()) {
        std::cout << "【B】Blender 自动备份 .blend1（仅在同目录存在 .blend 时才算可清理）\n";
        std::cout << "----------------------------------------------------------------------\n";
        for (size_t i = 0; i < blendList.size(); ++i) {
            auto& b = blendList[i];
            char idx[32];
            snprintf(idx, sizeof(idx), " [%2d] ", (int)(i + 1));
            std::cout << idx;
            padRight(u8s(b.file.filename()), 34);
            padRight(humanSize(b.size), 10);
            padRight(fmtTime(b.mtBackup), 18);
            if (b.originExists) {
                bool originNewer = b.mtOrigin >= b.mtBackup;
                std::cout << "✔ 可清理（.blend " << fmtTime(b.mtOrigin)
                          << (originNewer ? " 更新" : " 更旧") << "）";
            } else {
                std::cout << "⚠ 无 .blend 可改名恢复";
            }
            std::cout << "\n";
        }
        std::cout << "----------------------------------------------------------------------\n";
        std::cout << "B 组共 " << blendList.size() << " 个：可清理 " << blendSafe
                  << " 个（可释放 " << humanSize(blendSafeBytes) << "）";
        if (blendNoOrigin) std::cout << "，无 .blend 原件跳过 " << blendNoOrigin << " 个";
        std::cout << "\n\n";
    }

    std::cout << "汇总：可清理 " << (dupSafe + blendSafe) << " 个文件，共可释放 "
              << humanSize(dupSafeBytes + blendSafeBytes) << "\n\n";

    std::cout << "选择操作：\n";
    std::cout << "  1 = 只看不动，退出\n";
    std::cout << "  2 = 【推荐】清理 A 组内容相同的副本 + B 组可清 .blend1，移入备份夹\n";
    std::cout << (hardDelete ? "  3 = 同上，但直接删除（不可恢复）\n"
                             : "  3 = 同上，但直接删除（不进回收站）\n");
    std::cout << "  4 = 只清理 B 组 .blend1，移入备份夹\n";
    std::cout << "  5 = 【恢复】把孤儿 .blend1 改名成 .blend（无 .blend 且 Blender 未运行时才执行）\n";
    std::cout << "输入 1/2/3/4/5 并回车 > ";

    std::string ans;
    if (!std::getline(std::cin, ans)) return 0;
    int choice = ans.empty() ? 1 : atoi(ans.c_str());
    if (choice < 1 || choice > 5) choice = 1;
    if (choice == 1) { std::cout << "已取消，未做任何修改。\n"; return 0; }

    // ---- 选项 5：恢复 .blend1 → .blend（严守两条红线）----
    if (choice == 5) {
        if (blendList.empty()) { std::cout << "没有发现 .blend1，无需恢复。\n"; return 0; }

        if (blenderRun) {
            std::cout << "\n✘ Blender 正在运行，按安全规则不做任何改名。\n";
            std::cout << "  请先在 Blender 里保存工程并完全退出，再重新运行本程序。\n";
            std::cout << "\n按回车键退出…";
            std::cin.get();
            return 0;
        }

        std::vector<BlendItem*> orphan, withOrigin;
        for (auto& b : blendList) (b.originExists ? withOrigin : orphan).push_back(&b);

        if (withOrigin.size())
            std::cout << "\n跳过 " << withOrigin.size()
                      << " 个已有 .blend 的备份：.blend 才是最后保存的最新版本，不改动。\n";

        if (orphan.empty()) {
            std::cout << "\n✔ 没有孤儿 .blend1（每个 .blend1 都有对应的 .blend），按规则不恢复。\n";
            std::cout << "\n按回车键退出…";
            std::cin.get();
            return 0;
        }

        std::cout << "\n恢复计划：把 " << orphan.size()
                  << " 个孤儿 .blend1 直接改名成 .blend（不涉及删除）\n";
        for (auto* b : orphan)
            std::cout << "  · " << u8s(b->file.filename()) << "  →  "
                      << u8s(b->file.stem().string() + ".blend") << "\n";

        std::cout << "\n输入 y 回车执行恢复，其他任意内容取消 > ";
        std::string ok;
        if (!std::getline(std::cin, ok)) return 0;
        if (ok.empty() || (ok[0] != 'y' && ok[0] != 'Y')) {
            std::cout << "已取消，未做任何修改。\n";
            return 0;
        }

        size_t done = 0;
        std::vector<std::string> fails;
        for (auto* b : orphan) {
            fs::path tgt = b->file.parent_path() / (b->file.stem().string() + ".blend");
            std::error_code ec2;
            if (fs::exists(tgt, ec2)) { fails.push_back(u8s(tgt.filename()) + " 已存在，跳过"); continue; }
            std::error_code e;
            fs::rename(b->file, tgt, e);
            if (e) fails.push_back(u8s(b->file.filename()) + " 改名失败 → " + e.message());
            else ++done;
        }

        std::cout << "\n✔ 恢复完成：成功 " << done << " 个";
        if (!fails.empty()) std::cout << "，失败 " << fails.size() << " 个";
        std::cout << "\n";
        for (auto& f : fails) std::cout << "  · " << f << "\n";
        std::cout << "\n按回车键退出…";
        std::cin.get();
        return 0;
    }

    bool onlyBlend = (choice == 4);
    bool del = (choice == 3);

    std::vector<fs::path> todo;
    if (!onlyBlend)
        for (auto& d : dupList) if (d.sameContent) todo.push_back(d.file);
    if (!blenderRun)
        for (auto& b : blendList) if (b.originExists) todo.push_back(b.file);
    else if (onlyBlend) {
        std::cout << "\n✘ Blender 正在运行，本次不处理任何 .blend1。请退出 Blender 后重试。\n";
        return 0;
    }

    if (todo.empty()) { std::cout << "没有可清理的文件，已退出。\n"; return 0; }

    uintmax_t willBytes = 0;
    for (auto& p : todo) { std::error_code e; auto s = fs::file_size(p, e); if (!e) willBytes += s; }

    std::cout << "\n确认执行：将" << (del ? "【直接删除】" : "移动到备份夹") << " "
              << todo.size() << " 个文件，释放 " << humanSize(willBytes) << "\n";
    std::cout << "输入 y 回车确认，其他任意内容取消 > ";
    std::string ok;
    if (!std::getline(std::cin, ok)) return 0;
    if (ok.empty() || (ok[0] != 'y' && ok[0] != 'Y')) {
        std::cout << "已取消，未做任何修改。\n";
        return 0;
    }

    fs::path backupDir;
    if (!del) backupDir = makeBackupDir(target);

    size_t done = 0;
    std::vector<std::string> fails;
    for (auto& p : todo) {
        std::error_code e;
        if (del) fs::remove(p, e);
        else {
            fs::path dest = uniqueTarget(backupDir, p);
            fs::rename(p, dest, e);
        }
        if (e) fails.push_back(u8s(p.filename()) + "  →  " + e.message());
        else ++done;
    }

    std::cout << "\n✔ 完成：成功 " << done << " 个";
    if (!fails.empty()) std::cout << "，失败 " << fails.size() << " 个";
    std::cout << "\n";
    if (!fails.empty()) {
        std::cout << "失败清单（文件可能正被打开，或权限不足）：\n";
        for (auto& s : fails) std::cout << "  · " << s << "\n";
    }
    if (!del && done > 0)
        std::cout << "\n备份位置（确认无误后可自行删除该文件夹）：\n  " << u8s(backupDir) << "\n";

    std::cout << "\n按回车键退出…";
    std::cin.get();
    return 0;
}

#ifdef _WIN32
int wmain(int argc, wchar_t** argv) {
    std::vector<fs::path> args;
    fs::path exeDir;
    for (int i = 0; i < argc; ++i) args.push_back(fs::path(argv[i]));
    wchar_t buf[MAX_PATH];
    if (GetModuleFileNameW(nullptr, buf, MAX_PATH)) exeDir = fs::path(buf).parent_path();
    return run(args, exeDir);
}
#else
int main(int argc, char** argv) {
    setlocale(LC_ALL, "C.utf8");
    std::vector<fs::path> args;
    for (int i = 0; i < argc; ++i) args.push_back(fs::path(argv[i]));
    return run(args, fs::path());
}
#endif
