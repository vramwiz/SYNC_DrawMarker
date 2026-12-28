unit DrawMarker_EmbeddedColorPicker;

// Adapted from SYNC_Lyrics_DisplaySettingsColorPanel.pas.

interface

uses
  System.Classes, Vcl.Controls, Vcl.Graphics, ColorPickerHueBar, ColorPickerSVArea;

type
  TDisplaySettingsEmbeddedColorPicker = class(TCustomControl)
  private
    FColor: TColor;
    FCurrentHue: Double;
    FHueBar: TColorPickerHueBar;
    FSVArea: TColorPickerSVArea;
    FUpdating: Boolean;
    FOnChange: TNotifyEvent;
    procedure HueBarChange(Sender: TObject);
    procedure SetColor(const Value: TColor);
    procedure SVAreaChange(Sender: TObject);
    procedure SyncControls;
  protected
    procedure Resize; override;
  public
    constructor Create(AOwner: TComponent); override;
    property HueBar: TColorPickerHueBar read FHueBar;
    property SVArea: TColorPickerSVArea read FSVArea;
    property Color: TColor read FColor write SetColor;
    property OnChange: TNotifyEvent read FOnChange write FOnChange;
  end;

implementation

uses
  Winapi.Windows, ColorPickerColorMath;

constructor TDisplaySettingsEmbeddedColorPicker.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  if AOwner is TWinControl then
    Parent := TWinControl(AOwner);
  FCurrentHue := 0;
  FHueBar := TColorPickerHueBar.Create(Self);
  FHueBar.Parent := Self;
  FHueBar.Align := alRight;
  FHueBar.OnChange := HueBarChange;
  FSVArea := TColorPickerSVArea.Create(Self);
  FSVArea.Parent := Self;
  FSVArea.Align := alClient;
  FSVArea.OnChange := SVAreaChange;
  Color := clWhite;
end;

procedure TDisplaySettingsEmbeddedColorPicker.HueBarChange(Sender: TObject);
var
  Saturation: Double;
  Value: Double;
begin
  if FUpdating then
    Exit;
  FCurrentHue := ColorHue(FHueBar.Color);
  ColorToSv(FColor, Saturation, Value);
  FColor := HsvToColor(FCurrentHue, Saturation, Value);
  SyncControls;
  if Assigned(FOnChange) then
    FOnChange(Self);
end;

procedure TDisplaySettingsEmbeddedColorPicker.Resize;
begin
  inherited;
  if (FHueBar <> nil) and not (csDestroying in ComponentState) then
    FHueBar.Width := MulDiv(24, CurrentPPI, 96);
end;

procedure TDisplaySettingsEmbeddedColorPicker.SetColor(const Value: TColor);
var
  ColorValue: Double;
  Hue: Double;
  Saturation: Double;
begin
  FColor := ColorToRGB(Value);
  ColorToHsv(FColor, Hue, Saturation, ColorValue);
  if (Saturation > 0.000001) and (ColorValue > 0) then
    FCurrentHue := Hue;
  SyncControls;
end;

procedure TDisplaySettingsEmbeddedColorPicker.SVAreaChange(Sender: TObject);
begin
  if FUpdating then
    Exit;
  FColor := FSVArea.Color;
  SyncControls;
  if Assigned(FOnChange) then
    FOnChange(Self);
end;

procedure TDisplaySettingsEmbeddedColorPicker.SyncControls;
begin
  if FUpdating then
    Exit;
  FUpdating := True;
  try
    FHueBar.Color := HsvToColor(FCurrentHue, 1, 1);
    FSVArea.BaseColor := HsvToColor(FCurrentHue, 1, 1);
    FSVArea.Color := FColor;
  finally
    FUpdating := False;
  end;
end;

end.
