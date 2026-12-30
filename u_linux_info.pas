unit u_linux_info;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Process, Forms, Controls, Graphics, Dialogs, EditBtn,
  InterfaceBase,
  StdCtrls, ActnList, Clipbrd, ExtCtrls, UTF8Process, LazUTF8;

type

  { TForm1 }

  TForm1 = class(TForm)
    actGetInfo: TAction;
    actCopyToClipboard: TAction;
    actUIRefresh: TAction;
    actList: TActionList;
    Button1: TButton;
    Button2: TButton;
    chbSaveToFile: TCheckBox;
    deFPC: TDirectoryEdit;
    deLazarus: TDirectoryEdit;
    fneWinExecFile: TFileNameEdit;
    fneOutputFile: TFileNameEdit;
    Label1: TLabel;
    Label2: TLabel;
    Label3: TLabel;
    Label4: TLabel;
    mmSysInfo: TMemo;
    pnlWin: TPanel;
    procedure actUIRefreshExecute(Sender: TObject);
    procedure FormCreate(Sender: TObject);
    procedure actGetInfoExecute(Sender: TObject);
    procedure actCopyToClipboardExecute(Sender: TObject);
    procedure FormShow(Sender: TObject);
  private
    FProcUTF8: TProcessUTF8;
    FDefaultOutputFN: String;
    FGeneratedOutputFileName: String;
    FInitialPathsHandled: Boolean;
    FWinExecutable: string;
    function RunProcess(const Executable: string; Parameters: TStrings): UTF8String;
    function GetDefaultOutputFileName: string;
    function GetOutputFileName: string;
    procedure SaveMemoToFile;
    procedure InitializeSourcePaths;
  public
    property DefaultOutputFN: String read FDefaultOutputFN;
  end;

var
  Form1: TForm1;

implementation

{$R *.lfm}

{ TForm1 }

const
  DefaultOutputFileName = 'FPC_LAZ_SysInfo.txt';

function HasSourceMarkers(const APath, Marker1, Marker2: string): Boolean;
var
  SourcePath: string;
begin
  SourcePath := IncludeTrailingPathDelimiter(UTF8Trim(APath));
  Result := DirectoryExists(UTF8Trim(APath)) and
    FileExists(SourcePath + Marker1) and FileExists(SourcePath + Marker2);
end;

function IsFPCSourceDirectory(const APath: string): Boolean;
begin
  Result := HasSourceMarkers(APath,
    'compiler' + PathDelim + 'pp.pas',
    'rtl' + PathDelim + 'inc' + PathDelim + 'system.inc') or
    HasSourceMarkers(APath,
      'compiler' + PathDelim + 'pp.pas',
      'rtl' + PathDelim + 'system.pp');
end;

function IsLazarusSourceDirectory(const APath: string): Boolean;
begin
  Result := HasSourceMarkers(APath,
    'ide' + PathDelim + 'lazarus.pp',
    'ide' + PathDelim + 'lazarus.lpi');
end;

{$IFDEF MSWINDOWS}
function FindExecutableInPath(const AName: string): string;
var
  PathEntries: TStringList;
  I: Integer;
  DirectoryName: string;
  Candidate: string;
begin
  Result := '';
  PathEntries := TStringList.Create;
  try
    PathEntries.StrictDelimiter := True;
    PathEntries.Delimiter := PathSeparator;
    PathEntries.DelimitedText := GetEnvironmentVariable('PATH');
    for I := 0 to PathEntries.Count - 1 do
    begin
      DirectoryName := Trim(PathEntries[I]);
      if (Length(DirectoryName) >= 2) and
         (DirectoryName[1] = '"') and
         (DirectoryName[Length(DirectoryName)] = '"') then
        DirectoryName := Copy(DirectoryName, 2, Length(DirectoryName) - 2);
      if DirectoryName = '' then
        Continue;
      Candidate := IncludeTrailingPathDelimiter(DirectoryName) + AName;
      if FileExists(Candidate) then
      begin
        Result := ExpandFileName(Candidate);
        Exit;
      end;
    end;
  finally
    PathEntries.Free;
  end;
end;

function IsCmdExecutable(const AExecutable: string): Boolean;
begin
  Result := SameText(ExtractFileName(AExecutable), 'cmd.exe');
end;

