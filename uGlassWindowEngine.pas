unit uGlassWindowEngine;

{ ============================================================================
  Pseudo-Transparent Glass Window Engine (Lazarus / LCL - Windows)
  ----------------------------------------------------------------------------
  Ported & refactored from CyLog Software "Transparent v1.1" (2000).
  - Shows a clean solid tint color while moving, resizing, or animating.
  - Re-captures the screen area behind the window and re-applies the active
    24-bit DIB filter (Monochrome, Emboss, Blur, Displace, Tint, 3D Bevel)
    once move/resize settles.
  ============================================================================ }

{$mode objfpc}{$H+}

interface

uses
  Windows, Messages, LMessages,
  Classes, SysUtils, Types, Graphics, Controls, Forms, ExtCtrls, Registry;

type


  TGlassFilter = (
    gfNormal = 0,
    gfMonochrome = 1,
    gfEmboss = 2,
    gfBlur = 3,
    gfDisplace = 4
    );

  TGlassCaptureMode = (
    gcmScreenBehind,
    gcmWallpaper
    );

  TGlassWindowEngine = class(TComponent)
  private
    FForm: TCustomForm;
    FDragSurface: TWinControl;
    FBackBmp: TBitmap;
    FMemDC: HDC;
    FRefreshTimer: TTimer;

    FFilter: TGlassFilter;
    FTint: boolean;
    FTintColor: TColor;
    FDragSolidColor: TColor;
    FBorder3D: boolean;
    FDrawBlackFrame: boolean;
    FDraggable: boolean;
    FShowHintText: boolean;
    FHintText: string;
    FAutoRefreshOnActivate: boolean;
    FCaptureMode: TGlassCaptureMode;
    FPaintOnDragSurface: boolean;

    FInSizeMove: boolean;
    FManualDragging: boolean;
    FDragStartScreen: TPoint;
    FDragStartFormPos: TPoint;

    { Chained original form events }
    FOldOnPaint: TNotifyEvent;
    FOldOnShow: TNotifyEvent;
    FOldOnActivate: TNotifyEvent;
    FOldOnResize: TNotifyEvent;
    FOldOnMouseDown: TMouseEvent;
    FOldOnMouseMove: TMouseMoveEvent;
    FOldOnMouseUp: TMouseEvent;

    { Chained original drag-surface events }
    FOldSurfaceOnPaint: TNotifyEvent;
    FOldSurfaceOnMouseDown: TMouseEvent;
    FOldSurfaceOnMouseUp: TMouseEvent;

    FOldWindowProc: TWndMethod;
    procedure HookWindowProc;
    procedure UnhookWindowProc;
    procedure FormWindowProc(var TheMessage: TLMessage);

    procedure SetFilter(AValue: TGlassFilter);
    procedure SetTint(AValue: boolean);
    procedure SetTintColor(AValue: TColor);
    procedure SetDragSolidColor(AValue: TColor);
    procedure SetBorder3D(AValue: boolean);
    procedure SetDrawBlackFrame(AValue: boolean);
    procedure SetShowHintText(AValue: boolean);
    procedure SetHintText(const AValue: string);
    procedure SetDragSurface(AValue: TWinControl);
    procedure SetPaintOnDragSurface(AValue: boolean);

    procedure HookFormEvents;
    procedure UnhookFormEvents;
    procedure HookSurfaceEvents;
    procedure UnhookSurfaceEvents;

    procedure PaintTargetCanvas(ACanvas: TCanvas; AWidth, AHeight: integer);
    procedure InvalidateTargets;

    procedure HandleFormPaint(Sender: TObject);
    procedure HandleFormShow(Sender: TObject);
    procedure HandleFormActivate(Sender: TObject);
    procedure HandleFormResize(Sender: TObject);
    procedure HandleFormMouseDown(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: integer);
    procedure HandleFormMouseMove(Sender: TObject; Shift: TShiftState; X, Y: integer);
    procedure HandleFormMouseUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: integer);

    procedure HandleSurfacePaint(Sender: TObject);
    procedure HandleSurfaceMouseDown(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: integer);
    procedure HandleSurfaceMouseUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: integer);

    procedure HandleRefreshTimer(Sender: TObject);

    function ActiveSolidColor: TColor;
    procedure ScheduleCaptureRefresh(ADelayMs: cardinal = 30);
    procedure RefreshActiveCapture;
    procedure ApplyFilterToBitmap(ABmp: TBitmap);
    procedure DrawFrameToBitmap(ABmp: TBitmap);
  public
    constructor Create(AForm: TCustomForm); reintroduce;
    destructor Destroy; override;

    { Call these around external move/resize/animation loops (e.g. TSidebarEngine) }
    procedure BeginMoveOrResize;
    procedure EndMoveOrResize;

    { Captures what is behind the form on screen and applies the active filter }
    procedure CaptureBehind;
    { Alternative mode: reads the desktop wallpaper from Windows Registry }
    procedure CaptureFromWallpaper;
    { Resizes the host form by delta pixels and refreshes the glass background }
    procedure ResizeBy(ADeltaW, ADeltaH: integer);

    property DragSurface: TWinControl read FDragSurface write SetDragSurface;
    property PaintOnDragSurface: boolean read FPaintOnDragSurface write SetPaintOnDragSurface default False;

    property Filter: TGlassFilter read FFilter write SetFilter default gfNormal;
    property Tint: boolean read FTint write SetTint default False;
    property TintColor: TColor read FTintColor write SetTintColor default clSkyBlue;
    property DragSolidColor: TColor read FDragSolidColor write SetDragSolidColor default clNone;
    property Border3D: boolean read FBorder3D write SetBorder3D default False;
    property DrawBlackFrame: boolean read FDrawBlackFrame write SetDrawBlackFrame default True;
    property Draggable: boolean read FDraggable write FDraggable default True;
    property ShowHintText: boolean read FShowHintText write SetShowHintText default False;
    property HintText: string read FHintText write SetHintText;
    property AutoRefreshOnActivate: boolean read FAutoRefreshOnActivate write FAutoRefreshOnActivate default True;
    property CaptureMode: TGlassCaptureMode read FCaptureMode write FCaptureMode default gcmScreenBehind;
    property BackgroundBitmap: TBitmap read FBackBmp;
  end;

