unit DrawMarker_DecorationOverlay;

// Adapted from SYNC_Lyrics_CharacterDecorationOverlay.pas.

interface

uses
  System.Types,
  Vcl.Graphics,
  DrawMarker_Model;

type
  TDecorationDragMode = (ddNone, ddOutlineWidth, ddShadowOffset);
  TMarkerDecorationOverlay = record
  private
    FBounds: TRect;
    FSettings: TMarkerDecoration;
    FDragMode: TDecorationDragMode;
    FScale: Double;
    FPreviewRect: TRect;
    FPPI: Integer;
  public
    // Captures resolved settings and preview geometry for one paint or hit-test pass.
    class function Create(const Bounds: TRect; const Settings: TMarkerDecoration;
      DragMode: TDecorationDragMode; Scale: Double;
      const PreviewRect: TRect; PPI: Integer): TMarkerDecorationOverlay; static;
    // Returns a control rectangle after decoration offsets and viewport clamping.
    function HandleRect(Mode: TDecorationDragMode): TRect;
    // Returns an enabled control under PointValue, or ddNone.
    function HitTest(const PointValue: TPoint): TDecorationDragMode;
    // Draws enabled controls and the dragged value; leaves Canvas styling changed.
    procedure Draw(Canvas: TCanvas);
  end;

implementation

uses
  System.Math,
  System.SysUtils,
  Winapi.Windows,
  SYNC_Lyrics_ContrastGuides;

class function TMarkerDecorationOverlay.Create(const Bounds: TRect;
  const Settings: TMarkerDecoration; DragMode: TDecorationDragMode;
  Scale: Double; const PreviewRect: TRect;
  PPI: Integer): TMarkerDecorationOverlay;
begin
  Result.FBounds := Bounds;
  Result.FSettings := Settings;
  Result.FDragMode := DragMode;
  Result.FScale := Scale;
  Result.FPreviewRect := PreviewRect;
  Result.FPPI := PPI;
end;

function TMarkerDecorationOverlay.HandleRect(
  Mode: TDecorationDragMode): TRect;
var
  Center: TPoint;
  Extent: Integer;
  Gap: Integer;
  Scale: Double;
  Other, Overlap: TRect;
begin
  Result := TRect.Empty;
  if IsRectEmpty(FBounds) then
    Exit;
  Extent := MulDiv(24, FPPI, 96);
  Gap := MulDiv(10, FPPI, 96);
  Scale := FScale;
  if Scale <= 0 then Scale := 1;
  case Mode of
    ddOutlineWidth:
      Center := Point(FBounds.Right + Gap + Extent div 2,
        FBounds.Top - Gap - Extent div 2);
    ddShadowOffset:
      Center := Point(FBounds.Right + Gap + Extent div 2 +
        Round(FSettings.ShadowX * Scale),
        FBounds.Bottom + Gap + Extent div 2 +
        Round(FSettings.ShadowY * Scale));
  else
    Exit;
  end;
  if Mode = ddOutlineWidth then Inc(Center.X, Round(FSettings.OutlineWidth * Scale));
  Center.X := EnsureRange(Center.X, Extent div 2, Max(Extent div 2, FPreviewRect.Width - Extent div 2));
  Center.Y := EnsureRange(Center.Y, Extent div 2,
    Max(Extent div 2, FPreviewRect.Height - Extent div 2));
  Result := Rect(Center.X - Extent div 2, Center.Y - Extent div 2,
    Center.X + Extent div 2, Center.Y + Extent div 2);
  if (Mode = ddShadowOffset) and FSettings.OutlineEnabled then
  begin
    Other := HandleRect(ddOutlineWidth);
    if IntersectRect(Overlap, Result, Other) then
    begin
      if Other.Left >= Extent + Gap then OffsetRect(Result, Other.Left - Gap - Result.Right, 0)
      else if Other.Right + Extent + Gap <= FPreviewRect.Width then
        OffsetRect(Result, Other.Right + Gap - Result.Left, 0)
      else if Other.Bottom + Extent + Gap <= FPreviewRect.Height then
        OffsetRect(Result, 0, Other.Bottom + Gap - Result.Top);
    end;
  end;
end;

function TMarkerDecorationOverlay.HitTest(
  const PointValue: TPoint): TDecorationDragMode;
