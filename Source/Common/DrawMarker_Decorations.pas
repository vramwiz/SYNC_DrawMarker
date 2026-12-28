unit DrawMarker_Decorations;

interface

uses System.Types, AviUtl2FilterTypes, DrawMarker_Model;

function ApplyMarkerDecoration(const Pixels: TRGBAPixels; Width, Height: Integer;
  ScaleX, ScaleY: Single; const Decoration: TMarkerDecoration): TRect;

implementation

uses System.Math;

type
  TAlphaMask = TArray<Byte>;

function InkBounds(const Pixels: TRGBAPixels; Width, Height: Integer): TRect;
var X, Y, Row: Integer;
begin
  Result := Rect(Width, Height, 0, 0);
  for Y := 0 to Height - 1 do
  begin
    Row := Y * Width;
    X := 0;
    while (X < Width) and (Pixels[Row + X].A = 0) do Inc(X);
    if X = Width then Continue;
    Result.Left := Min(Result.Left, X);
    Result.Top := Min(Result.Top, Y);
    Result.Bottom := Y + 1;
    X := Width - 1;
    while Pixels[Row + X].A = 0 do Dec(X);
    Result.Right := Max(Result.Right, X + 1);
  end;
end;

procedure SpreadMask(var Mask, Scratch: TAlphaMask; Width, Height, Radius: Integer);
var Queue: TArray<Integer>; AxisRadius, DiagonalRadius, X, Y: Integer;

  procedure SpreadLine(const Source, Dest: TAlphaMask; First, Step, Count, Reach: Integer);
  var Head, Tail, Next, I, Limit: Integer;
  begin
    Head := 0;
    Tail := 0;
    Next := 0;
    for I := 0 to Count - 1 do
    begin
      Limit := Min(Count - 1, I + Reach);
      while Next <= Limit do
      begin
        while (Tail > Head) and (Source[First + Queue[Tail - 1] * Step] <=
          Source[First + Next * Step]) do Dec(Tail);
        Queue[Tail] := Next;
        Inc(Tail);
        Inc(Next);
      end;
      while Queue[Head] < I - Reach do Inc(Head);
      Dest[First + I * Step] := Source[First + Queue[Head] * Step];
    end;
  end;

begin
  SetLength(Queue, Max(Width, Height));
  // 水平・垂直と斜めの最大値フィルターで円形に近い縁を作る。
  DiagonalRadius := 0;
  if Radius > 2 then DiagonalRadius := Round(Radius * 0.29289322);
  AxisRadius := Radius - 2 * DiagonalRadius;
  if AxisRadius > 0 then
  begin
    for Y := 0 to Height - 1 do SpreadLine(Mask, Scratch, Y * Width, 1, Width, AxisRadius);
    for X := 0 to Width - 1 do SpreadLine(Scratch, Mask, X, Width, Height, AxisRadius);
  end;
  if DiagonalRadius > 0 then
  begin
    for X := 0 to Width - 1 do
      SpreadLine(Mask, Scratch, X, Width + 1, Min(Width - X, Height), DiagonalRadius);
    for Y := 1 to Height - 1 do
      SpreadLine(Mask, Scratch, Y * Width, Width + 1, Min(Width, Height - Y), DiagonalRadius);
    for X := 0 to Width - 1 do
      SpreadLine(Scratch, Mask, X, Width - 1, Min(X + 1, Height), DiagonalRadius);
    for Y := 1 to Height - 1 do
      SpreadLine(Scratch, Mask, Y * Width + Width - 1, Width - 1,
        Min(Width, Height - Y), DiagonalRadius);
  end;
end;

procedure BlurMask(const Source, Scratch, Dest: TAlphaMask; Width, Height, Radius: Integer);
var X, Y: Integer;

  procedure BlurLine(const Input, Output: TAlphaMask; First, Step, Count: Integer);
  var I, Sum, KernelWidth: Integer;
  begin
    KernelWidth := Radius * 2 + 1;
    Sum := 0;
    for I := 0 to Min(Count - 1, Radius) do Inc(Sum, Input[First + I * Step]);
    for I := 0 to Count - 1 do
    begin
      Output[First + I * Step] := (Sum + Radius) div KernelWidth;
      if I >= Radius then Dec(Sum, Input[First + (I - Radius) * Step]);
      if I + Radius + 1 < Count then Inc(Sum, Input[First + (I + Radius + 1) * Step]);
    end;
  end;

begin
  for Y := 0 to Height - 1 do BlurLine(Source, Scratch, Y * Width, 1, Width);
  for X := 0 to Width - 1 do BlurLine(Scratch, Dest, X, Width, Height);
end;

function ApplyMarkerDecoration(const Pixels: TRGBAPixels; Width, Height: Integer;
  ScaleX, ScaleY: Single; const Decoration: TMarkerDecoration): TRect;
const
  MaxRenderRadius = 128;
  ShadowBlur = 3;
  ShadowOpacity = 160;
var
  Ink, Work, Paint: TRect;
  Mask, Scratch, Shadow: TAlphaMask;
  X, Y, Index, Row, Pad, WorkWidth, WorkHeight, OutlineRadius, BlurRadius, OffsetX, OffsetY: Integer;
  InkWeight, EdgeWeight, ShadowWeight, Alpha, EdgeRed, EdgeGreen, EdgeBlue,
    ShadowRed, ShadowGreen, ShadowBlue: Integer;
  Scale, EdgeStrength: Single;
  Pixel: PPIXEL_RGBA;

  function AlphaAt(const Data: TAlphaMask; X, Y: Integer): Byte;
  begin
    if (X < Work.Left) or (X >= Work.Right) or (Y < Work.Top) or (Y >= Work.Bottom) then Exit(0);
    Result := Data[(Y - Work.Top) * WorkWidth + X - Work.Left];
  end;

