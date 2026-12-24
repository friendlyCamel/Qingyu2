Unicode true
!include "MUI2.nsh"
!include "x64.nsh"
!include "WinVer.nsh"
!define KEY "Software\Microsoft\Windows\CurrentVersion\Uninstall\Qingyu2"
Name "晴雨二号"
OutFile "Qingyu2-Windows-x64-Setup.exe"
InstallDir "$LOCALAPPDATA\Programs\Qingyu2"
RequestExecutionLevel user
SetCompressor zlib
SetCompress force
SetDatablockOptimize on
CRCCheck force
ManifestDPIAware true
VIProductVersion "1.3.0.0"
VIAddVersionKey /LANG=2052 "ProductName" "晴雨二号"
VIAddVersionKey /LANG=2052 "ProductVersion" "1.3.0"
VIAddVersionKey /LANG=2052 "FileDescription" "晴雨二号 LaTeX 编辑器安装程序"
VIAddVersionKey /LANG=2052 "FileVersion" "1.3.0"
VIAddVersionKey /LANG=2052 "LegalCopyright" "晴雨二号 · 2026"
BrandingText "晴雨二号  1.3.0"
!define MUI_ICON "qingyu.ico"
!define MUI_UNICON "qingyu.ico"
!define MUI_WELCOMEPAGE_TITLE "欢迎安装晴雨二号"
!define MUI_WELCOMEPAGE_TEXT "中英文 LaTeX 编辑器  ·  1.3.0$\r$\n$\r$\n排版引擎、中文字体和离线中译英模型将一并安装到当前用户的应用程序目录。$\r$\n$\r$\n安装后，您可以从桌面或开始菜单打开晴雨二号。请先关闭正在运行的晴雨二号窗口。"
!define MUI_FINISHPAGE_TITLE "晴雨二号已安装"
!define MUI_FINISHPAGE_TEXT "打开示例，修改一行文字并按 Ctrl+R 即可编译。$\r$\n$\r$\n文稿保存在“文档”中的“晴雨二号”文件夹。"
!define MUI_FINISHPAGE_RUN "$INSTDIR\晴雨二号.exe"
!define MUI_FINISHPAGE_RUN_TEXT "启动晴雨二号"
!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "SimpChinese"

Function .onInit
  ${IfNot} ${RunningX64}
    MessageBox MB_OK|MB_ICONSTOP "晴雨二号需要 64 位 Windows。"
    Abort
  ${EndIf}
  ${IfNot} ${AtLeastWin10}
    MessageBox MB_OK|MB_ICONSTOP "请使用 Windows 10 或 Windows 11。"
    Abort
  ${EndIf}
  StrCpy $INSTDIR "$LOCALAPPDATA\Programs\Qingyu2"
FunctionEnd

Section "晴雨二号"
  SetShellVarContext current
  SetRegView 64
  SetOutPath "$INSTDIR"
  SetOverwrite on
  File /r /x "__pycache__" /x ".DS_Store" /x "*.pyc" /x "._*" "payload\*"
  WriteUninstaller "$INSTDIR\uninstall.exe"
  CreateShortcut "$DESKTOP\晴雨二号.lnk" "$INSTDIR\晴雨二号.exe" "" "$INSTDIR\晴雨二号.exe" 0
  CreateShortcut "$SMPROGRAMS\晴雨二号.lnk" "$INSTDIR\晴雨二号.exe" "" "$INSTDIR\晴雨二号.exe" 0
  WriteRegStr HKCU "${KEY}" "DisplayName" "晴雨二号"
  WriteRegStr HKCU "${KEY}" "DisplayVersion" "1.3.0"
  WriteRegStr HKCU "${KEY}" "DisplayIcon" "$INSTDIR\晴雨二号.exe"
  WriteRegStr HKCU "${KEY}" "InstallLocation" "$INSTDIR"
  WriteRegStr HKCU "${KEY}" "UninstallString" '"$INSTDIR\uninstall.exe"'
  WriteRegStr HKCU "${KEY}" "QuietUninstallString" '"$INSTDIR\uninstall.exe" /S'
  WriteRegDWORD HKCU "${KEY}" "NoModify" 1
  WriteRegDWORD HKCU "${KEY}" "NoRepair" 1
  WriteRegDWORD HKCU "${KEY}" "EstimatedSize" 382084
SectionEnd

Section "Uninstall"
  SetShellVarContext current
  SetRegView 64
  StrCmp $INSTDIR "$LOCALAPPDATA\Programs\Qingyu2" +2
    Abort
  Delete "$DESKTOP\晴雨二号.lnk"
  Delete "$SMPROGRAMS\晴雨二号.lnk"
  DeleteRegKey HKCU "${KEY}"
  !include "files.nsh"
  Delete "$INSTDIR\uninstall.exe"
  RMDir "$INSTDIR"
SectionEnd
