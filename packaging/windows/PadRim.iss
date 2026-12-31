#ifndef AppVersion
  #error Build with /DAppVersion=<version from pyproject.toml>
#endif

[Setup]
AppId=PadRim
AppName=PadRim
AppVersion={#AppVersion}
VersionInfoVersion={#AppVersion}
DefaultDirName={localappdata}\Programs\PadRim
DefaultGroupName=PadRim
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
SourceDir=..\..
OutputDir=dist
OutputBaseFilename=PadRim-Setup-windows-x64
SetupIconFile=assets\padrim.ico
UninstallDisplayIcon={app}\PadRim.exe
WizardStyle=modern
Compression=lzma2
SolidCompression=yes
CloseApplications=yes
RestartApplications=no

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"
Name: "russian"; MessagesFile: "compiler:Languages\Russian.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
Source: "dist\PadRim\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\PadRim"; Filename: "{app}\PadRim.exe"; WorkingDir: "{app}"
Name: "{autodesktop}\PadRim"; Filename: "{app}\PadRim.exe"; WorkingDir: "{app}"; Tasks: desktopicon

[Run]
Filename: "{app}\PadRim.exe"; Description: "{cm:LaunchProgram,PadRim}"; Flags: nowait postinstall skipifsilent

[Code]
procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
var
  RunKey, Command, Executable: String;
begin
  if CurUninstallStep = usUninstall then
  begin
    RunKey := 'Software\Microsoft\Windows\CurrentVersion\Run';
    Executable := ExpandConstant('{app}\PadRim.exe');
    if RegQueryStringValue(HKCU, RunKey, 'PadRim', Command) then
      if (CompareText(Command, Executable + ' --background') = 0) or
         (CompareText(Command, '"' + Executable + '" --background') = 0) then
        RegDeleteValue(HKCU, RunKey, 'PadRim');
  end;
end;