function IsPowerShellExecutable(const AExecutable: string): Boolean;
var
  FileName: string;
begin
  FileName := LowerCase(ExtractFileName(AExecutable));
  Result := (FileName = 'powershell.exe') or (FileName = 'pwsh.exe');
end;

function BuildWindowsCmdScript: string;
begin
  Result :=
    '@echo off' + LineEnding +
    'setlocal EnableExtensions DisableDelayedExpansion' + LineEnding +
    'set "FPC_PATH=%~1"' + LineEnding +
    'set "LAZARUS_PATH=%~2"' + LineEnding +
    'set "WIDGETSET=%~3"' + LineEnding +
    'call :GetRevision "%FPC_PATH%" FPC_REV' + LineEnding +
    'call :GetRevision "%LAZARUS_PATH%" LAZARUS_REV' + LineEnding +
    'set "OS_NAME=Microsoft Windows"' + LineEnding +
    'for /f "tokens=2,*" %%A in (''reg query "HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion" /v ProductName 2^>nul'') do set "OS_NAME=%%B"' + LineEnding +
    'set "OS_BITS=%PROCESSOR_ARCHITECTURE%"' + LineEnding +
    'if defined PROCESSOR_ARCHITEW6432 set "OS_BITS=%PROCESSOR_ARCHITEW6432%"' + LineEnding +
    'if /I "%OS_BITS%"=="AMD64" set "OS_BITS=64-bit"' + LineEnding +
    'if /I "%OS_BITS%"=="ARM64" set "OS_BITS=64-bit"' + LineEnding +
    'if /I "%OS_BITS%"=="X86" set "OS_BITS=32-bit"' + LineEnding +
    'set "THEME=could not be determined"' + LineEnding +
    'for /f "tokens=3" %%A in (''reg query "HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize" /v AppsUseLightTheme 2^>nul'') do set "LIGHT_THEME=%%A"' + LineEnding +
    'if /I "%LIGHT_THEME%"=="0x0" set "THEME=Dark"' + LineEnding +
    'if /I "%LIGHT_THEME%"=="0x1" set "THEME=Light"' + LineEnding +
    'echo FPC commit: %FPC_REV%' + LineEnding +
    'echo Lazarus commit: %LAZARUS_REV%' + LineEnding +
    'echo Lazarus widgetset: %WIDGETSET%' + LineEnding +
    'echo OS: %OS_NAME%' + LineEnding +
    'echo OS bitness: %OS_BITS%' + LineEnding +
    'echo Graphics session: Desktop' + LineEnding +
    'echo Window manager/compositor: Desktop Window Manager (DWM)' + LineEnding +
    'echo Desktop environment: Windows' + LineEnding +
    'echo Theme: %THEME%' + LineEnding +
    'exit /b' + LineEnding +
    ':GetRevision' + LineEnding +
    'set "%~2=git is not installed"' + LineEnding +
    'where git >nul 2>&1 || exit /b' + LineEnding +
    'set "%~2=Directory not found: %~1"' + LineEnding +
    'if not exist "%~1\." exit /b' + LineEnding +
    'set "%~2=Git commit not found: %~1"' + LineEnding +
    'for /f "delims=" %%R in (''git -C "%~1" rev-parse --verify HEAD 2^>nul'') do set "%~2=%%R"' + LineEnding +
    'exit /b';
end;
{$ENDIF}

{$IFDEF UNIX}
function FindSourceDirectory(const Roots: array of string;
  const Marker1, Marker2, AlternateMarker2: string): string;
var
  I: Integer;
  Root: string;
  SearchRec: TSearchRec;

  procedure CheckCandidate(const APath: string);
  begin
    if (Result = '') and
       (HasSourceMarkers(APath, Marker1, Marker2) or
        ((AlternateMarker2 <> '') and
         HasSourceMarkers(APath, Marker1, AlternateMarker2))) then
      Result := ExcludeTrailingPathDelimiter(ExpandFileName(APath));
  end;