implementation

type
  TCustomFormAccess = class(TCustomForm);
  TWinControlAccess = class(TWinControl);
  TCustomControlAccess = class(TCustomControl);
  TRGBByteArray = array[0..32767999] of byte;
  PRGBByteArray = ^TRGBByteArray;

const
  B_ = 0;
  G_ = 1;
  R_ = 2;

procedure DrawPartBMP(ACanvas: TCanvas; X, Y, W, H, XRel, YRel: integer; ABmp: TBitmap);
var
  TmpDC: HDC;
  OldObj: HGDIOBJ;
begin
  TmpDC := CreateCompatibleDC(ACanvas.Handle);
  if TmpDC = 0 then Exit;
  try
    OldObj := SelectObject(TmpDC, ABmp.Handle);
    BitBlt(ACanvas.Handle, X, Y, W, H, TmpDC, XRel, YRel, SRCCOPY);
    SelectObject(TmpDC, OldObj);
  finally
    DeleteDC(TmpDC);
  end;
end;

{ ---------------------------------------------------------------------------- }
{ Lifecycle                                                                    }
{ ---------------------------------------------------------------------------- }

constructor TGlassWindowEngine.Create(AForm: TCustomForm);
begin
  inherited Create(AForm);
  if AForm = nil then
    raise Exception.Create('TGlassWindowEngine requires a valid TCustomForm instance.');

  FForm := AForm;
  FForm.DoubleBuffered := True;

  FBackBmp := TBitmap.Create;
  FMemDC := CreateCompatibleDC(0);

  FRefreshTimer := TTimer.Create(Self);
  FRefreshTimer.Enabled := False;
  FRefreshTimer.Interval := 30;
  FRefreshTimer.OnTimer := @HandleRefreshTimer;

  FFilter := gfNormal;
  FTint := False;
  FTintColor := clSkyBlue;
  FDragSolidColor := clNone;
  FBorder3D := False;
  FDrawBlackFrame := True;
  FDraggable := True;
  FShowHintText := False;
  FHintText := 'Right-Click for the menu';
  FAutoRefreshOnActivate := True;
  FCaptureMode := gcmScreenBehind;
  FPaintOnDragSurface := False;

  FInSizeMove := False;
  FManualDragging := False;

  HookFormEvents;
  HookWindowProc;
end;

destructor TGlassWindowEngine.Destroy;
begin
  if FRefreshTimer <> nil then
    FRefreshTimer.Enabled := False;
  UnhookWindowProc;
  UnhookSurfaceEvents;
  UnhookFormEvents;
  if FMemDC <> 0 then
  begin
    DeleteDC(FMemDC);
    FMemDC := 0;
  end;
  FreeAndNil(FBackBmp);
  inherited Destroy;
end;

{ ---------------------------------------------------------------------------- }
{ Event & window message chaining                                              }
{ ---------------------------------------------------------------------------- }

procedure TGlassWindowEngine.HookFormEvents;
var
  F: TCustomFormAccess;
begin
  F := TCustomFormAccess(FForm);
  FOldOnPaint := F.OnPaint;
  FOldOnShow := F.OnShow;
  FOldOnActivate := F.OnActivate;
  FOldOnResize := F.OnResize;
  FOldOnMouseDown := F.OnMouseDown;
  FOldOnMouseMove := F.OnMouseMove;
  FOldOnMouseUp := F.OnMouseUp;

  F.OnPaint := @HandleFormPaint;
  F.OnShow := @HandleFormShow;
  F.OnActivate := @HandleFormActivate;
  F.OnResize := @HandleFormResize;
  F.OnMouseDown := @HandleFormMouseDown;
  F.OnMouseMove := @HandleFormMouseMove;
  F.OnMouseUp := @HandleFormMouseUp;
end;

procedure TGlassWindowEngine.UnhookFormEvents;
var
  F: TCustomFormAccess;
begin
  if FForm = nil then Exit;
  F := TCustomFormAccess(FForm);
  F.OnPaint := FOldOnPaint;
  F.OnShow := FOldOnShow;
  F.OnActivate := FOldOnActivate;
  F.OnResize := FOldOnResize;
  F.OnMouseDown := FOldOnMouseDown;
  F.OnMouseMove := FOldOnMouseMove;
  F.OnMouseUp := FOldOnMouseUp;