begin
  Result := TRect.Empty;
  if not Decoration.Enabled or (Length(Pixels) = 0) then Exit;
  Ink := InkBounds(Pixels, Width, Height);
  if Ink.IsEmpty then Exit;
  Result := Ink;
  Scale := Min(ScaleX, ScaleY);

  OutlineRadius := 0;
  EdgeStrength := 1;
  if Decoration.OutlineEnabled and (Decoration.OutlineWidth > 0) then
  begin
    OutlineRadius := EnsureRange(Round(Decoration.OutlineWidth * Scale), 1, MaxRenderRadius);
    EdgeStrength := Min(1.0, Decoration.OutlineWidth * Scale);
  end;
  OffsetX := 0;
  OffsetY := 0;
  BlurRadius := 0;
  if Decoration.ShadowEnabled then
  begin
    OffsetX := Round(Decoration.ShadowX * ScaleX);
    OffsetY := Round(Decoration.ShadowY * ScaleY);
    BlurRadius := Min(MaxRenderRadius, Round(ShadowBlur * Scale));
  end;

  // 画面外まで計算し、シフトした影が画面内に戻る部分も残す。
  Pad := OutlineRadius + BlurRadius;
  Work := Rect(Ink.Left - Pad, Ink.Top - Pad, Ink.Right + Pad, Ink.Bottom + Pad);
  WorkWidth := Work.Width;
  WorkHeight := Work.Height;
  SetLength(Mask, WorkWidth * WorkHeight);
  for Y := Ink.Top to Ink.Bottom - 1 do
  begin
    Row := Y * Width;
    Index := (Y - Work.Top) * WorkWidth - Work.Left;
    for X := Ink.Left to Ink.Right - 1 do Mask[Index + X] := Pixels[Row + X].A;
  end;
  if (OutlineRadius > 0) or (BlurRadius > 0) then SetLength(Scratch, Length(Mask));
  if OutlineRadius > 0 then SpreadMask(Mask, Scratch, WorkWidth, WorkHeight, OutlineRadius);
  if EdgeStrength < 1 then
    for Y := Work.Top to Work.Bottom - 1 do
    begin
      Row := Y * Width;
      Index := (Y - Work.Top) * WorkWidth - Work.Left;
      for X := Work.Left to Work.Right - 1 do
      begin
        InkWeight := 0;
        if Ink.Contains(Point(X, Y)) then InkWeight := Pixels[Row + X].A;
        Mask[Index + X] := InkWeight + Round((Mask[Index + X] - InkWeight) * EdgeStrength);
      end;
    end;
  if Decoration.ShadowEnabled then
  begin
    Shadow := Mask;
    if BlurRadius > 0 then
    begin
      Shadow := nil;
      SetLength(Shadow, Length(Mask));
      BlurMask(Mask, Scratch, Shadow, WorkWidth, WorkHeight, BlurRadius);
    end;
  end;

  Paint := Rect(Max(0, Work.Left + Min(0, OffsetX)), Max(0, Work.Top + Min(0, OffsetY)),
    Min(Width, Work.Right + Max(0, OffsetX)), Min(Height, Work.Bottom + Max(0, OffsetY)));
  EdgeRed := (Decoration.OutlineRGB shr 16) and 255;
  EdgeGreen := (Decoration.OutlineRGB shr 8) and 255;
  EdgeBlue := Decoration.OutlineRGB and 255;
  ShadowRed := (Decoration.ShadowRGB shr 16) and 255;
  ShadowGreen := (Decoration.ShadowRGB shr 8) and 255;
  ShadowBlue := Decoration.ShadowRGB and 255;
  for Y := Paint.Top to Paint.Bottom - 1 do
  begin
    Index := Y * Width + Paint.Left;
    for X := Paint.Left to Paint.Right - 1 do
    begin
      Pixel := @Pixels[Index];
      Inc(Index);
      InkWeight := Pixel^.A;
      if InkWeight = 255 then Continue;
      EdgeWeight := 0;
      if OutlineRadius > 0 then EdgeWeight := Max(0, AlphaAt(Mask, X, Y) - InkWeight);
      Alpha := InkWeight + EdgeWeight;
      ShadowWeight := 0;
      if Decoration.ShadowEnabled then
        ShadowWeight := (AlphaAt(Shadow, X - OffsetX, Y - OffsetY) * ShadowOpacity *
          (255 - Alpha) + 32512) div 65025;
      if EdgeWeight + ShadowWeight = 0 then Continue;
      Inc(Alpha, ShadowWeight);
      Pixel^.R := (Pixel^.R * InkWeight + EdgeRed * EdgeWeight + ShadowRed * ShadowWeight + Alpha div 2) div Alpha;
      Pixel^.G := (Pixel^.G * InkWeight + EdgeGreen * EdgeWeight + ShadowGreen * ShadowWeight + Alpha div 2) div Alpha;
      Pixel^.B := (Pixel^.B * InkWeight + EdgeBlue * EdgeWeight + ShadowBlue * ShadowWeight + Alpha div 2) div Alpha;
      Pixel^.A := Alpha;
    end;
  end;
end;

end.