begin
  Result := '';
  for I := Low(Roots) to High(Roots) do
  begin
    Root := ExcludeTrailingPathDelimiter(Roots[I]);
    CheckCandidate(Root);

    { Package managers commonly put source trees under a version directory. }
    if DirectoryExists(Root) and (FindFirst(Root + PathDelim + '*',
      faDirectory, SearchRec) = 0) then
    begin
      try
        repeat
          if ((SearchRec.Attr and faDirectory) <> 0) and
             (SearchRec.Name <> '.') and (SearchRec.Name <> '..') then
            CheckCandidate(Root + PathDelim + SearchRec.Name);
        until (FindNext(SearchRec) <> 0) or (Result <> '');
      finally
        FindClose(SearchRec);
      end;
    end;

    if Result <> '' then
      Exit;
  end;
end;
{$ENDIF}

function LocateInfoScript: string;
var
  exeDir: string;
begin
  exeDir := IncludeTrailingPathDelimiter(ExtractFilePath(ExpandFileName(ParamStr(0))));

  Result := exeDir + 'get_linux_info.sh';
  if FileExists(Result) then
    Exit;

  Result := ExpandFileName(exeDir + '..' + PathDelim + 'get_linux_info.sh');
  if FileExists(Result) then
    Exit;

  Result := ExpandFileName(exeDir + '..' + PathDelim + '..' + PathDelim + 'get_linux_info.sh');
  if FileExists(Result) then
    Exit;

  Result := ExpandFileName(GetCurrentDir + PathDelim + 'get_linux_info.sh');
  if not FileExists(Result) then
    Result := '';
end;

function BuildWindowsInfoScript(const FPCPath, LazarusPath,
  LazarusWidgetset: string): string;
begin
  Result :=
    '$OutputEncoding = [Console]::OutputEncoding = [System.Text.Encoding]::UTF8' + LineEnding +
    '$ErrorActionPreference = ''SilentlyContinue''' + LineEnding +
    'function Get-Revision([string]$Path) {' + LineEnding +
    '  if (-not (Get-Command git -ErrorAction SilentlyContinue)) { return ''git is not installed'' }' + LineEnding +
    '  if (-not (Test-Path -LiteralPath $Path -PathType Container)) { return "Directory not found: $Path" }' + LineEnding +
    '  $Revision = & git -C $Path rev-parse --verify HEAD 2>$null' + LineEnding +
    '  if ($LASTEXITCODE -eq 0 -and $Revision) { return ($Revision | Select-Object -First 1).Trim() }' + LineEnding +
    '  return "Git commit not found: $Path"' + LineEnding +
    '}' + LineEnding +
    '$FPCPath = ' + QuotedStr(FPCPath) + LineEnding +
    '$LazarusPath = ' + QuotedStr(LazarusPath) + LineEnding +
    '$LazarusWidgetset = ' + QuotedStr(LazarusWidgetset) + LineEnding +
    '$OS = Get-CimInstance -ClassName Win32_OperatingSystem' + LineEnding +
    '$OSName = if ($OS.Caption) { $OS.Caption } else { [Environment]::OSVersion.VersionString }' + LineEnding +
    '$OSBits = if ([Environment]::Is64BitOperatingSystem) { ''64-bit'' } else { ''32-bit'' }' + LineEnding +
    '$Theme = ''could not be determined''' + LineEnding +
    'try {' + LineEnding +
    '  $LightTheme = (Get-ItemProperty -LiteralPath ''HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'' -Name AppsUseLightTheme -ErrorAction Stop).AppsUseLightTheme' + LineEnding +
    '  if ($LightTheme -eq 0) { $Theme = ''Dark'' } elseif ($LightTheme -eq 1) { $Theme = ''Light'' }' + LineEnding +
    '} catch {}' + LineEnding +
    '$Output = @(' + LineEnding +
    '  (''FPC commit: '' + (Get-Revision $FPCPath))' + LineEnding +
    '  (''Lazarus commit: '' + (Get-Revision $LazarusPath))' + LineEnding +
    '  (''Lazarus widgetset: '' + $LazarusWidgetset)' + LineEnding +
    '  (''OS: '' + $OSName)' + LineEnding +
    '  (''OS bitness: '' + $OSBits)' + LineEnding +
    '  ''Graphics session: Desktop''' + LineEnding +
    '  ''Window manager/compositor: Desktop Window Manager (DWM)''' + LineEnding +
    '  ''Desktop environment: Windows''' + LineEnding +
    '  (''Theme: '' + $Theme)' + LineEnding +
    ')' + LineEnding +
    '[Console]::WriteLine(($Output -join [Environment]::NewLine))';