end;

procedure TGlassWindowEngine.HookSurfaceEvents;
var
  S: TWinControlAccess;
  CC: TCustomControlAccess;
begin
  if FDragSurface = nil then Exit;
  S := TWinControlAccess(FDragSurface);
  FOldSurfaceOnMouseDown := S.OnMouseDown;
  FOldSurfaceOnMouseUp := S.OnMouseUp;
  S.OnMouseDown := @HandleSurfaceMouseDown;
  S.OnMouseUp := @HandleSurfaceMouseUp;

  if FDragSurface is TCustomControl then
  begin
    CC := TCustomControlAccess(FDragSurface);
    FOldSurfaceOnPaint := CC.OnPaint;
    CC.OnPaint := @HandleSurfacePaint;
  end;
end;

procedure TGlassWindowEngine.UnhookSurfaceEvents;
var
  S: TWinControlAccess;
  CC: TCustomControlAccess;
begin
  if FDragSurface = nil then Exit;
  S := TWinControlAccess(FDragSurface);
  S.OnMouseDown := FOldSurfaceOnMouseDown;
  S.OnMouseUp := FOldSurfaceOnMouseUp;

  if FDragSurface is TCustomControl then
  begin
    CC := TCustomControlAccess(FDragSurface);
    CC.OnPaint := FOldSurfaceOnPaint;
  end;
end;

procedure TGlassWindowEngine.SetDragSurface(AValue: TWinControl);
begin
  if FDragSurface = AValue then Exit;
  UnhookSurfaceEvents;
  FDragSurface := AValue;
  if FDragSurface <> nil then
  begin
    FDragSurface.DoubleBuffered := True;
    HookSurfaceEvents;
  end;
end;

procedure TGlassWindowEngine.SetPaintOnDragSurface(AValue: boolean);
begin
  if FPaintOnDragSurface = AValue then Exit;
  FPaintOnDragSurface := AValue;
  InvalidateTargets;
end;

procedure TGlassWindowEngine.HookWindowProc;
begin
  if (FForm <> nil) and (not Assigned(FOldWindowProc)) then
  begin
    FOldWindowProc := FForm.WindowProc;
    FForm.WindowProc := @FormWindowProc;
  end;
end;

procedure TGlassWindowEngine.UnhookWindowProc;
begin
  if (FForm <> nil) and Assigned(FOldWindowProc) then
  begin
    FForm.WindowProc := FOldWindowProc;
    FOldWindowProc := nil;
  end;
end;

function TGlassWindowEngine.ActiveSolidColor: TColor;
begin
  if FDragSolidColor <> clNone then
    Result := FDragSolidColor
  else
    Result := FTintColor;
end;

procedure TGlassWindowEngine.InvalidateTargets;
begin
  if (FForm <> nil) and FForm.HandleAllocated and FForm.Visible then
    FForm.Invalidate;
  if FPaintOnDragSurface and (FDragSurface <> nil) and FDragSurface.HandleAllocated and FDragSurface.Visible then
    FDragSurface.Invalidate;
end;

procedure TGlassWindowEngine.BeginMoveOrResize;
begin
  FRefreshTimer.Enabled := False;
  if not FInSizeMove then
  begin
    FInSizeMove := True;
    InvalidateTargets;
  end;
end;

procedure TGlassWindowEngine.EndMoveOrResize;
begin
  FRefreshTimer.Enabled := False;
  FInSizeMove := False;
  FManualDragging := False;
  if (FForm <> nil) and FForm.Visible then
    RefreshActiveCapture;
end;

procedure TGlassWindowEngine.ScheduleCaptureRefresh(ADelayMs: cardinal);
begin
  if (FForm = nil) or (not FForm.Visible) then Exit;
  FRefreshTimer.Enabled := False;
  FRefreshTimer.Interval := ADelayMs;
  FRefreshTimer.Enabled := True;
end;

procedure TGlassWindowEngine.HandleRefreshTimer(Sender: TObject);
begin
  FRefreshTimer.Enabled := False;
  if (not FInSizeMove) and (not FManualDragging) and (FForm <> nil) and FForm.Visible then
    RefreshActiveCapture;
end;

procedure TGlassWindowEngine.FormWindowProc(var TheMessage: TLMessage);
begin
  case TheMessage.Msg of
    WM_ERASEBKGND:
    begin
      TheMessage.Result := 1;
      Exit;
    end;

    WM_ENTERSIZEMOVE, WM_SIZING, WM_MOVING:
    begin
      BeginMoveOrResize;
    end;

    WM_CAPTURECHANGED:
    begin
      if FManualDragging then
        EndMoveOrResize;
    end;
  end;

  if Assigned(FOldWindowProc) then
    FOldWindowProc(TheMessage);

  if TheMessage.Msg = WM_EXITSIZEMOVE then
    EndMoveOrResize;
end;

procedure TGlassWindowEngine.RefreshActiveCapture;
begin
  if FCaptureMode = gcmWallpaper then
    CaptureFromWallpaper
  else
    CaptureBehind;
