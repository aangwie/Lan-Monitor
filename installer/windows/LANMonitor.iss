; ============================================================================
; LAN Monitor - Installer EXE (Inno Setup 7)
;
; Build (dari root proyek):
;   ISCC.exe /DAppVersion=26.12.1 installer\windows\LANMonitor.iss
;
; Prasyarat: jalankan tool\build_release.ps1 atau pastikan folder
; dist\LANMonitor-Portable sudah berisi payload rilis terbaru.
; ============================================================================

#ifndef AppVersion
  #define AppVersion "26.12.1"
#endif

#ifndef SourceDir
  #define SourceDir "..\..\dist\LANMonitor-Portable"
#endif

#ifndef OutputDir
  #define OutputDir "..\..\dist\installer"
#endif

#define AppName "LAN Monitor"
#define AppPublisher "Aang Wirawan"
#define AppURL "https://github.com/aangwie/Lan-Monitor"
#define AppExeName "lanmonitor.exe"
#define AppId "{{1CB34794-DC6F-553A-AB2E-BAE88B11004D}"

[Setup]
AppId={#AppId}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
AppPublisher={#AppPublisher}
AppPublisherURL={#AppURL}
AppSupportURL={#AppURL}
AppUpdatesURL={#AppURL}
AppComments=Pemantau perangkat jaringan lokal dan pemindai port dengan analisis celah keamanan.
VersionInfoVersion={#AppVersion}.0
VersionInfoTextVersion={#AppVersion}
VersionInfoProductVersion={#AppVersion}
VersionInfoCompany={#AppPublisher}
VersionInfoDescription={#AppName} - Pemantau Perangkat Jaringan Lokal
VersionInfoProductName={#AppName}
VersionInfoCopyright=Copyright (C) 2026 {#AppPublisher}

DefaultDirName={autopf}\LAN Monitor
DefaultGroupName={#AppName}
DisableProgramGroupPage=yes
AllowNoIcons=yes
UsePreviousAppDir=yes
UsePreviousGroup=yes
UsePreviousTasks=yes

; Default: instalasi per-mesin (Program Files, perlu UAC). Pengguna non-admin
; tetap bisa memasang per-pengguna lewat /CURRENTUSER atau halaman pilihan.
PrivilegesRequired=admin
PrivilegesRequiredOverridesAllowed=dialog commandline
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible

OutputDir={#OutputDir}
OutputBaseFilename=LANMonitor-Setup-{#AppVersion}
SetupIconFile=..\..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#AppExeName}
UninstallDisplayName={#AppName} {#AppVersion}
WizardStyle=modern
Compression=lzma2/max
SolidCompression=yes
CloseApplications=yes
RestartApplications=no
SetupLogging=yes

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\{#AppName}"; Filename: "{app}\{#AppExeName}"; WorkingDir: "{app}"; Comment: "Jalankan {#AppName}"
Name: "{group}\BACA SAYA"; Filename: "{app}\BACA SAYA.txt"
Name: "{group}\Uninstall {#AppName}"; Filename: "{uninstallexe}"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\{#AppExeName}"; WorkingDir: "{app}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#AppExeName}"; Description: "{cm:LaunchProgram,{#AppName}}"; Flags: nowait postinstall skipifsilent
