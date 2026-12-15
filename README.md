# LumaGrain 2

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
4. Press **B** for a draggable comparison, **N** for the dye negative or **M** for the grain microscope. Click in the image to inspect a cell. Pinch or use the zoom buttons to see detail. Switch **Preview** to **Full res** to judge fine grain before exporting. The microscope projects the same sites used by the renderer. Drag to change the viewing angle, or click **Dye clouds** to see latent sites.
5. **Original frame** retains the input dimensions. **35 mm · 3:2** centre-crops to a 3:2 gate and limits the long edge to 4032 pixels, before emulsion exposure. Portrait files stay vertical.
6. Choose **JPEG**, **16-bit PNG** or **16-bit TIFF**. **⌘E** exports the current positive scan. **⇧⌘E** processes the entire roll, one photo at a time, into a new subfolder. Cancelling keeps completed scans. Files that could not be decoded are reported at the end.

The app uses Apple Image I/O for standard photographs and Core Image's RAW decoder for supported camera files, including iPhone ProRAW DNG. RAW support varies by macOS version and camera. Decoding respects the source orientation. Scans use sRGB, and source EXIF or GPS metadata is not copied. The application does not upload photos. As with any local app, choosing a cloud-synced folder may invoke a separate sync service.

## How the emulsion works

1. **Exposure.** Core Image decodes the RAW file with tone boost and local tone mapping disabled. For iPhone DNGs the app applies a baseline of +0.89 EV. Linear, extended-range previews preserve highlights. Two diffusion scales approximate the return of transmitted light through the film base.
2. **Latent image.** A pixel subtends a patch of the film gate. The model samples three layers at 0–3, 4–7 and 8–11 µm. Each site has a random location, depth, speed class and optical weight. Its probability of activation comes from a two-hit Poisson model. A seeded hash makes renders repeatable.
3. **Development.** The Develop control adjusts the time-dependent response. Active sites contribute to cyan, magenta and yellow dye density. Grain changes the gain on the fluctuation of the developed population. Size changes the number of sites per area. Diffusion controls the spatial spread of dye clouds, including across processing strips.
4. **Negative and scan.** A cross-absorption matrix and base density determine light transmission. The scanner recovers density with a small flare floor. Scan changes the positive print without re-exposing the negative.
5. **Sampling.** The default 3:2 colour scan at 2688 × 4032 uses 452 trials per pixel per layer, about 14.70 billion trials. The preview uses at most 84. Full output uses 12–4096 per layer per pixel depending on image dimensions and grain size. Silver uses a single channel. At zero grain the renderer uses an analytic mean.

Metal and the multicore CPU path share [Emulsion.h](Resources/Emulsion.h). Processing uses overlapping strips and does not retain billions of particles in memory. The microscope regenerates the selected pixel's sites. Its dots represent activation, before spatial diffusion. The decoder limits inputs to 180 megapixels.

LumaGrain is an independent model inspired by the demonstration of AaronFilm. These are statistical site samples, not a measured reproduction of a particular emulsion. It does not trace individual photon paths through the volume or simulate the entire chemical bath. ProRAW may already include camera processing. No original app assets, test photographs or reference frames are included.

## Check the renderer

```sh
bash Scripts/test.sh
```

The checks exercise stock rendering, repeatability, exposure-dependent grain, halation, negative mode, bad inputs, full output dimensions and file bit depths. Local build and test results are written under `.build/`. The application never needs those files once its bundle has been copied.

## Licence

[MIT](LICENSE)
