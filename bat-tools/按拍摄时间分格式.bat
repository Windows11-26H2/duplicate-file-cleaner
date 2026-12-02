@echo off
setlocal EnableExtensions EnableDelayedExpansion
title 按格式+拍摄时间整理（仅移动）
color 0B

echo ==================================================================================
echo    按格式 + 拍摄时间整理 —— 只移动，不复制
echo ----------------------------------------------------------------------------------
echo    拖入：文件（可多个）或文件夹（只取其顶层文件）。
echo    结构：父级\2024\03\15\上午\jpg    即 年\月\日\上午或下午\扩展名
echo    时间：优先读照片/视频的「拍摄时间」（EXIF / 媒体元数据）；
echo          读不到拍摄时间的（pdf、docx、压缩包等）按文件修改/创建时间中较早的一天。
echo    流程：先调用 tree 画预览，按 Y 确认才动手；重名自动加 (1)(2)，不覆盖；
echo          隐藏文件和系统文件默认跳过。
echo ==================================================================================
echo.

if "%~1"=="" goto :NoArg

set "LIST=%TEMP%\shot_sort_%RANDOM%%RANDOM%.txt"
type nul > "%LIST%"
for %%F in (%*) do (
    set "ONE=%%~F"
    echo !ONE!>>"%LIST%"
)
set "SHOTLIST=%LIST%"

%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "$s=(Get-Content -LiteralPath '%~f0' -Encoding Default) -join [char]10; iex ($s -replace '(?s)^.*?#PSSTART#\r?\n','')"

del "%LIST%" 2>nul
goto :End

:NoArg
echo 请把要整理的文件或文件夹拖到本程序图标上再运行（可一次拖多个）。
goto :End

:End
echo.
echo 按任意键退出 ...
pause >nul
endlocal
exit /b 0

#PSSTART#
$ErrorActionPreference = 'SilentlyContinue'
try { [Console]::OutputEncoding = [System.Text.Encoding]::GetEncoding(936) } catch {}
Add-Type -AssemblyName System.Drawing | Out-Null

$imgExts = @('.jpg', '.jpeg', '.png', '.tif', '.tiff', '.heic', '.heif')
$mediaExts = @('.mp4', '.mov', '.m4v', '.avi', '.mkv', '.mts', '.m2ts', '.3gp', '.wmv', '.mpg', '.mpeg', '.dng', '.cr2', '.cr3', '.nef', '.arw', '.orf', '.raf', '.rw2', '.webp')

$script:shell = $null
try { $script:shell = New-Object -ComObject Shell.Application } catch { $script:shell = $null }
$script:ns = @{}

function Get-ShotTime([string]$path) {
    $ext = [System.IO.Path]::GetExtension($path).ToLower()
    $isImg = $imgExts -contains $ext
    $isMedia = $mediaExts -contains $ext
    if ((-not $isImg) -and (-not $isMedia)) { return $null }

    if ($isImg) {
        $img = $null
        try {
            $img = [System.Drawing.Image]::FromFile($path)
            $pi = $img.GetPropertyItem(0x9003)
            if ($pi -ne $null) {
                $raw = [System.Text.Encoding]::ASCII.GetString($pi.Value).TrimEnd([char]0).Trim()
                if ($raw.Length -ge 10) {
                    $raw = $raw -replace '-', ':'
                    $datePart = $raw.Substring(0, 10)
                    if ($raw.Length -ge 19) { $timePart = $raw.Substring(11, 8) } else { $timePart = '00:00:00' }
                    try {
                        $r = [datetime]::ParseExact(($datePart + ' ' + $timePart), 'yyyy:MM:dd HH:mm:ss', $null)
                        return $r
                    } catch {}
                }
            }
        } catch {}
        finally { if ($img -ne $null) { $img.Dispose() } }
    }

    if ($script:shell -ne $null) {
        try {
            $d = [System.IO.Path]::GetDirectoryName($path)
            if (-not $script:ns.ContainsKey($d)) { $script:ns[$d] = $script:shell.Namespace($d) }
            $item = $script:ns[$d].ParseName([System.IO.Path]::GetFileName($path))
            if ($item -ne $null) {
                $v = $item.ExtendedProperty('System.Photo.DateTaken')
                if (-not $v) { $v = $item.ExtendedProperty('System.Media.DateEncoded') }
                if ($v) {
                    try { return [datetime]$v } catch {}
                }
            }
        } catch {}
    }
    return $null
}

$listFile = $env:SHOTLIST
$inputs = @(Get-Content -LiteralPath $listFile -Encoding Default | Where-Object { $_.Trim() -ne '' })

