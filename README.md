<p align="center">
  <img src="assets/branding/aquarecover_app_icon.png" width="124" alt="AquaRecover app icon">
</p>

<h1 align="center">AquaRecover</h1>

<p align="center">
  <strong>An open-source, on-device darkroom for underwater images.</strong><br>
  Recover color, rebuild contrast, inspect every change, and keep the original untouched.
</p>

<p align="center">
  <a href="https://github.com/FinnGrndl/AquaRecover/actions/workflows/ci.yml"><img src="https://github.com/FinnGrndl/AquaRecover/actions/workflows/ci.yml/badge.svg" alt="CI status"></a>
  <a href="https://github.com/FinnGrndl/AquaRecover/releases/latest"><img src="https://img.shields.io/github/v/release/FinnGrndl/AquaRecover?display_name=tag&sort=semver&label=release" alt="Latest AquaRecover release"></a>
  <a href="LICENSE"><img src="https://img.shields.io/github/license/FinnGrndl/AquaRecover" alt="MIT License"></a>
  <a href="https://github.com/FinnGrndl/AquaRecover/releases/latest"><img src="https://img.shields.io/github/downloads/FinnGrndl/AquaRecover/total?label=downloads" alt="Release downloads"></a>
</p>

## Underwater light is the problem

A camera does not see the same scene below the surface that it would see in
air. Water absorbs warm wavelengths first. Reds and oranges disappear with
distance, blue or green begins to dominate, haze lowers local contrast, and
artificial light can produce a completely different color balance a few
centimeters away.

A global white-balance correction can move the whole image toward neutral, but
it cannot describe all of that. Push it too far and open water turns magenta;
hold it back and the diver, reef, or wreck never regains warmth.

AquaRecover treats the photo as an underwater scene rather than a badly chosen
color temperature. It measures channel loss and luminance, estimates how much
warm color can safely return, separates open water from textured subjects, and
rebuilds tone before applying the familiar editing controls. The automatic
result is a starting point, not a locked decision.

Everything happens locally. There is no account, upload queue, analytics SDK,
subscription, or remote processing service. The only network access is the
dive logbook's map, which loads OpenStreetMap tiles.

<p align="center">
  <img src="docs/assets/editor-split.webp" width="31%" alt="AquaRecover editor showing the original and restored underwater image side by side">
  <img src="docs/assets/editor-crop.webp" width="31%" alt="AquaRecover crop editor with draggable crop frame and rotation controls">
  <img src="docs/assets/export-review.webp" width="31%" alt="AquaRecover export review with format and destination controls">
</p>

<p align="center"><sub>Real iOS Simulator captures using the repository's synthetic demo image. No third-party dive photo is redistributed.</sub></p>

## From dive to export

```text
Photos or Files
      ↓
scene measurement → bounded color recovery → tone and local contrast
      ↓
preset baseline → manual adjustments → crop / rotate / LUT
      ↓
edited, original, or split comparison
      ↓
Photos, Files, or the local AquaRecover library
```

Select one photo and AquaRecover opens it in the editor as soon as the initial
preview is ready. Select several and the same action becomes a batch: every
item keeps its own edit state, settings can be copied from one frame to selected
or all others, and completed exports leave the queue so they cannot be exported
twice by accident.

Presets describe a complete starting profile. They have their own strength
control and remain the baseline for later edits. Tapping an adjustment value
restores only that control to the value supplied by the preset. The **None**
preset is deliberately neutral and leaves the image unchanged.

For photos the Presets panel also suggests a starting point. It reads a small
thumbnail, measures how much red is missing and whether the water leans blue
or green, and offers one preset and strength with the reason, for example
"Green water: Green water 86%". One tap applies it; nothing changes until you
do. RAW photos and videos get no suggestion, since their thumbnails do not
show the developed colours.

**White balance** trims what the water correction leaves behind. In Adjust,
tap **White balance** and then tap something in the photo that should be
white or grey, such as sand, a slate, or a tank. AquaRecover sets
**Temperature** and **Tint** so that spot comes out neutral, and you can drag
to try other spots before tapping Done. Both values are also plain sliders,
apply last (before a look LUT) on every platform, and are part of the grade
in movies.

