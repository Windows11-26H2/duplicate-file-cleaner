; 重复文件清理器 —— Windows 安装包脚本（NSIS 3，Unicode）
; 交叉编译环境：Linux + makensis 3.08

Unicode true

!include "MUI2.nsh"
!include "LogicLib.nsh"
!include "x64.nsh"
!include "FileFunc.nsh"

!define APPNAME      "重复文件清理器"
!define APPVER       "1.0.0"
!define PUBLISHER    "Windows11-26H2"
!define EXENAME      "重复文件清理器.exe"
!define REGKEY       "Software\DuplicateFileCleaner"
!define UNKEY        "Software\Microsoft\Windows\CurrentVersion\Uninstall\DuplicateFileCleaner"
!define SHELLKEY     "DuplicateFileCleaner"

Name "${APPNAME} ${APPVER}"
OutFile "DuplicateFileCleaner_Setup_v${APPVER}.exe"
InstallDir "$PROGRAMFILES64\DuplicateFileCleaner"
InstallDirRegKey HKLM "${REGKEY}" "InstallDir"
RequestExecutionLevel admin
SetCompressor /SOLID lzma
XPStyle on
BrandingText "${APPNAME} ${APPVER} · ${PUBLISHER}"

VIProductVersion "1.0.0.0"
VIAddVersionKey /LANG=2052 "ProductName"      "${APPNAME}"
VIAddVersionKey /LANG=2052 "FileDescription"  "${APPNAME} 安装程序"
VIAddVersionKey /LANG=2052 "FileVersion"      "${APPVER}"
VIAddVersionKey /LANG=2052 "ProductVersion"   "${APPVER}"
VIAddVersionKey /LANG=2052 "CompanyName"      "${PUBLISHER}"
VIAddVersionKey /LANG=2052 "LegalCopyright"   "MIT License"
VIAddVersionKey /LANG=2052 "OriginalFilename" "DuplicateFileCleaner_Setup_v${APPVER}.exe"

!define MUI_ICON   "icon.ico"
!define MUI_UNICON "icon.ico"
!define MUI_ABORTWARNING
!define MUI_WELCOMEPAGE_TITLE "安装 ${APPNAME} ${APPVER}"
!define MUI_WELCOMEPAGE_TEXT "这是一个单文件、免依赖的 Windows 命令行工具，按「文件名编号 + SHA-256 内容哈希」双重校验清理 (1)(2) 这类副本，并识别 Blender 的 .blend1 备份。$\r$\n$\r$\n默认只预览、不确认不处理，处理时也是移入备份夹而非直接删除。$\r$\n$\r$\n点「下一步」继续。"

!define MUI_LICENSEPAGE_TEXT_TOP "请阅读并接受许可协议（MIT）"
!define MUI_FINISHPAGE_TITLE "${APPNAME} 安装完成"
!define MUI_FINISHPAGE_TEXT "安装位置：$INSTDIR$\r$\n$\r$\n首次使用建议先选「1 只预览」，确认清单符合预期后再实际操作。"
!define MUI_FINISHPAGE_RUN "$INSTDIR\${EXENAME}"
!define MUI_FINISHPAGE_RUN_TEXT "立即运行 ${APPNAME}"

!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_LICENSE "..\LICENSE"
!insertmacro MUI_PAGE_COMPONENTS
!insertmacro MUI_PAGE_DIRECTORY
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH

!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES

!insertmacro MUI_LANGUAGE "SimpChinese"

Var SMenu
Var DTop
Var ShellDir
Var ShellBg
Var TrustCert

; ---------------- 安装 ----------------
Section "主程序（必需）" SEC_MAIN
  SectionIn RO
  SetOutPath "$INSTDIR"
  SetOverwrite on

  ${If} ${RunningX64}
    File /oname=${EXENAME} "..\bin\重复文件清理器.exe"
  ${Else}
    File /oname=${EXENAME} "..\bin\重复文件清理器_32位.exe"
  ${EndIf}

  File "..\README.md"
  File /oname=LICENSE.txt "..\LICENSE"
  SetOutPath "$INSTDIR\cert"
  File "..\cert\自签名证书.cer"
  SetOutPath "$INSTDIR"

  WriteRegStr HKLM "${REGKEY}" "InstallDir" "$INSTDIR"
  WriteRegStr HKLM "${REGKEY}" "Version" "${APPVER}"

  ; 卸载信息（控制面板「程序和功能」）
  WriteRegStr   HKLM "${UNKEY}" "DisplayName"     "${APPNAME}"
  WriteRegStr   HKLM "${UNKEY}" "DisplayVersion"  "${APPVER}"
  WriteRegStr   HKLM "${UNKEY}" "Publisher"       "${PUBLISHER}"
  WriteRegStr   HKLM "${UNKEY}" "DisplayIcon"     "$INSTDIR\${EXENAME},0"
  WriteRegStr   HKLM "${UNKEY}" "InstallLocation" "$INSTDIR"
  WriteRegStr   HKLM "${UNKEY}" "UninstallString" '"$INSTDIR\uninst.exe"'
  WriteRegStr   HKLM "${UNKEY}" "QuietUninstallString" '"$INSTDIR\uninst.exe" /S'
  WriteRegDWORD HKLM "${UNKEY}" "NoModify" 1
  WriteRegDWORD HKLM "${UNKEY}" "NoRepair" 1

  ${GetSize} "$INSTDIR" "/S=0K" $0 $1 $2
  IntFmt $0 "0x%08X" $0
  WriteRegDWORD HKLM "${UNKEY}" "EstimatedSize" "$0"

  WriteUninstaller "$INSTDIR\uninst.exe"
