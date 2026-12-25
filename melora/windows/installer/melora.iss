; Setup for Windows, made with Inno Setup 6. The release workflow runs it:
;
;   iscc /DAppVersion=1.2.0 melora.iss
;
; Installs for the current user only, so no administrator is needed, and
; carries out updates that the app has downloaded.

#ifndef AppVersion
  #define AppVersion "0.0.0"
#endif

[Setup]
AppId={{8B0B6C9E-52C7-4C53-9B0E-6D656C6F7261}
AppName=Melora
AppVersion={#AppVersion}
AppPublisher=Melora
AppPublisherURL=https://github.com/Arvind595/Melora
AppUpdatesURL=https://github.com/Arvind595/Melora/releases
DefaultDirName={localappdata}\Programs\Melora
DefaultGroupName=Melora
DisableProgramGroupPage=yes
DisableDirPage=auto
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0.17763
OutputDir=..\..\build\installer
OutputBaseFilename=Melora-{#AppVersion}-windows-setup
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\melora.exe
WizardStyle=modern
Compression=lzma2/max
SolidCompression=yes
; Updates start while the app is still closing. Windows waits for it, and there
; is no AppMutex here because Setup would give up at once instead.
CloseApplications=yes
RestartApplications=no

[Tasks]
Name: desktopicon; Description: "{cm:CreateDesktopIcon}"; Flags: unchecked

[Files]
Source: "..\..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\Melora"; Filename: "{app}\melora.exe"
Name: "{autodesktop}\Melora"; Filename: "{app}\melora.exe"; Tasks: desktopicon

[Registry]
; Offers Melora under "Open with" for playlist files, without becoming their
; default app.
Root: HKCU; Subkey: "Software\Classes\Applications\melora.exe"; ValueType: string; ValueName: "FriendlyAppName"; ValueData: "Melora"; Flags: uninsdeletekey
Root: HKCU; Subkey: "Software\Classes\Applications\melora.exe\shell\open\command"; ValueType: string; ValueData: """{app}\melora.exe"" ""%1"""
Root: HKCU; Subkey: "Software\Classes\Applications\melora.exe\SupportedTypes"; ValueType: string; ValueName: ".csv"; ValueData: ""
Root: HKCU; Subkey: "Software\Classes\Applications\melora.exe\SupportedTypes"; ValueType: string; ValueName: ".m3u"; ValueData: ""
Root: HKCU; Subkey: "Software\Classes\Applications\melora.exe\SupportedTypes"; ValueType: string; ValueName: ".m3u8"; ValueData: ""
Root: HKCU; Subkey: "Software\Classes\Applications\melora.exe\SupportedTypes"; ValueType: string; ValueName: ".xspf"; ValueData: ""
Root: HKCU; Subkey: "Software\Classes\Applications\melora.exe\SupportedTypes"; ValueType: string; ValueName: ".pls"; ValueData: ""

[Run]
Filename: "{app}\melora.exe"; Description: "{cm:LaunchProgram,Melora}"; Flags: nowait postinstall skipifsilent
; After an update from inside the app it comes back by itself.
Filename: "{app}\melora.exe"; Flags: nowait; Check: WizardSilent
