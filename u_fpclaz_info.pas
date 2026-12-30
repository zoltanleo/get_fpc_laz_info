unit u_fpclaz_info;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Process, Forms, Controls, Graphics, Dialogs, EditBtn,
  InterfaceBase,
  StdCtrls, ActnList, Clipbrd, ExtCtrls, UTF8Process, LazUTF8, JsonTools;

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
    procedure FormClose(Sender: TObject; var CloseAction: TCloseAction);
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
    function GetSettingsFileName: string;
    procedure LoadSettings;
    procedure SaveSettings;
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
  SettingsFileName = 'fpclaz_info_settings.json';
  WinExecutableHint = 'Specify the path to PowerShell or cmd';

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

function LocateInfoSource: string;
var
  exeDir: string;
begin
  exeDir := IncludeTrailingPathDelimiter(ExtractFilePath(ExpandFileName(ParamStr(0))));

  Result := exeDir + 'get_linux_info.txt';
  if FileExists(Result) then
    Exit;

  Result := ExpandFileName(exeDir + '..' + PathDelim + 'get_linux_info.txt');
  if FileExists(Result) then
    Exit;

  Result := ExpandFileName(exeDir + '..' + PathDelim + '..' + PathDelim + 'get_linux_info.txt');
  if FileExists(Result) then
    Exit;

  Result := ExpandFileName(GetCurrentDir + PathDelim + 'get_linux_info.txt');
  if not FileExists(Result) then
    Result := '';
end;

function LoadInfoScript(const SourcePath, SectionName: string): UTF8String;
var
  SourceLines: TStringList;
  ScriptLines: TStringList;
  I: Integer;
  InSection: Boolean;
  BeginMarker: string;
  EndMarker: string;
begin
  SourceLines := TStringList.Create;
  ScriptLines := TStringList.Create;
  try
    SourceLines.LoadFromFile(SourcePath);
    BeginMarker := '#-- BEGIN ' + UpperCase(SectionName) + ' --';
    EndMarker := '#-- END ' + UpperCase(SectionName) + ' --';
    InSection := False;
    for I := 0 to SourceLines.Count - 1 do
    begin
      if UTF8Trim(SourceLines[I]) = BeginMarker then
      begin
        InSection := True;
        Continue;
      end;
      if UTF8Trim(SourceLines[I]) = EndMarker then
      begin
        InSection := False;
        Break;
      end;
      if InSection then
        ScriptLines.Add(SourceLines[I]);
    end;

    if ScriptLines.Count = 0 then
      raise Exception.CreateFmt('Section "%s" not found in %s.',
        [SectionName, SourcePath]);
    Result := UTF8String(ScriptLines.Text);
  finally
    ScriptLines.Free;
    SourceLines.Free;
  end;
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

function TForm1.GetSettingsFileName: string;
begin
  {$IFDEF UNIX}
  Result := IncludeTrailingPathDelimiter(GetUserDir) + SettingsFileName;
  {$ELSE}
  Result := IncludeTrailingPathDelimiter(
    ExtractFilePath(ExpandFileName(ParamStr(0)))) + SettingsFileName;
  {$ENDIF}
end;

procedure TForm1.LoadSettings;
var
  Settings: TJsonNode;
  Node: TJsonNode;
  FileName: string;
begin
  FileName := GetSettingsFileName;
  if not FileExists(FileName) then
    Exit;

  Settings := TJsonNode.Create;
  try
    try
      Settings.LoadFromFile(FileName);
      if Settings.Kind <> nkObject then
        Exit;

      Node := Settings.Child('fpcSourcePath');
      if (Node <> nil) and (Node.Kind = nkString) then
        deFPC.Directory := Node.AsString;

      Node := Settings.Child('lazarusSourcePath');
      if (Node <> nil) and (Node.Kind = nkString) then
        deLazarus.Directory := Node.AsString;

      {$IFDEF MSWINDOWS}
      if pnlWin.Visible then
      begin
        Node := Settings.Child('winExecFile');
        if (Node <> nil) and (Node.Kind = nkString) then
          fneWinExecFile.FileName := Node.AsString;
      end;
      {$ENDIF}

      Node := Settings.Child('saveToFile');
      if (Node <> nil) and (Node.Kind = nkBool) then
        chbSaveToFile.Checked := Node.AsBoolean;

      if not chbSaveToFile.Checked then
      begin
        Node := Settings.Child('outputFile');
        if (Node <> nil) and (Node.Kind = nkString) then
          fneOutputFile.FileName := Node.AsString;
      end;
    except
      on E: Exception do
      begin
        { Ignore missing or malformed settings and keep the form defaults. }
      end;
    end;
  finally
    Settings.Free;
  end;