The editor keeps comparison close to the image. Switch between edited and
split views, press and hold to reveal the original, fit the complete frame or
fill the preview, and pinch to inspect details. Cropping is nondestructive and
supports fixed or freeform ratios, draggable edges and corners, rotation,
straightening, and flips. A dedicated LUT tab accepts built-in looks and custom
`.cube` files for still images.

Nothing is written when media is imported. Output is created only after export
is confirmed, and each destination is independent:

- add the result to the system Photos library;
- save it to a folder chosen with the system file picker;
- keep it in AquaRecover's local export library;
- or combine those destinations.

Local exports receive a small `.aquarecover.json` sidecar with the edit,
transform, LUT, and export settings. It records file names, not the original
absolute path.

## Make a movie

The film button on the start screen opens **Movies**. **New movie** goes
straight to the photo picker, as in iMovie, and the editor opens with your
picks. The editor uses the same floating glass panel and tab bar as the photo
editor and fits a phone held in portrait:

- **Edit**: add photos and clips, split at the playhead, set clip start and
  end, reorder, duplicate, mute, choose cut or fade, and give photos a
  duration and a slow zoom. The playhead stays centred and the timeline scrolls
  under it; pinch to zoom the timeline.
- **Before/After**: show a clip's unedited original in the movie. It dissolves
  into the restored picture, gives way to a moving line, or stays beside it,
  with optional captions.
- **Color**: pick a preset per clip, tune one parameter at a time on a precision
  wheel (recovery, red, balance, exposure, contrast, saturation, haze, shadows,
  highlights, hue), add a look, and match every clip to the current grade.
- **Export**: choose 16:9, 9:16, or 1:1, 720p to 4K, 24 to 60 fps, and the fade
  length, then export an H.264 movie on the device and save it to Photos. The
  share button at the top right opens it from anywhere.

Tap the open tab again to fold its panel away and give the viewer more room.
Swipe left on a movie in the list to delete it.

**Cut to music** (the note button next to **New movie**) asks for photos and
clips, then a song, then pace, length, format, and an intro title. AquaRecover
finds the song's beat on the device, cuts every shot on a beat, opens with a
short title intro while the song gets going, ends on a bar, and fades picture
and music out together. The movie then opens in the editor like any other, so
every shot, the title, and the song can still be changed. Songs are decoded
with the platform's own media framework (ffmpeg on Windows); nothing is
uploaded.

**Make a movie from N items** on the start screen turns the current queue into a
movie and keeps the grade and look each item already has. Projects save
automatically, support undo and redo, and reference media in place.

Movies made from a logged dive show depth and water temperature at the bottom
left while each clip plays. The **Depth** tool hides them.

## Keep a dive log

The book button on the start screen opens the **Dive logbook**:

- **Import** dives from UDDF, Garmin FIT, and Subsurface files, or a ZIP with
  several of them, or enter them by hand. Importing the same dives again adds
  nothing twice.
- **Each dive** holds its profile, temperature, site, buddy, tank, gas, air
  consumption, visibility, weight, rating, sightings, and notes.
- **Photos and videos** taken during a dive are found by their capture time and
  shown with their depth. One tap restores them in the editor or turns them
  into a movie.
- **Statistics** count dives, time, records, sites, and sightings, and search
  finds dives by site, buddy, notes, or animal.
- **Share dive** makes an image with a photo, the key figures, and the profile.
  It leaves out the position, the buddy, and the notes.
- **Sync** keeps several devices in step through one file in a cloud storage
  you already use, such as iCloud Drive or Google Drive. AquaRecover has no
  account and no server. Backups and exports to UDDF, GPX, and GeoJSON are
  saved where you choose.

## What happens to a pixel

The processor is deterministic: the same photo and settings always give the
same result. It changes colours only, cannot invent scene content, and sends
nothing anywhere.

### 1. Build one profile for the scene

Water takes away red first, then green, and adds its own glow. How much depends
on the water, the depth, and the distance, and a photo records none of them.
What a photo does show is the result. The renderer samples it on an adaptive
grid and keeps 38 numbers: seven percentiles and the mean of each channel, how
the channels vary together, and the average colour of the pixels that lack the
most and the least red.