end;

procedure TGlassWindowEngine.PaintTargetCanvas(ACanvas: TCanvas; AWidth, AHeight: integer);
var
  SolidCol: TColor;
begin
  if (ACanvas = nil) or (AWidth <= 0) or (AHeight <= 0) then Exit;

  if FInSizeMove or FManualDragging then
  begin
    SolidCol := ActiveSolidColor;
    ACanvas.Brush.Style := bsSolid;
    ACanvas.Brush.Color := SolidCol;
    ACanvas.FillRect(Rect(0, 0, AWidth, AHeight));

    if FDrawBlackFrame then
    begin
      ACanvas.Pen.Color := clBlack;
      ACanvas.Brush.Style := bsClear;
      ACanvas.Rectangle(0, 0, AWidth, AHeight);
    end;
  end
  else if (FBackBmp <> nil) and (FBackBmp.Width > 0) and (FBackBmp.Height > 0) then
  begin
    BitBlt(ACanvas.Handle, 0, 0, AWidth, AHeight,
      FBackBmp.Canvas.Handle, 0, 0, SRCCOPY);
  end;

  if FShowHintText and (FHintText <> '') and (not FInSizeMove) and (not FManualDragging) then
  begin
    SetBkMode(ACanvas.Handle, TRANSPARENT);
    ACanvas.Font.Style := [fsBold];
    ACanvas.Font.Color := clLime;
    ACanvas.TextOut(8, 8, FHintText);
    FShowHintText := False;
  end;
end;

procedure TGlassWindowEngine.HandleFormPaint(Sender: TObject);
begin
  PaintTargetCanvas(FForm.Canvas, FForm.ClientWidth, FForm.ClientHeight);
  if Assigned(FOldOnPaint) then
    FOldOnPaint(Sender);
end;

procedure TGlassWindowEngine.HandleSurfacePaint(Sender: TObject);
begin
  if FPaintOnDragSurface and (FDragSurface is TCustomControl) then
    PaintTargetCanvas(TCustomControlAccess(FDragSurface).Canvas,
      FDragSurface.ClientWidth, FDragSurface.ClientHeight);
  if Assigned(FOldSurfaceOnPaint) then
    FOldSurfaceOnPaint(Sender);
end;

procedure TGlassWindowEngine.HandleFormShow(Sender: TObject);
begin
  ScheduleCaptureRefresh(20);
  if Assigned(FOldOnShow) then
    FOldOnShow(Sender);
end;

procedure TGlassWindowEngine.HandleFormActivate(Sender: TObject);
begin
  if FAutoRefreshOnActivate and (not FInSizeMove) and (not FManualDragging) then
    ScheduleCaptureRefresh(20);
  if Assigned(FOldOnActivate) then
    FOldOnActivate(Sender);
end;

procedure TGlassWindowEngine.HandleFormResize(Sender: TObject);
begin
  if FForm.Visible then
  begin
    if FInSizeMove then
      InvalidateTargets
    else
      ScheduleCaptureRefresh(35);
  end;
  if Assigned(FOldOnResize) then
    FOldOnResize(Sender);
end;

procedure TGlassWindowEngine.HandleFormMouseDown(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: integer);
begin
  if FDraggable and (Button = mbLeft) and (FDragSurface = nil) then
  begin
    FManualDragging := True;
    GetCursorPos(FDragStartScreen);
    FDragStartFormPos := Point(FForm.Left, FForm.Top);
    BeginMoveOrResize;
  end;
  if Assigned(FOldOnMouseDown) then
    FOldOnMouseDown(Sender, Button, Shift, X, Y);
end;

procedure TGlassWindowEngine.HandleFormMouseMove(Sender: TObject; Shift: TShiftState; X, Y: integer);
var
  CurPos: TPoint;
begin
  if FManualDragging then
  begin
    if (GetAsyncKeyState(VK_LBUTTON) and $8000) = 0 then
      EndMoveOrResize
    else if GetCursorPos(CurPos) then
    begin
      FForm.SetBounds(
        FDragStartFormPos.X + (CurPos.X - FDragStartScreen.X),
        FDragStartFormPos.Y + (CurPos.Y - FDragStartScreen.Y),
        FForm.Width,
        FForm.Height
        );
    end;
  end;
  if Assigned(FOldOnMouseMove) then
    FOldOnMouseMove(Sender, Shift, X, Y);
end;

procedure TGlassWindowEngine.HandleFormMouseUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: integer);
begin
  if Button = mbLeft then
    EndMoveOrResize;
  if Assigned(FOldOnMouseUp) then
    FOldOnMouseUp(Sender, Button, Shift, X, Y);
end;

procedure TGlassWindowEngine.HandleSurfaceMouseDown(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: integer);
begin
  if FDraggable and (Button = mbLeft) then
    BeginMoveOrResize;
  if Assigned(FOldSurfaceOnMouseDown) then
    FOldSurfaceOnMouseDown(Sender, Button, Shift, X, Y);
end;

procedure TGlassWindowEngine.HandleSurfaceMouseUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: integer);
begin
  if Button = mbLeft then
    EndMoveOrResize;
  if Assigned(FOldSurfaceOnMouseUp) then
    FOldSurfaceOnMouseUp(Sender, Button, Shift, X, Y);