begin
  Result := ddNone;
  if IsRectEmpty(FBounds) then Exit;
  if FSettings.OutlineEnabled and PtInRect(HandleRect(ddOutlineWidth), PointValue) then
    Exit(ddOutlineWidth);
  if FSettings.ShadowEnabled and PtInRect(HandleRect(ddShadowOffset), PointValue) then
    Exit(ddShadowOffset);
end;

procedure TMarkerDecorationOverlay.Draw(Canvas: TCanvas);
const
  MODES: array[0..1] of TDecorationDragMode = (ddOutlineWidth, ddShadowOffset);
  LABELS: array[0..1] of string = ('縁', 'XY');
var
  Anchor: TPoint;
  Handle: TRect;
  I: Integer;
  Mode: TDecorationDragMode;
  TextRect: TRect;
  ValueRect: TRect;
  ValueText: string;
begin
  if IsRectEmpty(FBounds) then Exit;
  for I := Low(MODES) to High(MODES) do
  begin
    Mode := MODES[I];
    if (Mode = ddOutlineWidth) and not FSettings.OutlineEnabled then Continue;
    if (Mode = ddShadowOffset) and not FSettings.ShadowEnabled then Continue;
    Handle := HandleRect(Mode);
    Anchor.X := FBounds.Right;
    if Mode = ddOutlineWidth then Anchor.Y := FBounds.Top
    else Anchor.Y := FBounds.Bottom;
    DrawContrastDashedLine(Canvas, Anchor, Handle.CenterPoint, FPPI);
    Canvas.Pen.Style := psSolid;
    Canvas.Pen.Width := 1;
    if FDragMode = Mode then Canvas.Pen.Color := clAqua
    else Canvas.Pen.Color := RGB(210, 210, 210);
    Canvas.Brush.Style := bsSolid;
    Canvas.Brush.Color := RGB(48, 48, 48);
    Canvas.RoundRect(Handle.Left, Handle.Top, Handle.Right, Handle.Bottom,
      MulDiv(5, FPPI, 96), MulDiv(5, FPPI, 96));
    TextRect := Handle;
    Canvas.Brush.Style := bsClear;
    Canvas.Font.Name := 'Yu Gothic UI';
    Canvas.Font.Height := -MulDiv(11, FPPI, 96);
    Canvas.Font.Style := [fsBold];
    Canvas.Font.Color := RGB(230, 230, 230);
    DrawText(Canvas.Handle, PChar(LABELS[I]), Length(LABELS[I]), TextRect,
      DT_CENTER or DT_VCENTER or DT_SINGLELINE or DT_NOPREFIX);
    if FDragMode <> Mode then Continue;
    if Mode = ddOutlineWidth then ValueText := IntToStr(FSettings.OutlineWidth) + ' px'
    else ValueText := Format('X %d  Y %d', [FSettings.ShadowX, FSettings.ShadowY]);
    ValueRect := Handle;
    InflateRect(ValueRect, MulDiv(20, FPPI, 96), 0);
    OffsetRect(ValueRect, 0, Handle.Height + MulDiv(4, FPPI, 96));
    if ValueRect.Bottom > FPreviewRect.Height then
      OffsetRect(ValueRect, 0, -Handle.Height * 2 -
        MulDiv(8, FPPI, 96));
    Canvas.Brush.Style := bsSolid;
    Canvas.Brush.Color := RGB(35, 35, 35);
    Canvas.Pen.Color := clAqua;
    if ValueRect.Left < 0 then OffsetRect(ValueRect, -ValueRect.Left, 0);
    if ValueRect.Right > FPreviewRect.Width then
      OffsetRect(ValueRect, FPreviewRect.Width - ValueRect.Right, 0);
    Canvas.RoundRect(ValueRect.Left, ValueRect.Top, ValueRect.Right,
      ValueRect.Bottom, MulDiv(5, FPPI, 96),
      MulDiv(5, FPPI, 96));
    Canvas.Brush.Style := bsClear;
    Canvas.Font.Style := [];
    Canvas.Font.Color := RGB(235, 235, 235);
    DrawText(Canvas.Handle, PChar(ValueText), Length(ValueText), ValueRect,
      DT_CENTER or DT_VCENTER or DT_SINGLELINE or DT_NOPREFIX);
  end;
end;

end.
