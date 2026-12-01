unit MainForm;

{$mode ObjFPC}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, Dialogs, ExtCtrls, StdCtrls,
  Menus, uGlassWindowEngine;

type

  { TfrmMain }

  TfrmMain = class(TForm)
    cm3DBorder: TMenuItem;
    cmAbout: TMenuItem;
    cmBlur: TMenuItem;
    cmDecHeight: TMenuItem;
    cmDecreaseWidth: TMenuItem;
    cmDisplace: TMenuItem;
    cmEmboss: TMenuItem;
    cmIncHeight: TMenuItem;
    cmIncreaseWidth: TMenuItem;
    cmMonochrome: TMenuItem;
    cmNormal: TMenuItem;
    cmSelectColor: TMenuItem;
    cmTint: TMenuItem;
    dlgColor: TColorDialog;
    Label1: TLabel;
    Label2: TLabel;
    Separator1: TMenuItem;
    mniExit: TMenuItem;
    N1: TMenuItem;
    N2: TMenuItem;
    N3: TMenuItem;
    N4: TMenuItem;
    PopupMenu1: TPopupMenu;
    mniAbout: TMenuItem;

    procedure btnCloseClick(Sender: TObject);

    procedure cm3DBorderClick(Sender: TObject);
    procedure cmAboutClick(Sender: TObject);
    procedure cmDecHeightClick(Sender: TObject);
    procedure cmDecreaseWidthClick(Sender: TObject);

    procedure cmIncHeightClick(Sender: TObject);
    procedure cmIncreaseWidthClick(Sender: TObject);
    procedure cmNormalClick(Sender: TObject);
    procedure cmSelectColorClick(Sender: TObject);
    procedure cmTintClick(Sender: TObject);

    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);

    procedure mniExitClick(Sender: TObject);
  private

    FGlass: TGlassWindowEngine;

    procedure SyncFilterChecks;
  public

  end;

var
  frmMain: TfrmMain;

implementation

{$R *.lfm}

{ TfrmMain }
procedure TfrmMain.SyncFilterChecks;
begin
  cmNormal.Checked := FGlass.Filter = gfNormal;
  cmMonochrome.Checked := FGlass.Filter = gfMonochrome;
  cmEmboss.Checked := FGlass.Filter = gfEmboss;
  cmBlur.Checked := FGlass.Filter = gfBlur;
  cmDisplace.Checked := FGlass.Filter = gfDisplace;
  Self.Paint;
end;


procedure TfrmMain.btnCloseClick(Sender: TObject);
begin
  Close;
end;

procedure TfrmMain.cm3DBorderClick(Sender: TObject);
begin
  cm3DBorder.Checked := not cm3DBorder.Checked;
  FGlass.Border3D := cm3DBorder.Checked;
end;

procedure TfrmMain.cmAboutClick(Sender: TObject);
begin
  ShowMessage('GlassWindowEngine v0.1'#13#10 + 'by Fabio Lucci');
end;

procedure TfrmMain.cmDecHeightClick(Sender: TObject);
begin
  FGlass.ResizeBy(0, -32);
end;

procedure TfrmMain.cmDecreaseWidthClick(Sender: TObject);
begin
  FGlass.ResizeBy(-32, 0);
end;


procedure TfrmMain.cmIncHeightClick(Sender: TObject);
begin
  FGlass.ResizeBy(0, 32);
end;

procedure TfrmMain.cmIncreaseWidthClick(Sender: TObject);
begin
  FGlass.ResizeBy(32, 0);
end;

procedure TfrmMain.cmNormalClick(Sender: TObject);
var
  Item: TMenuItem;
begin
  if not (Sender is TMenuItem) then Exit;
  Item := TMenuItem(Sender);
  FGlass.Filter := TGlassFilter(Item.Tag);
  SyncFilterChecks;
end;

procedure TfrmMain.cmSelectColorClick(Sender: TObject);
begin
  if dlgColor.Execute then
  begin
    FGlass.TintColor := dlgColor.Color;
    if not FGlass.Tint then
    begin
      FGlass.Tint := True;
      cmTint.Checked := True;
    end;
  end;
end;

procedure TfrmMain.cmTintClick(Sender: TObject);
begin
  cmTint.Checked := not cmTint.Checked;
  FGlass.Tint := cmTint.Checked;
end;

procedure TfrmMain.FormCreate(Sender: TObject);
begin

  BorderStyle := bsNone;
  PopupMenu := PopupMenu1;

  cmNormal.Tag := Ord(gfNormal);
  cmMonochrome.Tag := Ord(gfMonochrome);
  cmEmboss.Tag := Ord(gfEmboss);
  cmBlur.Tag := Ord(gfBlur);
  cmDisplace.Tag := Ord(gfDisplace);


  //FGlass.DragSurface := DragBackground;
  //FGlass.PaintOnDragSurface := True;

  FGlass := TGlassWindowEngine.Create(Self);
  FGlass.Filter := gfNormal;
  FGlass.Tint := cmTint.Checked;
  FGlass.TintColor := $00202020;
  FGlass.Border3D := cm3DBorder.Checked;
  FGlass.Draggable := True;
  FGlass.ShowHintText := True;
  FGlass.HintText := 'Right-Click for the menu';
  SyncFilterChecks;

end;

procedure TfrmMain.FormDestroy(Sender: TObject);
begin
  FreeAndNil(FGlass);
end;


procedure TfrmMain.mniExitClick(Sender: TObject);
begin
  Close;
end;

end.