SectionEnd

Section "开始菜单快捷方式" SEC_SMENU
  StrCpy $SMenu 1
  CreateDirectory "$SMPROGRAMS\${APPNAME}"
  CreateShortCut "$SMPROGRAMS\${APPNAME}\${APPNAME}.lnk" "$INSTDIR\${EXENAME}" "" "$INSTDIR\${EXENAME}" 0
  CreateShortCut "$SMPROGRAMS\${APPNAME}\使用说明.lnk" "$INSTDIR\README.md"
  CreateShortCut "$SMPROGRAMS\${APPNAME}\卸载 ${APPNAME}.lnk" "$INSTDIR\uninst.exe"
SectionEnd

Section "桌面快捷方式" SEC_DESKTOP
  StrCpy $DTop 1
  CreateShortCut "$DESKTOP\${APPNAME}.lnk" "$INSTDIR\${EXENAME}" "" "$INSTDIR\${EXENAME}" 0
SectionEnd

Section "文件夹右键菜单（应用程序扩展）" SEC_SHELL
  StrCpy $ShellDir 1
  WriteRegStr HKCR "Directory\shell\${SHELLKEY}" "" "用${APPNAME}扫描（只预览）"
  WriteRegStr HKCR "Directory\shell\${SHELLKEY}" "Icon" "$INSTDIR\${EXENAME},0"
  WriteRegStr HKCR "Directory\shell\${SHELLKEY}" "MultiSelectModel" "Single"
  WriteRegStr HKCR "Directory\shell\${SHELLKEY}\command" "" '"$INSTDIR\${EXENAME}" "%1"'

  StrCpy $ShellBg 1
  WriteRegStr HKCR "Directory\Background\shell\${SHELLKEY}" "" "用${APPNAME}扫描当前文件夹（只预览）"
  WriteRegStr HKCR "Directory\Background\shell\${SHELLKEY}" "Icon" "$INSTDIR\${EXENAME},0"
  WriteRegStr HKCR "Directory\Background\shell\${SHELLKEY}\command" "" '"$INSTDIR\${EXENAME}" "%V"'
SectionEnd

Section /o "信任本机自签名证书（可选）" SEC_CERT
  StrCpy $TrustCert 1
  DetailPrint "正在把自签名证书装入受信任的根证书颁发机构 ..."
  ExecWait 'certutil.exe -addstore -f "Root" "$INSTDIR\cert\自签名证书.cer"'
  ExecWait 'certutil.exe -addstore -f "TrustedPublisher" "$INSTDIR\cert\自签名证书.cer"'
SectionEnd

; ---------------- 卸载 ----------------
Section "Uninstall"
  ; 快捷方式
  Delete "$DESKTOP\${APPNAME}.lnk"
  Delete "$SMPROGRAMS\${APPNAME}\${APPNAME}.lnk"
  Delete "$SMPROGRAMS\${APPNAME}\使用说明.lnk"
  Delete "$SMPROGRAMS\${APPNAME}\卸载 ${APPNAME}.lnk"
  RMDir  "$SMPROGRAMS\${APPNAME}"

  ; 右键菜单
  DeleteRegKey HKCR "Directory\shell\${SHELLKEY}"
  DeleteRegKey HKCR "Directory\Background\shell\${SHELLKEY}"

  ; 若装过证书则移除（找不到就静默跳过）
  ExecWait 'certutil.exe -delstore "Root" "Duplicate File Cleaner (Self-Signed)"'
  ExecWait 'certutil.exe -delstore "TrustedPublisher" "Duplicate File Cleaner (Self-Signed)"'

  ; 卸载信息与安装记录
  DeleteRegKey HKLM "${UNKEY}"
  DeleteRegKey HKLM "${REGKEY}"

  ; 程序目录（不含用户数据：备份夹不在这个目录里，不会被删）
  Delete "$INSTDIR\${EXENAME}"
  Delete "$INSTDIR\README.md"
  Delete "$INSTDIR\LICENSE.txt"
  Delete "$INSTDIR\cert\自签名证书.cer"
  RMDir  "$INSTDIR\cert"
  Delete "$INSTDIR\uninst.exe"
  RMDir  "$INSTDIR"
SectionEnd

; ---------------- 组件说明（必须在所有 Section 之后）----------------
!insertmacro MUI_FUNCTION_DESCRIPTION_BEGIN
  !insertmacro MUI_DESCRIPTION_TEXT ${SEC_MAIN}    "主程序（按系统架构自动选择 64 位或 32 位版本）"
  !insertmacro MUI_DESCRIPTION_TEXT ${SEC_SMENU}   "在开始菜单创建程序组与快捷方式"
  !insertmacro MUI_DESCRIPTION_TEXT ${SEC_DESKTOP} "在桌面创建快捷方式"
  !insertmacro MUI_DESCRIPTION_TEXT ${SEC_SHELL}   "给「文件夹」增加右键菜单：用本程序扫描该文件夹（只预览）"
  !insertmacro MUI_DESCRIPTION_TEXT ${SEC_CERT}    "把随包的自签名证书装入「受信任的根证书颁发机构」，使本机不再对该程序报未知发布者（会修改系统信任库）"
!insertmacro MUI_FUNCTION_DESCRIPTION_END