### 2. Ask what each colour was before the water

A very small neural network turns that profile into a colour table with 17
steps per channel. For every colour in the scene it answers one question: what
was this before the water? It has 7,667 weights and takes 16 KB, less than an
app icon.

There are no dives with known true colours to learn from, so they were made.
Air photos went under water in a simulation of light absorption, with random
water between clear ocean and green coast, depth, distance, haze, torch light,
and camera settings. Two properties matter in practice:

- Open water stays blue or teal while a red fish in front of it turns red,
  because the training goal keeps distant water as water.
- Pictures that never went under water stay nearly as they are, and a picture
  without any colour stays without colour.

[`tool/water_model`](tool/water_model/README.md) contains the training, the
simulation, and a benchmark against published methods.

Because the answer is a colour table and not a picture, the network cannot add
or remove anything, neighbouring colours change smoothly, and video gets the
same treatment on every platform.

### 3. Apply your settings

- **Water correction** blends between the original and the restored colour. At
  zero, red recovery and white balance have nothing to adjust.
- **Red recovery** warms or cools the pixels that lack red.
- **White balance** decides how much of the colour cast goes.
- **Haze reduction** removes a little of the light that haze adds to all
  channels alike.
- **Contrast stretch** uses the scene's darkest and brightest percentiles after
  the water is gone. It brightens a pixel at most twice, so a very dark scene
  does not blow out.

Contrast, gamma, saturation, vibrance, highlights, shadows, exposure, and hue
follow. Colours that get too bright are scaled back as a whole, because
clipping one channel would shift their hue.

### 4. Keep hues that water can explain

Restoring red is guesswork where almost none is left. A water guard compares
each corrected pixel with its source:

- a red-starved pixel may turn neutral, but not redder than green;
- a red-starved pixel that is also bluer than the scene is open water and keeps
  a blue or cyan hue;
- a pixel that kept more red than the scene, such as skin or coral, may turn
  warm;
- blue-leaning light does not flip to yellow.

It steps back when you rotate the hue on purpose.

### 5. Lift local contrast

Haze flattens the picture. The renderer compares each pixel's brightness with a
blurred copy and strengthens the difference, less so in open water, where there
is no detail to lift but noise. Colours keep their hue. Export adds clarity and
sharpening. Crop, orientation, LUT, and encoding come last.

Previews use bounded dimensions and omit the most expensive final detail pass,
so interaction stays responsive. The exported file is never an enlarged copy
of the preview.

The portable implementation lives in
[`underwater_processor.dart`](lib/core/processing/underwater_processor.dart) and
[`water_colour_model.dart`](lib/core/processing/water_colour_model.dart). iOS
and macOS run the same steps in Core Image. A check in CI compares both.

## Platform scope

| Capability | iOS | macOS | Android | Windows |
| --- | --- | --- | --- | --- |
| JPEG, PNG, and WebP correction | Yes | Yes | Yes | Yes |
| Photos-library import | System picker (iPhone), PhotoKit browser (iPad) | System picker on macOS 13+, PhotoKit browser before | Android Photo Picker, no media permission | — |
| File import and folder export | Yes | Yes | Yes | Yes |
| HEIC/HEIF decode | Native | Native | Platform dependent | Platform dependent |
| Supported RAW still decode | Core Image | Core Image | ImageDecoder on API 28+ | — |
| Standard video export | MP4/MOV via AVFoundation | MP4/MOV via AVFoundation | MP4 via Media3 Transformer | MP4/MOV with local `ffmpeg` |
| Custom `.cube` LUT for video | Yes | Yes | Yes | Yes |
| Custom `.cube` LUT for stills | Yes | Yes | Yes | Yes |

AquaRecover is photo-first. Video support is currently strongest on Apple
platforms, where iOS and macOS share one AVFoundation and Core Image renderer.
Android and Windows apply the same restoration as a baked 3D colour table, which
matches the still renderer on smooth areas but skips the local detail fusion and
sharpening. In clips of 40 seconds or more the correction follows the light as
you descend and ascend. RAW video on macOS still needs a locally installed `ffmpeg` outside
the App Sandbox, and proprietary formats such as Blackmagic RAW, REDCODE RAW, and ProRes RAW are not
implemented.