end;

function TForm1.GetDefaultOutputFileName: string;
begin
  Result := Format('%s%s_%s', [DefaultOutputFN,
    FormatDateTime('yyyy-mm-dd_hh-nn-ss', Now), DefaultOutputFileName]);
end;

function TForm1.GetOutputFileName: string;
begin
  Result := Trim(fneOutputFile.FileName);
  if Result = '' then
  begin
    Result := GetDefaultOutputFileName;
    FGeneratedOutputFileName := Result;
    fneOutputFile.FileName := Result;
  end;
end;

procedure TForm1.SaveMemoToFile;
var
  OutputFileName: string;
  OutputText: UTF8String;
  OutputStream: TFileStream;
begin
  OutputFileName := GetOutputFileName;
  OutputText := UTF8Encode(mmSysInfo.Text);
  OutputStream := TFileStream.Create(OutputFileName, fmCreate);
  try
    if Length(OutputText) > 0 then
      OutputStream.WriteBuffer(OutputText[1], Length(OutputText));
  finally
    OutputStream.Free;
  end;
end;

procedure TForm1.FormCreate(Sender: TObject);
begin
  { TProcess published properties vary between FPC versions. Create it at
    runtime so the form resource does not depend on a particular FPC version. }
  FProcUTF8 := TProcessUTF8.Create(Self);

  FInitialPathsHandled := False;

  pnlWin.AutoSize := True;

  {$IFDEF MSWINDOWS}
  FDefaultOutputFN := ExtractFilePath(Application.ExeName);
  FWinExecutable := FindExecutableInPath('powershell.exe');
  if (FWinExecutable = '') then FWinExecutable := FindExecutableInPath('pwsh.exe');
  pnlWin.Visible := FWinExecutable = '';
  fneWinExecFile.FileName := FWinExecutable;
  if pnlWin.Visible then fneWinExecFile.FileName := 'Specify the path to PowerShell or cmd';
  {$ELSE}
  FDefaultOutputFN := GetUserDir;
  FWinExecutable := '';
  pnlWin.Visible := False;
  {$ENDIF}

  with fneWinExecFile do
  begin
    DialogOptions := DialogOptions + [ofPathMustExist, ofFileMustExist];
    //DialogOptionsEx := DialogOptionsEx - [ofPickFolders];
  end;

  with mmSysInfo do
  begin
    Clear;
    ReadOnly := True;
    ScrollBars := ssAutoVertical;
    WantTabs := True;
  end;

  with deFPC do
  begin
    DialogOptions := DialogOptions + [ofPathMustExist];
    Directory := '';
  end;

  with deLazarus do
  begin
    DialogOptions := DialogOptions + [ofPathMustExist];
    Directory := '';
  end;

  with fneOutputFile do
  begin
    DialogOptions := DialogOptions + [ofPathMustExist];
    DialogOptionsEx := DialogOptionsEx + [ofPickFolders];
    FGeneratedOutputFileName := GetDefaultOutputFileName;
    FileName := FGeneratedOutputFileName;
  end;

  chbSaveToFile.OnChange := @actUIRefreshExecute;

end;