end;

{ ---------------------------------------------------------------------------- }
{ Property setters                                                             }
{ ---------------------------------------------------------------------------- }

procedure TGlassWindowEngine.SetFilter(AValue: TGlassFilter);
begin
  if FFilter = AValue then Exit;
  FFilter := AValue;
  if FForm.Visible and (not FInSizeMove) then RefreshActiveCapture;
end;

procedure TGlassWindowEngine.SetTint(AValue: boolean);
begin
  if FTint = AValue then Exit;
  FTint := AValue;
  if FForm.Visible and (not FInSizeMove) then RefreshActiveCapture;
end;

procedure TGlassWindowEngine.SetTintColor(AValue: TColor);
begin
  if FTintColor = AValue then Exit;
  FTintColor := AValue;
  if FInSizeMove then
    InvalidateTargets
  else if FTint and FForm.Visible then
    RefreshActiveCapture;
end;

procedure TGlassWindowEngine.SetDragSolidColor(AValue: TColor);
begin
  if FDragSolidColor = AValue then Exit;
  FDragSolidColor := AValue;
  if FInSizeMove then
    InvalidateTargets;
end;

procedure TGlassWindowEngine.SetBorder3D(AValue: boolean);
begin
  if FBorder3D = AValue then Exit;
  FBorder3D := AValue;
  if FForm.Visible and (not FInSizeMove) then RefreshActiveCapture;
end;

procedure TGlassWindowEngine.SetDrawBlackFrame(AValue: boolean);
begin
  if FDrawBlackFrame = AValue then Exit;
  FDrawBlackFrame := AValue;
  if FForm.Visible then
  begin
    if FInSizeMove then
      InvalidateTargets
    else
      RefreshActiveCapture;
  end;
end;

procedure TGlassWindowEngine.SetShowHintText(AValue: boolean);
begin
  FShowHintText := AValue;
  InvalidateTargets;
end;

procedure TGlassWindowEngine.SetHintText(const AValue: string);
begin
  FHintText := AValue;
  if FShowHintText then
    InvalidateTargets;
end;

procedure TGlassWindowEngine.ResizeBy(ADeltaW, ADeltaH: integer);
var
  NewW, NewH: integer;
begin
  NewW := FForm.ClientWidth + ADeltaW;
  NewH := FForm.ClientHeight + ADeltaH;
  if (NewW > 32) and (NewH > 32) then
  begin
    BeginMoveOrResize;
    try
      FForm.ClientWidth := NewW;
      FForm.ClientHeight := NewH;
    finally
      EndMoveOrResize;
    end;
  end;
end;

{ ---------------------------------------------------------------------------- }
{ Pixel filter pipeline (24-bit DIB)                                           }
{ ---------------------------------------------------------------------------- }

procedure TGlassWindowEngine.ApplyFilterToBitmap(ABmp: TBitmap);
const
  Weight: array[-1..1, -1..1] of double = (
    (0.7, 1.0, 0.7),
    (1.0, 1.0, 1.0),
    (0.7, 1.0, 0.7)
    );
var
  BI: TBitmapInfo;
  Res: integer;
  Buf1, Buf2, HelpP: pointer;
  X, Q1, Q2: PRGBByteArray;
  SumR, SumG, SumB, Divider: double;
  Off: array[-1..1, -1..1] of integer;
  I, J, K, L: integer;
  Off1, Off2: integer;
  R1, G1, B1, NewVal, New1, New2: integer;
  F: double;
  TintRGB: TColorRef;
  TintR, TintG, TintB: integer;
  RowOffset, OffRow, OffR, OffG, OffB: integer;