## Languages

The app follows the device language and ships in English and German, with
English for every other language. The strings live in `lib/l10n/app_en.arb`
(the template) and `lib/l10n/app_de.arb`; `flutter gen-l10n` regenerates the
checked-in Dart files, and a test keeps both files at the same keys and
placeholders. The iOS and macOS permission prompts are translated in
`platform_overrides/*/Runner/*.lproj/InfoPlist.strings`. Logs, the MCP tools,
file names, metadata sidecars, and the Before/After labels burned into
exported comparison images stay in English.

## Edit with Claude

AquaRecover includes an MCP server, so Claude can analyse, preview, and
restore dive photos and videos on your computer in conversation: "fix the
colours in this folder, keep it natural, and export the results". The server
uses the same restoration code as the app, compares before and after previews,
writes `.aquarecover.json` sidecars, and only touches folders you allow. See
[Using AquaRecover with Claude](docs/MCP.md) for setup in Claude Desktop and
Claude Code.

## Privacy is part of the architecture

The repository contains no login, advertising framework, telemetry client,
upload endpoint, or cloud backend. Selected media is decoded and rendered on
the device. The dive logbook map loads tiles from OpenStreetMap, which sees the
device's IP address and the map area being viewed. Logbook sync is optional and
only reads and writes a file you chose; your storage service transfers it. If an
item exists only in iCloud, the operating system may download it before
providing AquaRecover with a local file.

Exports remove metadata by default. Turning off Strip metadata keeps the
capture date, camera and location in exported photos; saving to Photos always
files an export under its original capture date.
The iOS and macOS privacy manifests declare no tracking and no collected data.
The complete data flow is documented in the [privacy policy](PRIVACY.md) and
[on-device privacy model](docs/ON_DEVICE_PRIVACY.md).

## Try AquaRecover

The [latest GitHub release](https://github.com/FinnGrndl/AquaRecover/releases/latest)
contains the Android APK, Windows installer, and signed macOS disk image. iOS
builds are distributed through TestFlight while store preparation is in
progress.

Current source version: `1.8.0+21`.

To run from source with the same Flutter toolchain used by CI:

```bash
git clone https://github.com/FinnGrndl/AquaRecover.git
cd AquaRecover
flutter pub get
flutter run -d macos
```

Use `flutter devices` to choose another connected target. The
[development guide](docs/DEVELOPMENT.md) covers the complete setup for Flutter,
Xcode, iOS Simulator test media, physical Apple devices, Android, Windows,
release builds, the simulator harness, tests, and common permission problems.

## Build, study, or improve it

This project is useful at several levels: as an underwater editor, as a readable
color-restoration pipeline, and as a Flutter application that crosses into
PhotoKit, Core Image, AVFoundation, platform file pickers, and desktop
packaging without introducing a backend.

```text
lib/core/processing/        restoration, transforms, LUTs, image/video services
lib/core/photo/             photo-library permission and asset access
lib/core/persistence/       export paths and versioned sidecars
lib/features/editor/        editor, queue, crop, compare, and export workflow
lib/l10n/                   English and German strings (ARB) and generated code
ios/ and macos/             native Apple runners and processing bridges
android/ and windows/       desktop/mobile platform runners
platform_overrides/         native files retained during project regeneration
test/                       unit, widget, metadata, and regression tests
tool/                       evaluator, benchmark, tuner, and simulator harness
```

Start with:

- [Building and running AquaRecover](docs/DEVELOPMENT.md)
- [Architecture](docs/ARCHITECTURE.md)
- [Contributing](CONTRIBUTING.md)
- [Release automation](docs/RELEASE_AUTOMATION.md)
- [Security policy](SECURITY.md)

Algorithm changes should include a focused test. Private reference images can
be placed in the ignored `test/img` directory for local evaluation, but must
never be committed unless you own the necessary redistribution rights.

## License

AquaRecover is available under the [MIT License](LICENSE). Dependency licenses
are listed in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) and inside the
app under **About > Licenses**.
