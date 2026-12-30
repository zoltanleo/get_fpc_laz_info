unit u_linux_info;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Process, Forms, Controls, Graphics, Dialogs, EditBtn,
  InterfaceBase,
  StdCtrls, ActnList, Clipbrd, UTF8Process, LazUTF8;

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
    fneOutputFile: TFileNameEdit;
    Label1: TLabel;
    Label2: TLabel;
    Label3: TLabel;
    mmSysInfo: TMemo;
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
var
  Lines: TStringList;
begin
  Lines := TStringList.Create;
  try
    Lines.Add('$OutputEncoding = [Console]::OutputEncoding = [System.Text.Encoding]::UTF8');
    Lines.Add('$ErrorActionPreference = ''SilentlyContinue''');
    Lines.Add('function Get-Revision([string]$Path) {');
    Lines.Add('  if (-not (Get-Command git -ErrorAction SilentlyContinue)) { return ''git is not installed'' }');
    Lines.Add('  if (-not (Test-Path -LiteralPath $Path -PathType Container)) { return "Directory not found: $Path" }');
    Lines.Add('  $Revision = & git -C $Path rev-parse --verify HEAD 2>$null');
    Lines.Add('  if ($LASTEXITCODE -eq 0 -and $Revision) { return ($Revision | Select-Object -First 1).Trim() }');
    Lines.Add('  return "Git commit not found: $Path"');
    Lines.Add('}');
    Lines.Add('$FPCPath = ' + QuotedStr(FPCPath));
    Lines.Add('$LazarusPath = ' + QuotedStr(LazarusPath));
    Lines.Add('$LazarusWidgetset = ' + QuotedStr(LazarusWidgetset));
    Lines.Add('$OS = Get-CimInstance -ClassName Win32_OperatingSystem');
    Lines.Add('$OSName = if ($OS.Caption) { $OS.Caption } else { [Environment]::OSVersion.VersionString }');
    Lines.Add('$OSBits = if ([Environment]::Is64BitOperatingSystem) { ''64-bit'' } else { ''32-bit'' }');
    Lines.Add('$Theme = ''could not be determined''');
    Lines.Add('try {');
    Lines.Add('  $LightTheme = (Get-ItemProperty -LiteralPath ''HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'' -Name AppsUseLightTheme -ErrorAction Stop).AppsUseLightTheme');
    Lines.Add('  if ($LightTheme -eq 0) { $Theme = ''Dark'' } elseif ($LightTheme -eq 1) { $Theme = ''Light'' }');
    Lines.Add('} catch {}');
    Lines.Add('$Output = @(');
    Lines.Add('  (''FPC commit: '' + (Get-Revision $FPCPath))');
    Lines.Add('  (''Lazarus commit: '' + (Get-Revision $LazarusPath))');
    Lines.Add('  (''Widgetset: '' + $LazarusWidgetset)');
    Lines.Add('  (''OS: '' + $OSName)');
    Lines.Add('  (''OS bitness: '' + $OSBits)');
    Lines.Add('  ''Graphics session: Desktop''');
    Lines.Add('  ''Window manager/compositor: Desktop Window Manager (DWM)''');
    Lines.Add('  ''Desktop environment: Windows''');
    Lines.Add('  (''Theme: '' + $Theme)');
    Lines.Add(')');
    Lines.Add('[Console]::WriteLine(($Output -join [Environment]::NewLine))');
    Result := Lines.Text;
  finally
    Lines.Free;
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
  {$IFDEF MSWINDOWS}
  FDefaultOutputFN := ExtractFilePath(Application.ExeName);
  {$ELSE}
  FDefaultOutputFN := GetUserDir;
  {$ENDIF}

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
    DialogOptionsEx := DialogOptionsEx - [ofPickFolders];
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
  for I := 0 to Parameters.Count - 1 do
    FProcUTF8.Parameters.Add(Parameters[I]);
  FProcUTF8.Options := [poUsePipes, poWaitOnExit, poStderrToOutPut];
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
      if ScriptPath <> '' then
      begin
        Parameters.Add(ScriptPath);
        Parameters.Add(deFPC.Directory);
        Parameters.Add(deLazarus.Directory);
        Parameters.Add(InterfaceBase.GetLCLWidgetTypeName);
        try
          mmSysInfo.Text := RunProcess('bash.exe', Parameters);
          Exit;
        except
          Parameters.Clear;
        end;
      end;

      Parameters.Add('-NoProfile');
      Parameters.Add('-NonInteractive');
      Parameters.Add('-Command');
      Parameters.Add(BuildWindowsInfoScript(deFPC.Directory, deLazarus.Directory,
        InterfaceBase.GetLCLWidgetTypeName));
      mmSysInfo.Text := RunProcess('powershell.exe', Parameters);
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