procedure TForm1.InitializeSourcePaths;
{$IFDEF UNIX}
var
  FPCRoots: array[0..8] of string;
  LazarusRoots: array[0..9] of string;
{$ENDIF}
begin
  {$IFDEF UNIX}
  FPCRoots[0] := '/usr/share/fpcsrc';
  FPCRoots[1] := '/usr/share/fpc/src';
  FPCRoots[2] := '/usr/lib/fpc';
  FPCRoots[3] := '/usr/local/share/fpcsrc';
  FPCRoots[4] := '/usr/local/lib/fpc/src';
  FPCRoots[5] := '/opt/homebrew/share/fpcsrc';
  FPCRoots[6] := '/opt/homebrew/opt/fpc/share/fpcsrc';
  FPCRoots[7] := '/usr/local/opt/fpc/share/fpcsrc';
  FPCRoots[8] := '/opt/local/share/fpcsrc';

  LazarusRoots[0] := '/usr/lib/lazarus';
  LazarusRoots[1] := '/usr/share/lazarus';
  LazarusRoots[2] := '/usr/local/lib/lazarus';
  LazarusRoots[3] := '/usr/local/share/lazarus';
  LazarusRoots[4] := '/opt/lazarus';
  LazarusRoots[5] := '/opt/homebrew/share/lazarus';
  LazarusRoots[6] := '/usr/local/opt/lazarus/share/lazarus';
  LazarusRoots[7] := '/Applications/Lazarus.app/Contents/Resources';
  LazarusRoots[8] := '/Applications/lazarus.app/Contents/Resources';
  LazarusRoots[9] := '/Developer/lazarus';

  if Trim(deFPC.Directory) = '' then
    deFPC.Directory := FindSourceDirectory(FPCRoots,
      'compiler' + PathDelim + 'pp.pas',
      'rtl' + PathDelim + 'inc' + PathDelim + 'system.inc',
      'rtl' + PathDelim + 'system.pp');
  if Trim(deLazarus.Directory) = '' then
    deLazarus.Directory := FindSourceDirectory(LazarusRoots,
      'ide' + PathDelim + 'lazarus.pp',
      'ide' + PathDelim + 'lazarus.lpi', '');
  {$ELSE}
  deFPC.Directory := '';
  deLazarus.Directory := '';
  {$ENDIF}
end;

procedure TForm1.actUIRefreshExecute(Sender: TObject);
begin
  if chbSaveToFile.Checked and
     ((Trim(fneOutputFile.FileName) = '') or
      (fneOutputFile.FileName = FGeneratedOutputFileName)) then
  begin
    FGeneratedOutputFileName := GetDefaultOutputFileName;
    fneOutputFile.FileName := FGeneratedOutputFileName;
  end;

  fneOutputFile.Enabled := chbSaveToFile.Checked;
  actGetInfo.Enabled := True;
  actCopyToClipboard.Enabled := True;
end;

function TForm1.RunProcess(const Executable: string; Parameters: TStrings): UTF8String;
var
  Buffer: array[0..4095] of Byte;
  BufferText: UTF8String;
  BytesRead: LongInt;
  OldLength: LongInt;
  I: Integer;
begin
  FProcUTF8.Active := False;
  FProcUTF8.Executable := Executable;
  FProcUTF8.Parameters.Clear;
  {$IFDEF MSWINDOWS}
  if IsCmdExecutable(Executable) then
  begin
    FProcUTF8.Parameters.Add('/D');
    FProcUTF8.Parameters.Add('/C');
  end;
  {$ENDIF}
  for I := 0 to Parameters.Count - 1 do
    FProcUTF8.Parameters.Add(Parameters[I]);
  {$IFDEF MSWINDOWS}
  FProcUTF8.Options := [poUsePipes, poWaitOnExit, poStderrToOutPut,
    poNoConsole];
  {$ELSE}
  FProcUTF8.Options := [poUsePipes, poWaitOnExit, poStderrToOutPut];
  {$ENDIF}
  FProcUTF8.Execute;

  BufferText := '';
  repeat
    BytesRead := FProcUTF8.Output.Read(Buffer, SizeOf(Buffer));
    if BytesRead > 0 then
    begin
      OldLength := Length(BufferText);
      SetLength(BufferText, OldLength + BytesRead);
      Move(Buffer[0], BufferText[OldLength + 1], BytesRead);
    end;
  until BytesRead <= 0;

  Result := BufferText;
  if FProcUTF8.ExitStatus <> 0 then
  begin
    if Result <> '' then
      Result := Result + LineEnding;
    Result := Result + Format('Process exited with code %d.', [FProcUTF8.ExitStatus]);
  end;
end;

procedure TForm1.actGetInfoExecute(Sender: TObject);
var
  ScriptPath: string;
  Parameters: TStringList;
  WindowsExecutable: string;
  CmdScriptPath: string;
  TempFilePath: string;
  CmdScriptText: UTF8String;
  CmdScriptStream: TFileStream;
  RunWindowsFallback: Boolean;