begin
  BI := Default(TBitmapInfo);
  BI.bmiHeader.biSize := SizeOf(TBitmapInfoHeader);

  Res := GetDIBits(FMemDC, ABmp.Handle, 0, 0, nil, BI, DIB_RGB_COLORS);
  if (Res = 0) or (BI.bmiHeader.biBitCount <> 24) or (BI.bmiHeader.biSizeImage = 0) or (BI.bmiHeader.biHeight = 0) then
    Exit;

  GetMem(Buf1, BI.bmiHeader.biSizeImage);
  GetMem(Buf2, BI.bmiHeader.biSizeImage);
  try
    Res := GetDIBits(FMemDC, ABmp.Handle, 0, BI.bmiHeader.biHeight, Buf1, BI, DIB_RGB_COLORS);
    if Res = 0 then Exit;

    RowOffset := integer(BI.bmiHeader.biSizeImage) div Abs(BI.bmiHeader.biHeight);

    TintRGB := ColorToRGB(FTintColor);
    TintR := TintRGB and $0000FF;
    TintG := (TintRGB and $00FF00) shr 8;
    TintB := (TintRGB and $FF0000) shr 16;

    case FFilter of
      gfNormal:
        if FTint then
        begin
          X := Buf1;
          for J := 0 to BI.bmiHeader.biHeight - 1 do
          begin
            OffRow := J * RowOffset;
            for I := 0 to BI.bmiHeader.biWidth - 1 do
            begin
              OffR := I * 3 + R_ + OffRow;
              OffG := I * 3 + G_ + OffRow;
              OffB := I * 3 + B_ + OffRow;
              X^[OffR] := (X^[OffR] + TintR) div 2;
              X^[OffG] := (X^[OffG] + TintG) div 2;
              X^[OffB] := (X^[OffB] + TintB) div 2;
            end;
          end;
        end;

      gfMonochrome:
      begin
        X := Buf1;
        for J := 0 to BI.bmiHeader.biHeight - 1 do
        begin
          OffRow := J * RowOffset;
          for I := 0 to BI.bmiHeader.biWidth - 1 do
          begin
            OffR := I * 3 + R_ + OffRow;
            OffG := I * 3 + G_ + OffRow;
            OffB := I * 3 + B_ + OffRow;
            R1 := X^[OffR];
            G1 := X^[OffG];
            B1 := X^[OffB];
            NewVal := Round(R1 * 0.3 + G1 * 0.3 + B1 * 0.4) mod 256;
            if FTint then
            begin
              X^[OffR] := (NewVal + TintR) div 2;
              X^[OffG] := (NewVal + TintG) div 2;
              X^[OffB] := (NewVal + TintB) div 2;
            end
            else
            begin
              X^[OffR] := NewVal;
              X^[OffG] := NewVal;
              X^[OffB] := NewVal;
            end;
          end;
        end;
      end;

      gfEmboss:
      begin
        X := Buf1;
        for J := 0 to BI.bmiHeader.biHeight - 2 do
        begin
          OffRow := J * RowOffset;
          for I := BI.bmiHeader.biWidth - 1 downto 1 do
          begin
            OffR := I * 3 + R_ + OffRow;
            OffG := I * 3 + G_ + OffRow;
            OffB := I * 3 + B_ + OffRow;
            R1 := X^[OffR];
            G1 := X^[OffG];
            B1 := X^[OffB];
            New1 := Round(R1 * 0.3 + G1 * 0.3 + B1 * 0.4) mod 256;

            R1 := 255 - X^[((I - 1) * 3) + R_ + (J + 1) * RowOffset];
            G1 := 255 - X^[((I - 1) * 3) + G_ + (J + 1) * RowOffset];
            B1 := 255 - X^[((I - 1) * 3) + B_ + (J + 1) * RowOffset];
            New2 := Round(R1 * 0.3 + G1 * 0.3 + B1 * 0.4) mod 256;

            if FTint then
            begin
              X^[OffR] := (New1 + New2 + TintR) div 3;
              X^[OffG] := (New1 + New2 + TintG) div 3;
              X^[OffB] := (New1 + New2 + TintB) div 3;
            end
            else
            begin
              X^[OffR] := (New1 + New2) div 2;
              X^[OffG] := (New1 + New2) div 2;
              X^[OffB] := (New1 + New2) div 2;
            end;
          end;
        end;

        for J := 0 to BI.bmiHeader.biHeight - 1 do
        begin
          I := BI.bmiHeader.biWidth - 1;
          X^[R_ + J * RowOffset] := X^[(I * 3) + R_ + J * RowOffset];
          X^[G_ + J * RowOffset] := X^[(I * 3) + G_ + J * RowOffset];
          X^[B_ + J * RowOffset] := X^[(I * 3) + B_ + J * RowOffset];
        end;
        for I := 0 to BI.bmiHeader.biWidth - 2 do
        begin
          J := BI.bmiHeader.biHeight - 1;
          X^[(I * 3) + R_ + J * RowOffset] := X^[(I * 3) + R_];
          X^[(I * 3) + G_ + J * RowOffset] := X^[(I * 3) + G_];
          X^[(I * 3) + B_ + J * RowOffset] := X^[(I * 3) + B_];
        end;
      end;

      gfBlur:
      begin
        Q1 := Buf1;
        Q2 := Buf2;
        for J := 0 to BI.bmiHeader.biHeight - 1 do
          for I := 0 to BI.bmiHeader.biWidth - 1 do
          begin
            SumR := 0;
            SumG := 0;
            SumB := 0;
            Divider := 0;
            for K := -1 to 1 do
              for L := -1 to 1 do
                if (I + K >= 0) and (I + K < BI.bmiHeader.biWidth) and (J + L >= 0) and (J + L < BI.bmiHeader.biHeight) then
                begin
                  Off[K, L] := ((I + K) * 3) + (J + L) * RowOffset;
                  SumR := SumR + Weight[K, L] * Q1^[Off[K, L] + R_];
                  SumG := SumG + Weight[K, L] * Q1^[Off[K, L] + G_];
                  SumB := SumB + Weight[K, L] * Q1^[Off[K, L] + B_];
                  Divider := Divider + Weight[K, L];
                end;
            if FTint then
            begin
              Q2^[Off[0, 0] + R_] := (Round(SumR / Divider) + TintR) div 2;
              Q2^[Off[0, 0] + G_] := (Round(SumG / Divider) + TintG) div 2;
              Q2^[Off[0, 0] + B_] := (Round(SumB / Divider) + TintB) div 2;
            end
            else
            begin
              Q2^[Off[0, 0] + R_] := Round(SumR / Divider);
              Q2^[Off[0, 0] + G_] := Round(SumG / Divider);
              Q2^[Off[0, 0] + B_] := Round(SumB / Divider);
            end;
          end;
        HelpP := Buf2;
        Buf2 := Buf1;
        Buf1 := HelpP;
      end;

      gfDisplace:
      begin
        Q1 := Buf1;
        Q2 := Buf2;
        for J := 0 to BI.bmiHeader.biHeight - 1 do
          for I := 0 to BI.bmiHeader.biWidth - 1 do
          begin
            repeat
              K := I + Random(5) - 2;
            until (K >= 0) and (K <= BI.bmiHeader.biWidth - 1);
            repeat
              L := J + Random(5) - 2;
            until (L >= 0) and (L <= BI.bmiHeader.biHeight - 1);
            Off1 := (I * 3) + J * RowOffset;
            Off2 := (K * 3) + L * RowOffset;
            if FTint then
            begin
              Q2^[Off1 + R_] := (Q1^[Off2 + R_] + TintR) div 2;
              Q2^[Off1 + G_] := (Q1^[Off2 + G_] + TintG) div 2;
              Q2^[Off1 + B_] := (Q1^[Off2 + B_] + TintB) div 2;
            end
            else
            begin
              Q2^[Off1 + R_] := Q1^[Off2 + R_];
              Q2^[Off1 + G_] := Q1^[Off2 + G_];
              Q2^[Off1 + B_] := Q1^[Off2 + B_];
            end;
          end;
        HelpP := Buf2;
        Buf2 := Buf1;
        Buf1 := HelpP;
      end;
    end;

    if FBorder3D then
    begin
      X := Buf1;
      for J := 0 to BI.bmiHeader.biHeight - 1 do
        for I := 0 to BI.bmiHeader.biWidth - 1 do
        begin
          F := 1.0;
          if (I = 1) or (J = BI.bmiHeader.biHeight - 2) then
            F := 1.5
          else if (I = BI.bmiHeader.biWidth - 2) or (J = 1) then
            F := 0.75;

          if F <> 1.0 then
          begin
            R1 := Round(F * X^[(I * 3) + R_ + J * RowOffset]);
            G1 := Round(F * X^[(I * 3) + G_ + J * RowOffset]);
            B1 := Round(F * X^[(I * 3) + B_ + J * RowOffset]);
            if F > 1.0 then
            begin
              if R1 > 255 then R1 := 255;
              if G1 > 255 then G1 := 255;
              if B1 > 255 then B1 := 255;
            end;
            X^[(I * 3) + R_ + J * RowOffset] := R1;
            X^[(I * 3) + G_ + J * RowOffset] := G1;
            X^[(I * 3) + B_ + J * RowOffset] := B1;
          end;
        end;
    end;

    SetDIBitsToDevice(ABmp.Canvas.Handle, 0, 0, BI.bmiHeader.biWidth, BI.bmiHeader.biHeight,
      0, 0, 0, BI.bmiHeader.biHeight, Buf1, BI, DIB_RGB_COLORS);
  finally
    FreeMem(Buf1, BI.bmiHeader.biSizeImage);
    FreeMem(Buf2, BI.bmiHeader.biSizeImage);
  end;
