; Inno Setup script for the SkillHive admin app on Windows.
;
; Wraps the admin app's Windows build in a one-file installer: SkillHive Admin goes where a
; program is expected to live, gets a Start menu entry and a desktop icon, and can be
; removed from Settings > Apps like anything else. It has its own AppId, so it installs
; beside SkillHive rather than over it, and a newer one run over it upgrades it in place.
; The admin app has no updater: a new version is installed by running a newer installer.
;
; The installer carries the whole Release folder (skillhive_admin.exe can't start without
; flutter_windows.dll, the AOT bundle in data\ and the plugin DLLs beside it) and the
; Visual C++ runtime DLLs, so it also starts on a fresh Windows PC that has never had a
; Visual C++ redistributable installed.
;
; Build it with tool\build-installer.ps1 -Admin, which builds the admin app first and
; passes the defines below. Opening this file in the Inno Setup IDE and pressing Compile
; also works against whatever is already in build\windows\x64\runner\Release, but without
; the runtime DLLs unless CrtDir is defined.

#ifndef ReleaseDir
  #define ReleaseDir SourcePath + "\..\build\windows\x64\runner\Release"
#endif
#ifndef AppVersion
  ; The exe carries pubspec.yaml's version whole ("1.0.0+1"); the "+1" is dropped
  ; because a version-info field takes numbers and dots only.
  #define ProductVersion GetStringFileInfo(ReleaseDir + "\skillhive_admin.exe", "ProductVersion")
  #if Pos("+", ProductVersion) > 0
    #define AppVersion Copy(ProductVersion, 1, Pos("+", ProductVersion) - 1)
  #else
    #define AppVersion ProductVersion
  #endif
#endif
#ifndef OutputDir
  #define OutputDir SourcePath + "\..\..\dist"
#endif

#define AppName "SkillHive Admin"
#define AppExeName "skillhive_admin.exe"
#define AppPublisher "SkillHive"

[Setup]
; Fixed for the life of the app: a new installer with the same AppId upgrades the
; installed SkillHive Admin rather than putting a second copy beside it. Never change it,
; and never give it SkillHive's.
AppId={{3B6F08A0-5631-4CFF-9DAA-CE7EF3E50DE8}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
AppPublisher={#AppPublisher}
DefaultDirName={autopf}\{#AppName}
DefaultGroupName={#AppName}
DisableProgramGroupPage=yes
; Flutter's Windows build is 64-bit only.
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
; Installs for the signed-in person, under their own profile, like SkillHive: it needs
; no administrator password. Whoever wants it in Program Files for every user of the PC
; can still choose so in the dialog.
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog commandline
; An admin app left open while it is being upgraded is closed first, rather than the
; upgrade failing on a locked DLL.
CloseApplications=yes
RestartApplications=no
OutputDir={#OutputDir}
OutputBaseFilename=SkillHive-Admin-Setup-{#AppVersion}
SetupIconFile=..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#AppExeName}
UninstallDisplayName={#AppName}
Compression=lzma2/ultra64
SolidCompression=yes
WizardStyle=modern
VersionInfoVersion={#AppVersion}
VersionInfoCompany={#AppPublisher}
VersionInfoDescription={#AppName} installer

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[InstallDelete]
; Replaced wholesale rather than copied over: a DLL or asset left behind by an older
; build is one the admin app may still load in preference to the new one.
Type: files; Name: "{app}\*.dll"
Type: filesandordirs; Name: "{app}\data"

[Files]
Source: "{#ReleaseDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
#ifdef CrtDir
; The Visual C++ runtime the Flutter engine and the plugins are linked against, copied
; beside the .exe as Flutter's Windows docs allow.
Source: "{#CrtDir}\*.dll"; DestDir: "{app}"; Flags: ignoreversion
#endif

[Icons]
Name: "{group}\{#AppName}"; Filename: "{app}\{#AppExeName}"
Name: "{group}\Uninstall {#AppName}"; Filename: "{uninstallexe}"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\{#AppExeName}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#AppExeName}"; Description: "Open SkillHive Admin now"; Flags: nowait postinstall skipifsilent

; Nothing under [UninstallDelete] on purpose: the admin's session is in the Windows
; credential store, not in {app}, and an uninstall that is really a reinstall shouldn't
; sign the admin out.