end;

procedure TForm1.SaveSettings;
var
  Settings: TJsonNode;
  FileName: string;
begin
  Settings := TJsonNode.Create;
  try
    Settings.Add('fpcSourcePath', deFPC.Directory);
    Settings.Add('lazarusSourcePath', deLazarus.Directory);
    {$IFDEF MSWINDOWS}
    if pnlWin.Visible and
       (Trim(fneWinExecFile.FileName) <> '') and
       (Trim(fneWinExecFile.FileName) <> WinExecutableHint) then
      Settings.Add('winExecFile', Trim(fneWinExecFile.FileName));
    {$ENDIF}
    Settings.Add('saveToFile', chbSaveToFile.Checked);
    if not chbSaveToFile.Checked then
      Settings.Add('outputFile', fneOutputFile.FileName);

    FileName := GetSettingsFileName;
    Settings.SaveToFile(FileName);
  finally
    Settings.Free;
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
  if pnlWin.Visible then fneWinExecFile.FileName := WinExecutableHint;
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
  ScriptText: UTF8String;
  PowerShellCommand: string;
  CmdScriptPath: string;
  TempFilePath: string;
  CmdScriptText: UTF8String;
  CmdScriptStream: TFileStream;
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

  ScriptPath := LocateInfoSource;
  CmdScriptPath := '';
  Parameters := TStringList.Create;
  try
    try
      {$IFDEF Windows}
      if ScriptPath = '' then
      begin
        mmSysInfo.Lines.Add('Script not found: get_linux_info.txt.');
        Exit;
      end;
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
        ScriptText := LoadInfoScript(ScriptPath, 'POWERSHELL');
        PowerShellCommand := '& {' + LineEnding + string(ScriptText) + LineEnding +
          '} ' + QuotedStr(deFPC.Directory) + ' ' +
          QuotedStr(deLazarus.Directory) + ' ' +
          QuotedStr(InterfaceBase.GetLCLWidgetTypeName);
        Parameters.Add('-NoProfile');
        Parameters.Add('-NonInteractive');
        Parameters.Add('-Command');
        Parameters.Add(PowerShellCommand);
      end
      else if IsCmdExecutable(WindowsExecutable) then
      begin
        ScriptText := LoadInfoScript(ScriptPath, 'CMD');
        TempFilePath := GetTempFileName(GetTempDir(False), 'gli');
        CmdScriptPath := ChangeFileExt(TempFilePath, '.cmd');
        DeleteFile(TempFilePath);
        CmdScriptText := ScriptText;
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
        if IsCmdExecutable(WindowsExecutable) and (CmdScriptPath <> '') then
          DeleteFile(CmdScriptPath);
      end;
      {$ELSE}
      if ScriptPath = '' then
      begin
        mmSysInfo.Lines.Add('Script not found: get_linux_info.txt.');
        Exit;
      end;
      ScriptText := LoadInfoScript(ScriptPath, 'BASH');
      Parameters.Add('-c');
      Parameters.Add(string(ScriptText));
      Parameters.Add('get_linux_info');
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
    LoadSettings;
    InitializeSourcePaths;
  end;
  actUIRefreshExecute(Sender);
end;

procedure TForm1.FormClose(Sender: TObject; var CloseAction: TCloseAction);
begin
  try
    SaveSettings;
  except
    on E: Exception do
      ShowMessage('Failed to save settings: ' + E.Message);
  end;
end;

end.

