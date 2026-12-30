unit u_linux_info;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Process, Forms, Controls, Graphics, Dialogs, EditBtn,
  StdCtrls, ActnList, Clipbrd, UTF8Process;

type

  { TForm1 }

  TForm1 = class(TForm)
    actGetInfo: TAction;
    actCopyToClipboard: TAction;
    actList: TActionList;
    Button1: TButton;
    Button2: TButton;
    deFPC: TDirectoryEdit;
    deLazarus: TDirectoryEdit;
    Label1: TLabel;
    Label2: TLabel;
    Label3: TLabel;
    mmSysInfo: TMemo;
    ProcUTF8: TProcessUTF8;
    procedure FormCreate(Sender: TObject);
    procedure actGetInfoExecute(Sender: TObject);
    procedure actCopyToClipboardExecute(Sender: TObject);
  private
    function RunProcess(const Executable: string; Parameters: TStrings): string;
  public

  end;

var
  Form1: TForm1;

implementation

{$R *.lfm}

{ TForm1 }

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

function BuildWindowsInfoScript(const FPCPath, LazarusPath: string): string;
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

procedure TForm1.FormCreate(Sender: TObject);
begin
  with mmSysInfo do
  begin
    Clear;
    ReadOnly := True;
    ScrollBars := ssAutoVertical;
    WantTabs := True;
  end;
end;

function TForm1.RunProcess(const Executable: string; Parameters: TStrings): string;
var
  Buffer: array[0..4095] of Byte;
  BufferText: RawByteString;
  BytesRead: LongInt;
  OldLength: LongInt;
  I: Integer;
begin
  ProcUTF8.Active := False;
  ProcUTF8.Executable := Executable;
  ProcUTF8.Parameters.Clear;
  for I := 0 to Parameters.Count - 1 do
    ProcUTF8.Parameters.Add(Parameters[I]);
  ProcUTF8.Options := [poUsePipes, poWaitOnExit, poStderrToOutPut];
  ProcUTF8.Execute;

  BufferText := '';
  repeat
    BytesRead := ProcUTF8.Output.Read(Buffer, SizeOf(Buffer));
    if BytesRead > 0 then
    begin
      OldLength := Length(BufferText);
      SetLength(BufferText, OldLength + BytesRead);
      Move(Buffer[0], BufferText[OldLength + 1], BytesRead);
    end;
  until BytesRead <= 0;

  Result := UTF8Decode(BufferText);
  if ProcUTF8.ExitStatus <> 0 then
  begin
    if Result <> '' then
      Result := Result + LineEnding;
    Result := Result + Format('Process exited with code %d.', [ProcUTF8.ExitStatus]);
  end;
end;

procedure TForm1.actGetInfoExecute(Sender: TObject);
var
  ScriptPath: string;
  Parameters: TStringList;
begin
  mmSysInfo.Clear;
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
      Parameters.Add(BuildWindowsInfoScript(deFPC.Directory, deLazarus.Directory));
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
      mmSysInfo.Text := RunProcess('/bin/bash', Parameters);
      {$ENDIF}
    except
      on E: Exception do
      begin
        mmSysInfo.Clear;
        mmSysInfo.Lines.Add('Failed to get system information: ' + E.Message);
      end;
    end;
  finally
    Parameters.Free;
  end;
end;

procedure TForm1.actCopyToClipboardExecute(Sender: TObject);
begin
  Clipboard.AsText := mmSysInfo.Text;
end;

end.

