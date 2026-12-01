# GlassWindowEngine

Pseudo-transparent "glass" windows for Lazarus / LCL on Windows — in one unit, no external dependencies.

Finestre "vetro" pseudo-trasparenti per Lazarus / LCL su Windows — una sola unit, senza dipendenze esterne.

[English](#english) | [Italiano](#italiano)

---

## English

### What it is

`TGlassWindowEngine` (unit `uGlassWindowEngine.pas`) is a non-visual `TComponent` that gives a Lazarus form a fake-transparency / frosted-glass effect without using layered windows or DWM composition.

It works in two states:

1. **While the window is moving, resizing or animating** — the background is replaced by a flat solid colour (`DragSolidColor`, or `TintColor` if the former is `clNone`), optionally framed in black. This keeps dragging fast and clean; no screen capture is attempted during the motion.
2. **Once the motion settles** — the engine captures the screen area behind the form, applies a 24-bit DIB pixel filter (and optionally a tint / 3D bevel), and paints the result as the form background. The illusion is that you are seeing the desktop through the window.

It is a port and refactor of CyLog Software's *Transparent v1.1* (2000).

### Features

- Five filters: none (`gfNormal`), monochrome, emboss, blur, displace.
- Optional colour tint blended into every filtered pixel.
- Optional 3D bevel border and black frame.
- Two capture sources: the live screen behind the window, or the desktop wallpaper read from the registry.
- Form can be dragged by clicking anywhere on its client area (borderless windows), or through a dedicated drag surface control.
- Chains (does not destroy) the form's existing `OnPaint`, `OnShow`, `OnActivate`, `OnResize` and mouse events, plus the form's `WindowProc`.
- Small API for calling `BeginMoveOrResize` / `EndMoveOrResize` around external animation loops.
- `ResizeBy()` to resize the form while keeping the glass effect consistent.

### Requirements

- Lazarus / Free Pascal, `{$mode objfpc}{$H+}`.
- **Windows only**: the unit uses `Windows`, `Messages`, `Registry` and Win32 GDI calls (`GetDIBits`, `SetDIBitsToDevice`, `BitBlt`, regions, `MoveWindow`, `RedrawWindow`). It will not compile on Linux or macOS.
- The host form must have a handle allocated and be visible before a capture can be made.

### Usage

Create the engine when the form is created and free it when the form is destroyed. The constructor takes the target form as its only argument.

```pascal
uses uGlassWindowEngine;

type
  TfrmMain = class(TForm)
  private
    FGlass: TGlassWindowEngine;
  end;

procedure TfrmMain.FormCreate(Sender: TObject);
begin
  BorderStyle := bsNone;  // borderless looks best for the glass effect
  FGlass := TGlassWindowEngine.Create(Self);
  FGlass.Filter      := gfNormal;
  FGlass.Tint        := True;
  FGlass.TintColor   := $00202020;   // dark smoke
  FGlass.Border3D    := True;
  FGlass.Draggable   := True;
  FGlass.ShowHintText := True;
  FGlass.HintText    := 'Right-Click for the menu';
end;

procedure TfrmMain.FormDestroy(Sender: TObject);
begin
  FreeAndNil(FGlass);
end;
```

Switch filter at runtime:

```pascal
FGlass.Filter := gfBlur;
```

Resize from code (the engine suppresses the glass capture during the change and refreshes afterwards):

```pascal
FGlass.ResizeBy(32, 0);   // delta width, delta height
```

Drive an external animation loop:

```pascal
FGlass.BeginMoveOrResize;
try
  // ... move / resize / animate the form here ...
finally
  FGlass.EndMoveOrResize;
end;
```

Manual capture, if you want to force a refresh:

```pascal
FGlass.CaptureBehind;        // current CaptureMode = gcmScreenBehind
FGlass.CaptureFromWallpaper; // gcmWallpaper
```

Use a separate panel/image as the drag surface instead of the whole form:

```pascal
FGlass.DragSurface := DragBackground;   // a TWinControl
FGlass.PaintOnDragSurface := True;      // paint the glass on it too
```

### Properties and methods

| Name | Type | Default | Meaning |
|---|---|---|---|
| `Filter` | `TGlassFilter` | `gfNormal` | Active pixel filter. |
| `Tint` | `Boolean` | `False` | Blend `TintColor` into the filtered pixels. |
| `TintColor` | `TColor` | `clSkyBlue` | Colour used for tinting and, by default, for the solid drag colour. |
| `DragSolidColor` | `TColor` | `clNone` | Flat colour shown while moving/resizing; `clNone` falls back to `TintColor`. |
| `Border3D` | `Boolean` | `False` | Adds a light/dark bevel along the inner edges. |
| `DrawBlackFrame` | `Boolean` | `True` | 1-pixel black outline. |
| `Draggable` | `Boolean` | `True` | Allow dragging the form. |
| `DragSurface` | `TWinControl` | `nil` | Optional dedicated drag control; when set, the form's own mouse drag fallback is disabled. |
| `PaintOnDragSurface` | `Boolean` | `False` | Also paint the glass on the drag surface (must be a `TCustomControl`). |
| `ShowHintText` | `Boolean` | `False` | Draw `HintText` once at (8,8) in bold lime; resets to `False` after drawing. |
| `HintText` | `string` | `'Right-Click for the menu'` | Text used by `ShowHintText`. |
| `AutoRefreshOnActivate` | `Boolean` | `True` | Re-capture shortly after the form is activated. |
| `CaptureMode` | `TGlassCaptureMode` | `gcmScreenBehind` | `gcmScreenBehind` or `gcmWallpaper`. |
| `BackgroundBitmap` | `TBitmap` (read-only) | — | The 24-bit bitmap holding the current filtered background. |

Methods: `BeginMoveOrResize`, `EndMoveOrResize`, `CaptureBehind`, `CaptureFromWallpaper`, `ResizeBy(ADeltaW, ADeltaH)`.

### Capture modes

- **`gcmScreenBehind` (default)** — temporarily moves the form 10,000 pixels off-screen, forces the windows underneath to repaint in the exposed region, copies that region from the screen DC with `BitBlt`, filters it, then moves the form back. This is what produces the "see-through" look.
- **`gcmWallpaper`** — reads `Wallpaper`, `WallpaperStyle` and `TileWallpaper` from `HKCU\Control Panel\Desktop` and uses the wallpaper bitmap instead. Only the legacy centered/tiled styles are supported: the capture is abandoned when `WallpaperStyle <> 0`.

### How it works (short version)

The engine hooks the form's `WindowProc` to intercept `WM_ERASEBKGND`, `WM_ENTERSIZEMOVE`, `WM_SIZING`, `WM_MOVING`, `WM_CAPTURECHANGED` and `WM_EXITSIZEMOVE`, and hooks the form's paint/show/activate/resize/mouse events so that it can paint the glass and pass the event on to your own handlers. A 30 ms `TTimer` schedules the capture once movement has stopped. The pixel filters operate on a raw 24-bit DIB fetched with `GetDIBits` and written back with `SetDIBitsToDevice`.

### Notes and limitations

- The filter pipeline bails out if the bitmap is not 24-bit.
- `gfDisplace` uses `Random()`; call `Randomize` once at startup if you want a different displacement pattern each run.
- The screen-behind trick assumes the form can be moved to positive off-screen coordinates; unusual negative-coordinate multi-monitor layouts may behave oddly.
- The demo project (`GlassForm.lpr` / `mainform.pas`) shows the engine in action: right-click the window to switch filters, pick a tint colour, toggle the 3D border, and resize it.
- The unit header credits CyLog Software (2000). No explicit licence text is included in the source — add one before redistributing.

---

## Italiano

### Cos'è

`TGlassWindowEngine` (unit `uGlassWindowEngine.pas`) è un `TComponent` non visuale che dà a una form Lazarus un effetto "vetro"/pseudo-trasparenza, senza usare finestre layered né la composizione DWM.

Funziona in due stati:

1. **Mentre la finestra si sposta, si ridimensiona o è animata** — lo sfondo viene sostituito da un colore pieno (`DragSolidColor`, oppure `TintColor` se il primo è `clNone`), eventualmente con un bordo nero. Così il trascinamento resta veloce e non viene fatto alcun capture dello schermo durante il movimento.
2. **Quando il movimento finisce** — il motore cattura l'area dello schermo dietro la form, applica un filtro pixel su DIB a 24 bit (e, se voluto, una tinta / un bisello 3D) e disegna il risultato come sfondo della form. L'effetto è quello di vedere il desktop attraverso la finestra.

È un port e un refactoring di *Transparent v1.1* di CyLog Software (2000).

### Funzionalità

- Cinque filtri: nessuno (`gfNormal`), monocromatico, emboss, blur, displace.
- Tinta di colore opzionale, mescolata con ogni pixel filtrato.
- Bordo 3D opzionale e cornice nera.
- Due sorgenti di cattura: lo schermo dietro la finestra, o lo sfondo del desktop letto dal registry.
- La form può essere trascinata cliccando in qualsiasi punto della sua area client (finestre senza bordo), oppure tramite un controllo "drag surface" dedicato.
- Incatena (non sovrascrive) gli eventi esistenti della form: `OnPaint`, `OnShow`, `OnActivate`, `OnResize` e mouse, oltre alla `WindowProc`.
- Piccola API per racchiudere loop di animazione esterni con `BeginMoveOrResize` / `EndMoveOrResize`.
- `ResizeBy()` per ridimensionare la form mantenendo coerente l'effetto vetro.

### Requisiti

- Lazarus / Free Pascal, `{$mode objfpc}{$H+}`.
- **Solo Windows**: l'unit usa `Windows`, `Messages`, `Registry` e chiamate GDI Win32 (`GetDIBits`, `SetDIBitsToDevice`, `BitBlt`, regioni, `MoveWindow`, `RedrawWindow`). Non compila su Linux o macOS.
- La form ospite deve avere l'handle allocato ed essere visibile prima di poter fare una cattura.

### Utilizzo

Crea il motore alla creazione della form e liberane alla distruzione. Il costruttore prende come unico argomento la form di destinazione.

```pascal
uses uGlassWindowEngine;

type
  TfrmMain = class(TForm)
  private
    FGlass: TGlassWindowEngine;
  end;

procedure TfrmMain.FormCreate(Sender: TObject);
begin
  BorderStyle := bsNone;  // senza bordo l'effetto vetro rende meglio
  FGlass := TGlassWindowEngine.Create(Self);
  FGlass.Filter      := gfNormal;
  FGlass.Tint        := True;
  FGlass.TintColor   := $00202020;   // fumo scuro
  FGlass.Border3D    := True;
  FGlass.Draggable   := True;
  FGlass.ShowHintText := True;
  FGlass.HintText    := 'Right-Click for the menu';
end;

procedure TfrmMain.FormDestroy(Sender: TObject);
begin
  FreeAndNil(FGlass);
end;
```

Cambio filtro a runtime:

```pascal
FGlass.Filter := gfBlur;
```

Ridimensionamento da codice (il motore sospende la cattura durante il cambio e la aggiorna dopo):

```pascal
FGlass.ResizeBy(32, 0);   // delta larghezza, delta altezza
```

Loop di animazione esterno:

```pascal
FGlass.BeginMoveOrResize;
try
  // ... sposta / ridimensiona / anima la form qui ...
finally
  FGlass.EndMoveOrResize;
end;
```

Cattura manuale, se vuoi forzare un aggiornamento:

```pascal
FGlass.CaptureBehind;        // CaptureMode corrente = gcmScreenBehind
FGlass.CaptureFromWallpaper; // gcmWallpaper
```

Usa un pannello/immagine come "drag surface" invece dell'intera form:

```pascal
FGlass.DragSurface := DragBackground;   // un TWinControl
FGlass.PaintOnDragSurface := True;      // disegna il vetro anche su di esso
```

### Proprietà e metodi

| Nome | Tipo | Default | Significato |
|---|---|---|---|
| `Filter` | `TGlassFilter` | `gfNormal` | Filtro pixel attivo. |
| `Tint` | `Boolean` | `False` | Mescola `TintColor` con i pixel filtrati. |
| `TintColor` | `TColor` | `clSkyBlue` | Colore usato per la tinta e, di default, per il colore pieno durante il trascinamento. |
| `DragSolidColor` | `TColor` | `clNone` | Colore pieno mostrato durante spostamento/ridimensionamento; `clNone` usa `TintColor`. |
| `Border3D` | `Boolean` | `False` | Aggiunge un bisello chiaro/scuro sui bordi interni. |
| `DrawBlackFrame` | `Boolean` | `True` | Contorno nero di 1 pixel. |
| `Draggable` | `Boolean` | `True` | Consente di trascinare la form. |
| `DragSurface` | `TWinControl` | `nil` | Controllo di trascinamento dedicato; se impostato, disattiva il trascinamento sulla form. |
| `PaintOnDragSurface` | `Boolean` | `False` | Disegna il vetro anche sulla drag surface (deve essere un `TCustomControl`). |
| `ShowHintText` | `Boolean` | `False` | Disegna `HintText` una volta a (8,8) in grassetto verde lime; si azzera dopo il disegno. |
| `HintText` | `string` | `'Right-Click for the menu'` | Testo usato da `ShowHintText`. |
| `AutoRefreshOnActivate` | `Boolean` | `True` | Riesegue la cattura poco dopo l'attivazione della form. |
| `CaptureMode` | `TGlassCaptureMode` | `gcmScreenBehind` | `gcmScreenBehind` oppure `gcmWallpaper`. |
| `BackgroundBitmap` | `TBitmap` (solo lettura) | — | Bitmap a 24 bit con lo sfondo filtrato corrente. |

Metodi: `BeginMoveOrResize`, `EndMoveOrResize`, `CaptureBehind`, `CaptureFromWallpaper`, `ResizeBy(ADeltaW, ADeltaH)`.

### Modalità di cattura

- **`gcmScreenBehind` (default)** — sposta temporaneamente la form 10.000 pixel fuori schermo, forza le finestre sottostanti a ridisegnarsi nella regione esposta, copia quella regione dal DC dello schermo con `BitBlt`, la filtra e riporta la form alla posizione originale. È questo a dare l'effetto "vedo attraverso".
- **`gcmWallpaper`** — legge `Wallpaper`, `WallpaperStyle` e `TileWallpaper` da `HKCU\Control Panel\Desktop` e usa la bitmap dello sfondo. Sono supportati solo gli stili legacy centrato/affiancato: la cattura viene annullata se `WallpaperStyle <> 0`.

### Come funziona (in breve)

Il motore aggancia la `WindowProc` della form per intercettare `WM_ERASEBKGND`, `WM_ENTERSIZEMOVE`, `WM_SIZING`, `WM_MOVING`, `WM_CAPTURECHANGED` e `WM_EXITSIZEMOVE`, e aggancia gli eventi paint/show/activate/resize/mouse per poter disegnare il vetro e poi passare l'evento ai tuoi handler. Un `TTimer` da 30 ms pianifica la cattura quando il movimento è terminato. I filtri pixel lavorano su un DIB grezzo a 24 bit letto con `GetDIBits` e riscritto con `SetDIBitsToDevice`.

### Note e limitazioni

- La pipeline dei filtri si ferma se la bitmap non è a 24 bit.
- `gfDisplace` usa `Random()`; chiama `Randomize` all'avvio se vuoi un pattern di spostamento diverso a ogni esecuzione.
- Il trucco dello schermo dietro assume che la form possa essere spostata a coordinate positive fuori schermo; configurazioni multi-monitor con coordinate negative possono comportarsi in modo strano.
- Il progetto demo (`GlassForm.lpr` / `mainform.pas`) mostra il motore in azione: clic destro sulla finestra per cambiare filtro, scegliere il colore della tinta, attivare il bordo 3D e ridimensionare.
- L'header dell'unit accredita CyLog Software (2000). Nel sorgente non c'è un testo di licenza esplicito — aggiungine uno prima di redistribuire.