begin
  mmSysInfo.Clear;
  if not IsFPCSourceDirectory(deFPC.Directory) then
  begin
    ShowMessage('Please select a valid FPC source directory. Current path is: "' +
      UTF8Trim(deFPC.Directory) + '"');
    deFPC.SetFocus;
    Exit;
  end;
  if not IsLazarusSourceDirectory(deLazarus.Directory) then
  begin
    ShowMessage('Please select a valid Lazarus source directory. Current path is: "' +
      UTF8Trim(deLazarus.Directory) + '"');
    deLazarus.SetFocus;
    Exit;
  end;

  ScriptPath := LocateInfoScript;
  Parameters := TStringList.Create;
  try
    try
      {$IFDEF Windows}
      RunWindowsFallback := True;
      if ScriptPath <> '' then
      begin
        Parameters.Add(ScriptPath);
        Parameters.Add(deFPC.Directory);
        Parameters.Add(deLazarus.Directory);
        Parameters.Add(InterfaceBase.GetLCLWidgetTypeName);
        try
          mmSysInfo.Text := RunProcess('bash.exe', Parameters);
          Parameters.Clear;
          RunWindowsFallback := False;
        except
          Parameters.Clear;
        end;
      end;

      if RunWindowsFallback then
      begin
        CmdScriptPath := '';
        WindowsExecutable := Trim(fneWinExecFile.FileName);
        if WindowsExecutable = '' then
          WindowsExecutable := FWinExecutable;
        if not FileExists(WindowsExecutable) then
          WindowsExecutable := FindExecutableInPath(WindowsExecutable);

        if WindowsExecutable = '' then
        begin
          ShowMessage('Please specify the path to PowerShell or cmd.');
          fneWinExecFile.SetFocus;
          Exit;
        end;

        if IsPowerShellExecutable(WindowsExecutable) then
        begin
          Parameters.Add('-NoProfile');
          Parameters.Add('-NonInteractive');
          Parameters.Add('-Command');
          Parameters.Add(BuildWindowsInfoScript(deFPC.Directory, deLazarus.Directory,
            InterfaceBase.GetLCLWidgetTypeName));
        end
        else if IsCmdExecutable(WindowsExecutable) then
        begin
          TempFilePath := GetTempFileName(GetTempDir(False), 'gli');
          CmdScriptPath := ChangeFileExt(TempFilePath, '.cmd');
          DeleteFile(TempFilePath);
          CmdScriptText := UTF8Encode(BuildWindowsCmdScript);
          CmdScriptStream := TFileStream.Create(CmdScriptPath, fmCreate);
          try
            if Length(CmdScriptText) > 0 then
              CmdScriptStream.WriteBuffer(CmdScriptText[1], Length(CmdScriptText));
          finally
            CmdScriptStream.Free;
          end;
          Parameters.Add(CmdScriptPath);
          Parameters.Add(deFPC.Directory);
          Parameters.Add(deLazarus.Directory);
          Parameters.Add(InterfaceBase.GetLCLWidgetTypeName);
        end
        else
        begin
          ShowMessage('The selected executable must be PowerShell or cmd.');
          fneWinExecFile.SetFocus;
          Exit;
        end;

        try
          mmSysInfo.Text := RunProcess(WindowsExecutable, Parameters);
        finally
          if CmdScriptPath <> '' then
            DeleteFile(CmdScriptPath);
        end;
      end;
      {$ELSE}
      if ScriptPath = '' then
      begin
        mmSysInfo.Lines.Add('Script not found: get_linux_info.sh.');
        Exit;
      end;
      Parameters.Add(ScriptPath);
      Parameters.Add(deFPC.Directory);
      Parameters.Add(deLazarus.Directory);
      Parameters.Add(InterfaceBase.GetLCLWidgetTypeName);
      mmSysInfo.Text := RunProcess('/bin/bash', Parameters);
      {$ENDIF}
    except
      on E: Exception do
      begin
        mmSysInfo.Clear;
        mmSysInfo.Lines.Add('Failed to get system information: ' + E.Message);
        Exit;
      end;
    end;
  finally
    Parameters.Free;
  end;

  if chbSaveToFile.Checked then
    try
      SaveMemoToFile;
    except
      on E: Exception do
        ShowMessage('Failed to save output file: ' + E.Message);
    end;
end;

procedure TForm1.actCopyToClipboardExecute(Sender: TObject);
begin
  Clipboard.AsText := mmSysInfo.Text;
end;

procedure TForm1.FormShow(Sender: TObject);
begin
  if not FInitialPathsHandled then
  begin
    FInitialPathsHandled := True;
    InitializeSourcePaths;
  end;
  actUIRefreshExecute(Sender);
end;

end.

