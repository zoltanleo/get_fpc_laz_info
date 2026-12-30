unit u_linux_info;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, Dialogs, EditBtn, StdCtrls,
  UTF8Process;

type

  { TForm1 }

  TForm1 = class(TForm)
    deFPC: TDirectoryEdit;
    deLazarus: TDirectoryEdit;
    Label1: TLabel;
    Label2: TLabel;
    Label3: TLabel;
    Memo1: TMemo;
    ProcessUTF8_1: TProcessUTF8;
  private

  public

  end;

var
  Form1: TForm1;

implementation

{$R *.lfm}

end.