end;

procedure TGlassWindowEngine.DrawFrameToBitmap(ABmp: TBitmap);
begin
  if FDrawBlackFrame and (ABmp <> nil) and (ABmp.Width > 0) and (ABmp.Height > 0) then
  begin
    ABmp.Canvas.Pen.Color := clBlack;
    ABmp.Canvas.Brush.Style := bsClear;
    ABmp.Canvas.Rectangle(0, 0, ABmp.Width, ABmp.Height);
  end;
end;

{ ---------------------------------------------------------------------------- }
{ Screen & Wallpaper capture                                                   }
{ ---------------------------------------------------------------------------- }

procedure TGlassWindowEngine.CaptureBehind;
var
  hMyRgn, hRgn, hTmpRgn, hTmpRgn2, hSumRgn: THandle;
  RC, WRC: TRect;
  ScreenDC: HDC;
  CurWnd: HWND;
begin
  if (FForm = nil) or (not FForm.HandleAllocated) then Exit;
  if (FForm.ClientWidth <= 0) or (FForm.ClientHeight <= 0) then Exit;
  if FInSizeMove or FManualDragging then Exit;

  FBackBmp.Width := FForm.ClientWidth;
  FBackBmp.Height := FForm.ClientHeight;
  FBackBmp.PixelFormat := pf24bit;

  WRC := Default(TRect);
  RC := Default(TRect);

  hMyRgn := CreateRectRgn(0, 0, 0, 0);
  hSumRgn := CreateRectRgn(0, 0, 0, 0);
  hTmpRgn := CreateRectRgn(0, 0, 0, 0);
  hTmpRgn2 := CreateRectRgn(0, 0, 0, 0);
  hRgn := CreateRectRgn(0, 0, 0, 0);
  try
    GetWindowRect(FForm.Handle, WRC);
    if GetWindowRgn(FForm.Handle, hMyRgn) = ERROR then
      SetRectRgn(hMyRgn, WRC.Left, WRC.Top, WRC.Right, WRC.Bottom)
    else
      OffsetRgn(hMyRgn, WRC.Left, WRC.Top);

    RC.Left := WRC.Left + 10000;
    RC.Right := WRC.Right + 10000;
    RC.Top := WRC.Top + 10000;
    RC.Bottom := WRC.Bottom + 10000;
    MoveWindow(FForm.Handle, RC.Left, RC.Top, RC.Right - RC.Left, RC.Bottom - RC.Top, False);

    CurWnd := FForm.Handle;
    while True do
    begin
      CurWnd := GetNextWindow(CurWnd, GW_HWNDNEXT);
      if CurWnd = 0 then Break;
      if IsWindowVisible(CurWnd) then
      begin
        GetWindowRect(CurWnd, RC);
        if GetWindowRgn(CurWnd, hRgn) = ERROR then
          SetRectRgn(hRgn, RC.Left, RC.Top, RC.Right, RC.Bottom)
        else
          OffsetRgn(hRgn, RC.Left, RC.Top);

        if CombineRgn(hTmpRgn, hMyRgn, hRgn, RGN_AND) <> NULLREGION then
        begin
          if CombineRgn(hTmpRgn2, hTmpRgn, hSumRgn, RGN_DIFF) <> NULLREGION then
          begin
            OffsetRgn(hTmpRgn2, -RC.Left, -RC.Top);
            RedrawWindow(CurWnd, nil, hTmpRgn2,
              RDW_FRAME or RDW_INVALIDATE or RDW_UPDATENOW or RDW_ALLCHILDREN or RDW_ERASENOW or RDW_INTERNALPAINT);
            CombineRgn(hSumRgn, hSumRgn, hTmpRgn, RGN_OR);
          end;
        end;
      end;
    end;

    ScreenDC := GetDC(0);
    try
      BitBlt(FBackBmp.Canvas.Handle, 0, 0, FForm.ClientWidth, FForm.ClientHeight, ScreenDC, WRC.Left, WRC.Top, SRCCOPY);
    finally
      ReleaseDC(0, ScreenDC);
    end;

    ApplyFilterToBitmap(FBackBmp);
    DrawFrameToBitmap(FBackBmp);

    MoveWindow(FForm.Handle, WRC.Left, WRC.Top, WRC.Right - WRC.Left, WRC.Bottom - WRC.Top, True);
    InvalidateTargets;
  finally
    DeleteObject(hMyRgn);
    DeleteObject(hSumRgn);
    DeleteObject(hTmpRgn);
    DeleteObject(hTmpRgn2);
    DeleteObject(hRgn);
  end;
