; JiuMi-Inventory Per-User Offline Installer (Windows x64)
; Architecture Decision: docs/adr/0003-packaging-data-dir-and-migration.md
;
; IMPORTANT DATA RETENTION INVARIANT:
; User data lives under %LOCALAPPDATA%\JiuMi-Inventory\.
; This uninstaller MUST NEVER delete %LOCALAPPDATA%\JiuMi-Inventory\ and MUST
; NOT offer a "delete user data" checkbox during uninstall.

#ifndef AppVersion
  #define AppVersion "1.0.0"
#endif

#ifndef StageDir
  #define StageDir "..\..\build\release\windows\installer_stage"
#endif

#ifndef OutputDir
  #define OutputDir "..\..\dist"
#endif

#define AppName "JiuMi库存本"
#define AppExeName "jiumi_inventory.exe"
#define AppPublisher "JiuMi"

[Setup]
; Fixed AppId GUID for seamless in-place upgrades (ADR 0003). Never change.
; Note: Inno Setup escapes opening `{` as `{{` only; closing `}` is single.
AppId={{8F4B9E2A-3C7D-4A1E-9B6F-2D5E8A1C4F70}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} v{#AppVersion}
AppPublisher={#AppPublisher}
; Per-User install to %LOCALAPPDATA%\Programs\JiuMi-Inventory (no UAC prompt).
PrivilegesRequired=lowest
DefaultDirName={localappdata}\Programs\JiuMi-Inventory
DefaultGroupName={#AppName}
DisableProgramGroupPage=yes
; Matches SingleInstanceGuard::kInstalledAppMutexName (installed mode only).
; Prompts user to close a running installed instance before upgrade/uninstall,
; while allowing isolated portable.flag instances to stay running.
AppMutex=Local\JiuMiInventory_Installed
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir={#OutputDir}
OutputBaseFilename=JiuMi-Inventory-v{#AppVersion}-windows-x64-setup
SetupIconFile=..\..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#AppExeName}
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes
RestartApplications=no

[Languages]
Name: "chinesesimplified"; MessagesFile: "compiler:Languages\ChineseSimplified.isl"
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "{#StageDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\{#AppName}"; Filename: "{app}\{#AppExeName}"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\{#AppExeName}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#AppExeName}"; Description: "{cm:LaunchProgram,{#StringChange(AppName, '&', '&&')}}"; Flags: nowait postinstall skipifsilent