$targets = @()
$skipHidden = 0
$notFound = 0
foreach ($one in $inputs) {
    $p = $one.Trim()
    if (-not (Test-Path -LiteralPath $p)) { $notFound++; continue }
    $it = Get-Item -LiteralPath $p -Force
    if ($it.PSIsContainer) {
        foreach ($kid in @(Get-ChildItem -LiteralPath $p -Force | Where-Object { -not $_.PSIsContainer })) {
            if ($kid.Attributes -band [System.IO.FileAttributes]::Hidden) { $skipHidden++; continue }
            if ($kid.Attributes -band [System.IO.FileAttributes]::System) { $skipHidden++; continue }
            $targets += $kid
        }
    } else {
        if ($it.Attributes -band [System.IO.FileAttributes]::Hidden) { $skipHidden++; continue }
        if ($it.Attributes -band [System.IO.FileAttributes]::System) { $skipHidden++; continue }
        $targets += $it
    }
}

$seen = @{}
$uniq = @()
foreach ($t in $targets) {
    if ($t.FullName -ne $null -and -not $seen.ContainsKey($t.FullName)) {
        $seen[$t.FullName] = 1
        $uniq += $t
    }
}

if ($uniq.Count -eq 0) {
    Write-Host '没有可以整理的文件。'
    exit
}

Write-Host ('正在读取 ' + $uniq.Count + ' 个文件的拍摄时间，数量多时请稍候 ...')
$plan = New-Object System.Collections.ArrayList
$shotCount = 0
$fileTimeCount = 0
$i = 0
foreach ($f in $uniq) {
    $i++
    if (($i % 20) -eq 0) { Write-Host ("`r   已分析 " + $i + ' / ' + $uniq.Count + '   ') -NoNewline }

    $dt = Get-ShotTime $f.FullName
    if ($dt -eq $null) {
        if ($f.LastWriteTime -lt $f.CreationTime) { $dt = $f.LastWriteTime } else { $dt = $f.CreationTime }
        $src = '文件时间'
        $fileTimeCount++
    } else {
        $src = '拍摄时间'
        $shotCount++
    }

    if ($dt.Hour -lt 12) { $ampm = '上午' } else { $ampm = '下午' }
    $ext = $f.Extension.TrimStart('.').ToLower()
    if ([string]::IsNullOrEmpty($ext)) { $ext = '无扩展名' }

    [void]$plan.Add([pscustomobject]@{
        Parent = $f.DirectoryName
        Year   = $dt.ToString('yyyy')
        Month  = $dt.ToString('MM')
        Day    = $dt.ToString('dd')
        Ampm   = $ampm
        Ext    = $ext
        Name   = $f.Name
        Full   = $f.FullName
        Src    = $src
    })
}
Write-Host "`r                                                    "

$script:keyNames = @('Year', 'Month', 'Day', 'Ampm', 'Ext')

function Show-Tree {
    param($objs, [string]$prefix, $keyIdx)
    $groups = @($objs | Group-Object $script:keyNames[$keyIdx] | Sort-Object Name)
    $n = $groups.Count
    for ($i = 0; $i -lt $n; $i++) {
        $g = $groups[$i]
        if ($i -eq ($n - 1)) { $br = '└─ '; $cp = $prefix + '    ' } else { $br = '├─ '; $cp = $prefix + '│   ' }
        $head = $prefix + $br + $g.Name
        if ($keyIdx -lt ($script:keyNames.Count - 1)) {
            Write-Host $head
            Show-Tree -objs $g.Group -prefix $cp -keyIdx ($keyIdx + 1)
        } else {
            Write-Host ($head + '    [' + $g.Count + ' 个]')
            $names = @($g.Group | ForEach-Object { $_.Name })
            $showCount = 3
            $shown = [Math]::Min($showCount, $names.Count)
            for ($j = 0; $j -lt $shown; $j++) {
                if (($j -eq ($shown - 1)) -and ($names.Count -le $showCount)) { $b2 = '└─ ' } else { $b2 = '├─ ' }
                Write-Host ($cp + $b2 + $names[$j])
            }
            if ($names.Count -gt $showCount) {
                Write-Host ($cp + '└─ … 另 ' + ($names.Count - $showCount) + ' 个')
            }
        }
    }
}

Write-Host ''
Write-Host '==== 目录预览：调用系统 tree 指令（在临时影子树上，不碰你的真实目录）===='

$parents = @($plan | Group-Object Parent | Sort-Object Name)
$tmpRoot = Join-Path $env:TEMP ('tree_prev_' + [guid]::NewGuid().ToString('N').Substring(0, 8))
$useFileTree = ($plan.Count -le 50)
$leafUsed = @{}

