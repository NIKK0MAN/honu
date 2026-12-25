; Honu's Windows installer (Inno Setup 6). Built by release.yml:
;   iscc /DAppVersion=X.Y.Z /DSourceDir=<flutter release folder> honu.iss
; Installs for the current user only (no admin prompt), so the in-app
; updater can later run a new installer silently.

#ifndef AppVersion
  #define AppVersion "0.0.0"
#endif
#ifndef SourceDir
  #define SourceDir "..\..\build\windows\x64\runner\Release"
#endif

[Setup]
; Never change AppId: Windows uses it to recognise Honu when updating.
AppId={{7DB2F956-8C24-415B-A618-DBE3F4B39500}
AppName=Honu
AppVersion={#AppVersion}
AppPublisher=Honu
AppPublisherURL=https://github.com/NIKK0MAN/honu
DefaultDirName={localappdata}\Programs\Honu
DefaultGroupName=Honu
DisableProgramGroupPage=yes
DisableDirPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputBaseFilename=Honu-Windows-Setup
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\honu.exe
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
; A running Honu is closed before files are replaced (updates).
CloseApplications=yes

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\Honu"; Filename: "{app}\honu.exe"
Name: "{autodesktop}\Honu"; Filename: "{app}\honu.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\honu.exe"; Description: "{cm:LaunchProgram,Honu}"; Flags: nowait postinstall skipifsilent
; An update from inside Honu runs silently: start Honu again afterwards.
Filename: "{app}\honu.exe"; Flags: nowait; Check: WizardSilent
