# LumaGrain

An offline film darkroom for macOS. Drop in a roll of DNGs from an external drive, adjust the first frame, then export a set of full-resolution scans. No subscription, account, telemetry or network dependency.

| Ember 640 | Cobalt 400 | Silver 100 |
| --- | --- | --- |
| Warm red scatter | Blue scatter and cool shadows | Monochrome with finer grain |

The build generates a calibration chart with coloured patches, bright points and a greyscale ramp. No photos are bundled in this repository. The stock names are creative presets. Their numbers do not imply a calibrated ISO sensitivity.

## Build and open

Use macOS 14 or later with Apple Command Line Tools and the Swift 5.9 compiler or newer. The build uses the current Mac's architecture and local ad-hoc signing. No Apple developer account or third-party packages are required.

```sh
bash Scripts/build.sh
open .build/LumaGrain.app
```

Run these commands from the project directory. If the compiler is missing, install Apple's command-line tools with `xcode-select --install`. Copy the resulting app to your Applications folder if you want to keep it there. Public downloads of ad-hoc builds can trigger macOS security checks. Building locally is the recommended installation method.

## Develop a roll

1. Start on the calibration chart or open an image with **⌘O**. Choose a stock and set the controls. Your current settings become the starting point for the next import.
2. Drop one or more image files onto the window. Leave the source drive attached until the whole batch has finished exporting. The first frame develops automatically. Press **←** and **→** to switch frames. Only the current frame is decoded for editing.
3. Tweak individual frames or choose **Apply settings to entire roll** to replace all frame settings. Double-click a slider label to reset that control. Use **⌘Z** or **⇧⌘Z** to undo or redo edits on the current frame. Edits live in memory until you open another roll or close the app.
4. Press **B** for a draggable comparison, **N** for the dye negative or **M** for the grain microscope. Click in the image to inspect a cell. Pinch or use the zoom buttons to see detail. Switch **Preview** to **Full res** to judge fine grain before exporting.
5. Choose **JPEG**, **16-bit PNG** or **16-bit TIFF**. **⌘E** exports the current positive scan. **⇧⌘E** processes the entire roll, one photo at a time, into a new subfolder. Cancelling keeps completed scans. Files that could not be decoded are reported at the end.

The app uses Apple Image I/O for standard photographs and Core Image's RAW decoder for supported camera files, including iPhone ProRAW DNG. RAW support varies by macOS version and camera. Decoding respects the source orientation. Scans use sRGB, and source EXIF or GPS metadata is not copied. The application does not upload photos. As with any local app, choosing a cloud-synced folder may invoke a separate sync service.

## How the emulsion works

- Camera RAW is demosaiced by macOS. The renderer receives linear RGB, with the RAW decoder's boost and local tone mapping set to zero.
- Bright regions feed a two-scale diffusion model. Three separable box passes per scale approximate Gaussian spread. Each stock returns a different mixture of light to the emulsion.
- Each colour layer has a saturating response. The renderer evaluates 32 seeded Bernoulli development trials per grid cell and layer using bit-parallel comparisons. Neighbouring residuals are interpolated, with part of the fluctuation shared across layers. The microscope displays the underlying trial mask for the selected cell. Its diagram is schematic.
- The scan converts simulated density to a positive, then applies the print controls. The negative view is a diagnostic and excludes print adjustments. The reduced preview approximates fine grain. Export always renders from the full source.
- Metal and the multicore CPU fallback share the implementation in [Emulsion.h](Resources/Emulsion.h). Processing runs in strips to keep temporary memory usage down. The source and final frame still occupy memory. The decoder limits inputs to 180 megapixels.

LumaGrain is an independent, statistical film simulation inspired by the idea demonstrated in AaronFilm. It does not model individual silver-halide crystals throughout a physical film volume or reproduce a proprietary stock. No source code, artwork, video frames or camera files from the reference app are included.

## Check the renderer

```sh
bash Scripts/test.sh
```

The checks exercise stock rendering, repeatability, exposure-dependent grain, halation, negative mode, bad inputs, full output dimensions and file bit depths. Local build and test results are written under `.build/`. The application never needs those files once its bundle has been copied.

## Licence

[MIT](LICENSE)