end;

procedure TGlassWindowEngine.CaptureFromWallpaper;
var
  Reg: TRegistry;
  WallBmp: TBitmap;
  WallFile: string;
  WallStyle, WallTile: integer;
  I, J, OffsetX, OffsetY: integer;
begin
  if (FForm = nil) or (FForm.ClientWidth <= 0) or (FForm.ClientHeight <= 0) then Exit;

  FBackBmp.Width := FForm.ClientWidth;
  FBackBmp.Height := FForm.ClientHeight;
  FBackBmp.PixelFormat := pf24bit;

  WallFile := '';
  WallStyle := 0;
  WallTile := 0;

  Reg := TRegistry.Create(KEY_READ);
  try
    Reg.RootKey := HKEY_CURRENT_USER;
    if Reg.OpenKeyReadOnly('\Control Panel\Desktop') then
    begin
      if Reg.ValueExists('Wallpaper') then
        WallFile := Reg.ReadString('Wallpaper');
      if Reg.ValueExists('WallpaperStyle') then
        WallStyle := StrToIntDef(Reg.ReadString('WallpaperStyle'), 0);
      if Reg.ValueExists('TileWallpaper') then
        WallTile := StrToIntDef(Reg.ReadString('TileWallpaper'), 0);
      Reg.CloseKey;
    end;
  finally
    Reg.Free;
  end;

  if (WallFile = '') or (not FileExists(WallFile)) or (WallStyle <> 0) then Exit;

  WallBmp := TBitmap.Create;
  try
    WallBmp.LoadFromFile(WallFile);
    if (WallBmp.Width <= 0) or (WallBmp.Height <= 0) then Exit;

    case WallTile of
      0:
        DrawPartBMP(FBackBmp.Canvas, 0, 0, FBackBmp.Width, FBackBmp.Height, 0, 0, WallBmp);
      1:
      begin
        OffsetX := FForm.Left mod WallBmp.Width;
        OffsetY := FForm.Top mod WallBmp.Height;
        for I := 0 to (FBackBmp.Width div WallBmp.Width) + 1 do
          for J := 0 to (FBackBmp.Height div WallBmp.Height) + 1 do
            DrawPartBMP(FBackBmp.Canvas, I * WallBmp.Width - OffsetX, J * WallBmp.Height - OffsetY,
              WallBmp.Width, WallBmp.Height, 0, 0, WallBmp);
      end;
    end;

    ApplyFilterToBitmap(FBackBmp);
    DrawFrameToBitmap(FBackBmp);
    InvalidateTargets;
  finally
    WallBmp.Free;
  end;
end;

end.