try {
    foreach ($pg in $parents) {
        $leaf = Split-Path $pg.Name -Leaf
        if ([string]::IsNullOrEmpty($leaf)) { $leaf = $pg.Name.Replace(':\', '盘') }
        if ($leafUsed.ContainsKey($leaf)) {
            $leafUsed[$leaf] = $leafUsed[$leaf] + 1
            $leaf = $leaf + '(' + $leafUsed[$leaf] + ')'
        } else { $leafUsed[$leaf] = 1 }
        $root = Join-Path $tmpRoot $leaf
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        foreach ($p in $pg.Group) {
            $td = Join-Path $root (Join-Path $p.Year (Join-Path $p.Month (Join-Path $p.Day (Join-Path $p.Ampm $p.Ext))))
            if (-not (Test-Path -LiteralPath $td)) { New-Item -ItemType Directory -Path $td -Force | Out-Null }
            if ($useFileTree) {
                $tf = Join-Path $td $p.Name
                if (-not (Test-Path -LiteralPath $tf)) { $null = New-Item -ItemType File -Path $tf -Force }
            }
        }
    }

    $treeExe = Join-Path $env:SystemRoot 'System32\tree.com'
    if (Test-Path -LiteralPath $treeExe) {
        if ($useFileTree) {
            $o1 = (& $treeExe $tmpRoot /f 2>&1 | Out-String)
        } else {
            $o1 = (& $treeExe $tmpRoot 2>&1 | Out-String)
        }
        Write-Host $o1.TrimEnd()
        Write-Host ''
        Write-Host '（以上是 tree 指令的真实输出，根路径为临时示意；实际会建在各文件所在的目录下）'
    } else {
        Write-Host '（未找到 tree.com，改用内置绘制）'
        foreach ($pg in $parents) {
            Write-Host ''
            Write-Host ('■ ' + $pg.Name + '    （' + $pg.Count + ' 个文件）')
            Show-Tree -objs $pg.Group -prefix '' -keyIdx 0
        }
    }
}
finally {
    if (Test-Path -LiteralPath $tmpRoot) { Remove-Item -LiteralPath $tmpRoot -Recurse -Force -ErrorAction SilentlyContinue }
}

if (-not $useFileTree) {
    Write-Host ''
    Write-Host '文件较多，上面只画了目录层；下面列出前 40 个文件的去向：'
    $n = 0
    foreach ($p in $plan) {
        if ($n -ge 40) { break }
        Write-Host ('   ' + $p.Year + '\' + $p.Month + '\' + $p.Day + '\' + $p.Ampm + '\' + $p.Ext + '\' + $p.Name)
        $n++
    }
    if ($plan.Count -gt 40) { Write-Host ('   …… 其余 ' + ($plan.Count - 40) + ' 个省略') }
}
$dirs = @{}
foreach ($p in $plan) {
    $td = Join-Path $p.Parent (Join-Path $p.Year (Join-Path $p.Month (Join-Path $p.Day (Join-Path $p.Ampm $p.Ext))))
    $dirs[$td] = 1
}

Write-Host ''
Write-Host '==== 汇总 ===='
Write-Host ('共 ' + $plan.Count + ' 个文件，将分到 ' + $dirs.Count + ' 个文件夹。')
Write-Host ('按拍摄时间归类 ' + $shotCount + ' 个；没有拍摄时间、按文件时间归类 ' + $fileTimeCount + ' 个。')
if ($skipHidden -gt 0) { Write-Host ('跳过隐藏/系统文件 ' + $skipHidden + ' 个。') }
if ($notFound -gt 0) { Write-Host ('有 ' + $notFound + ' 个输入路径不存在，已忽略。') }
Write-Host ''

$ans = Read-Host '确认按上面的结构移动？输入 Y 回车继续，其他任意输入取消'
if ($ans -ne 'Y' -and $ans -ne 'y') {
    Write-Host '已取消，未移动任何文件。'
    exit
}

$ok = 0
$mk = 0
$fail = 0
foreach ($p in $plan) {
    $td = Join-Path $p.Parent (Join-Path $p.Year (Join-Path $p.Month (Join-Path $p.Day (Join-Path $p.Ampm $p.Ext))))
    if (-not (Test-Path -LiteralPath $td)) {
        New-Item -ItemType Directory -Path $td -Force | Out-Null
        $mk++
    }
    $dest = Join-Path $td $p.Name
    if (Test-Path -LiteralPath $dest) {
        $bn = [System.IO.Path]::GetFileNameWithoutExtension($p.Name)
        $ext2 = [System.IO.Path]::GetExtension($p.Name)
        $k = 1
        do {
            $dest = Join-Path $td ($bn + ' (' + $k + ')' + $ext2)
            $k++
        } while (Test-Path -LiteralPath $dest)
    }
    try {
        Move-Item -LiteralPath $p.Full -Destination $dest -ErrorAction Stop
        $ok++
    } catch {
        $fail++
        Write-Host ('   [失败] ' + $p.Name + ' : ' + $_.Exception.Message)
    }
}

Write-Host ''
Write-Host ('完成：移动成功 ' + $ok + ' 个，新建文件夹 ' + $mk + ' 个，失败 ' + $fail + ' 个。')
