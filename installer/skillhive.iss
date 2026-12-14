; Inno Setup script for SkillHive on Windows.
;
; Wraps the Windows build in a one-file installer: SkillHive goes where a program is
; expected to live, gets a Start menu entry and a desktop icon, and can be removed from
; Settings > Apps like anything else. A newer installer run over an installed SkillHive
; upgrades it in place, and that is how the app updates itself: it downloads the newest
; installer the server offers, checks its SHA-256, runs it with /SILENT /relaunch=1 and
; closes (lib/app/update_host.dart).
;
; The installer carries the whole Release folder (skillhive.exe can't start without
; flutter_windows.dll, the AOT bundle in data\ and the plugin DLLs beside it) and the
; Visual C++ runtime DLLs, so SkillHive also starts on a fresh Windows PC that has never
; had a Visual C++ redistributable installed.
;
; Build it with tool\build-installer.ps1, which builds the app first and passes the
; defines below. Opening this file in the Inno Setup IDE and pressing Compile also works
; against whatever is already in build\windows\x64\runner\Release, but without the
; runtime DLLs unless CrtDir is defined.

#ifndef ReleaseDir
  #define ReleaseDir SourcePath + "\..\build\windows\x64\runner\Release"
#endif
#ifndef AppVersion
  ; The exe carries pubspec.yaml's version whole ("2.0.0+1"); the "+1" is dropped
  ; because a version-info field takes numbers and dots only.
  #define ProductVersion GetStringFileInfo(ReleaseDir + "\skillhive.exe", "ProductVersion")
  #if Pos("+", ProductVersion) > 0
    #define AppVersion Copy(ProductVersion, 1, Pos("+", ProductVersion) - 1)
  #else
    #define AppVersion ProductVersion
  #endif
#endif
#ifndef OutputDir
  #define OutputDir SourcePath + "\..\dist"
#endif

#define AppName "SkillHive"
#define AppExeName "skillhive.exe"
#define AppPublisher "SkillHive"

[Setup]
; Fixed for the life of the app: a new installer with the same AppId upgrades the
; installed SkillHive rather than putting a second copy beside it. Never change it.
AppId={{BAA605D8-23B5-4412-8E80-0C723E6845F3}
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
; Installs for the signed-in person, under their own profile, because that is what lets
; SkillHive update itself: the update it downloads runs this installer again, and a
; per-user install needs no administrator password for that. Whoever wants SkillHive in
; Program Files for every user of the PC can still choose so in the dialog, and then
; every update asks for an administrator.
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog commandline
; A SkillHive left open while it is being upgraded is closed first, rather than the
; upgrade failing on a locked DLL.
CloseApplications=yes
RestartApplications=no
OutputDir={#OutputDir}
OutputBaseFilename=SkillHive-Setup-{#AppVersion}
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
; build is one SkillHive may still load in preference to the new one.
Type: files; Name: "{app}\*.dll"
Type: filesandordirs; Name: "{app}\data"

[Files]
Source: "{#ReleaseDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
#ifdef CrtDir
; The Visual C++ runtime the Flutter engine and the plugins are linked against, copied
; beside the .exe as Flutter's Windows docs allow. SkillHive then starts on a PC that has
; never had the redistributable installed, and needs no administrator to add it.
Source: "{#CrtDir}\*.dll"; DestDir: "{app}"; Flags: ignoreversion
#endif

[Icons]
Name: "{group}\{#AppName}"; Filename: "{app}\{#AppExeName}"
Name: "{group}\Uninstall {#AppName}"; Filename: "{uninstallexe}"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\{#AppExeName}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#AppExeName}"; Description: "Open SkillHive now"; Flags: nowait postinstall skipifsilent
; When SkillHive itself started this upgrade it closed to let it happen, so the new
; version is opened again here without anybody having to click: as the person who was
; using it, never as the administrator an all-users install ran this as.
Filename: "{app}\{#AppExeName}"; Flags: nowait runasoriginaluser; Check: RelaunchRequested

; Nothing under [UninstallDelete] on purpose: the session (in the Windows credential
; store) and the settings (in the user's AppData) are not in {app}, and an uninstall that
; is really a reinstall shouldn't log the person out.

[Code]
{ True when SkillHive started this installer to update itself. The app passes
  /relaunch=1, and the [Run] entry above then opens the new version afterwards. }
function RelaunchRequested: Boolean;
begin
  Result := ExpandConstant('{param:relaunch|0}') = '1';
end;
