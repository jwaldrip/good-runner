; Builds good-runner-setup.exe. ISCC /DVersion=1.2.3 /DRelease=<dir> /DOutput=<dir>
; <dir> holds good-runner.exe, gr-engine.exe, images.manifest(.sig), node\node.exe.
; GitUrl and GitSha256 come from packaging/pins.env via /D.

[Setup]
AppId={{7C5F1B5E-1F3B-4D5A-9B9D-6A6B7F4D2E11}
AppName=Good Runner
AppVersion={#Version}
AppPublisher=good-runner
AppPublisherURL=https://goodrunner.dev
DefaultDirName={commonpf}\Good Runner
DisableProgramGroupPage=yes
DisableDirPage=yes
PrivilegesRequired=admin
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0.19041
LicenseFile=..\..\LICENSE
InfoBeforeFile=before.txt
SetupIconFile=..\..\coordinator\public\favicon.ico
UninstallDisplayIcon={app}\good-runner.exe
OutputDir={#Output}
OutputBaseFilename=good-runner-setup
Compression=lzma2
WizardStyle=modern

[Tasks]
Name: "baremetal"; Description: "Also run jobs without a sandbox (they can read and change your files)"; Flags: unchecked

[Files]
Source: "{#Release}\good-runner.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#Release}\gr-engine.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#Release}\images.manifest"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#Release}\images.manifest.sig"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#Release}\node\node.exe"; DestDir: "{app}\node"; Flags: ignoreversion
Source: "{#Release}\node\LICENSE"; DestDir: "{app}\node"; Flags: ignoreversion
Source: "..\install.ps1"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\pins.env"; DestDir: "{app}"; Flags: ignoreversion
Source: "uninstall.ps1"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{autoprograms}\Good Runner\Set up Good Runner"; Filename: "{localappdata}\good-runner\bin\good-runner.exe"; Parameters: "setup"
Name: "{autoprograms}\Good Runner\Good Runner website"; Filename: "https://goodrunner.dev/machines"

[Run]
; As the person who started setup, so the browser is theirs.
Filename: "{localappdata}\good-runner\bin\good-runner.exe"; Parameters: "setup"; Description: "Connect this PC"; Flags: nowait postinstall runasoriginaluser skipifsilent

[Registry]
; Turning Hyper-V on needs a restart; the connect page then opens at next sign-in.
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\RunOnce"; ValueType: string; ValueName: "GoodRunnerSetup"; ValueData: """{localappdata}\good-runner\bin\good-runner.exe"" setup"; Flags: uninsdeletevalue; Check: NeedRestart

[UninstallRun]
Filename: "{sys}\WindowsPowerShell\v1.0\powershell.exe"; Parameters: "-NoProfile -ExecutionPolicy Bypass -File ""{app}\uninstall.ps1"""; Flags: runhidden; RunOnceId: "goodrunner"

[UninstallDelete]
Type: filesandordirs; Name: "{app}\git"

[Code]
var
  RestartRequired: Boolean;
  Download: TDownloadWizardPage;

function IsHomeEdition: Boolean;
var
  Edition: String;
begin
  Result := RegQueryStringValue(HKLM, 'SOFTWARE\Microsoft\Windows NT\CurrentVersion', 'EditionID', Edition)
    and (Pos('Core', Edition) = 1);
end;

function InitializeSetup: Boolean;
begin
  Result := True;
  if IsHomeEdition then
    Result := SuppressibleMsgBox('This PC runs Windows Home, which cannot run jobs in a sandbox.' + #13#10 +
      'Good Runner would only take jobs if you also allow them without a sandbox.' + #13#10#13#10 +
      'Continue?', mbConfirmation, MB_YESNO or MB_DEFBUTTON2, IDYES) = IDYES;
end;

procedure InitializeWizard;
begin
  Download := CreateDownloadPage('Downloading Git', 'Jobs need Git to check out code.', nil);
end;

function NextButtonClick(CurPageID: Integer): Boolean;
begin
  Result := True;
  if CurPageID = wpReady then begin
    Download.Clear;
    Download.Add('{#GitUrl}', 'git.7z.exe', '{#GitSha256}');
    Download.Show;
    try
      try
        Download.Download;
      except
        if not Download.AbortedByUser then
          SuppressibleMsgBox('Git could not be downloaded: ' + GetExceptionMessage, mbError, MB_OK, IDOK);
        Result := False;
      end;
    finally
      Download.Hide;
    end;
  end;
end;

procedure CurStepChanged(CurStep: TSetupStep);
var
  Code: Integer;
  Arguments: String;
begin
  if CurStep <> ssPostInstall then
    exit;
  if not Exec(ExpandConstant('{tmp}\git.7z.exe'), ExpandConstant('-y -o"{app}\git"'), '', SW_HIDE, ewWaitUntilTerminated, Code) or (Code <> 0) then
    SuppressibleMsgBox('Git could not be unpacked, so jobs run without a sandbox may fail to check out code.', mbError, MB_OK, IDOK);
  Arguments := ExpandConstant('-NoProfile -ExecutionPolicy Bypass -File "{app}\install.ps1" -Package');
  if WizardIsTaskSelected('baremetal') then
    Arguments := Arguments + ' -BareMetal';
  if not Exec(ExpandConstant('{sys}\WindowsPowerShell\v1.0\powershell.exe'), Arguments, '', SW_SHOW, ewWaitUntilTerminated, Code) then
    RaiseException('PowerShell could not start.');
  if Code = 3010 then
    RestartRequired := True
  else if Code <> 0 then
    RaiseException('Good Runner could not finish setting up (code ' + IntToStr(Code) + ').');
end;

function NeedRestart: Boolean;
begin
  Result := RestartRequired;
end;
