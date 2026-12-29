# Changelog

Changes are generated from Conventional Commit messages. AquaRecover follows
semantic versioning; the number after `+` is the platform build number.

## 1.8.0 - 2026-12-29

### Added

- Add 15 effects for the movie editor
- Manage video and audio tracks
- Track headers and track menu in the strip
- Show track names on their lanes
- Explain the movie editor and the logbook on first open
- Video tracks, inserting tracks, moving clips between tracks, magnet
- Track menus, scrolling tracks, drag between tracks, magnet button
- Teal items on full-frame video tracks
- Detect tempo and beats of a song on the device
- Build a movie cut to the beat of a song
- Decode songs to mono samples for beat detection
- Cut photos and clips to music from the movie list

### Documentation

- Describe video and audio tracks
- Video tracks and the magnet
- Describe Cut to music

### Fixed

- Remove the tagline under the app name
- Keep the header from crowding the shortcuts
- Show Back instead of a cut-off back title
- Give the title room on phones
- Keep clips moved to a track inside the movie
- Never read short clips past their end
- Ask for the song after a tap on iOS
- Treat a refused photo or song picker as cancelled
- Export settings and 9:16 intro titles
- Tidy the cut-to-music sheet and lane names
- Keep the preview placeholder clear of the photo zoom
- Open the track menu on a long press, magnet for VoiceOver
- Keep audio assets alive so exported movies have sound
## 1.7.0 - 2026-12-29

### Added

- Log tank, gas, visibility, weight, rating and sightings
- Draw the dive profile with depth, temperature and media
- Statistics page and dive search
- Read Garmin FIT, Subsurface and zipped dive logs
- Import several logs of any supported format at once
- Merge the logbooks of several devices
- Open a file in the user's cloud storage on every platform
- Sync and backup page
- Show depth and temperature in dive movies
- Share a dive as an image
- Open a dive's photos and videos in the editor
- Keep a movie's media with the movie
- Carry clip trims from the queue into a movie
- Keep the colours of torch-lit and nearby subjects
- Keep open water blue instead of purple or grey
- Match iPhone and Mac colours to the photo correction
- Render a clip's original for before/after comparisons
- Add the Before/After tool to the movie editor
- Write a damaged sync file again
- Measure the light along a clip
- Follow the depth in ffmpeg exports
- Follow the depth in Android exports
- Follow the depth in iPhone and Mac exports
- Learn how water changes colours from simulated dives
- Restore photos and baked tables with the water colour model
- Run the water colour model in the Apple pipeline
- Train on pale and dry scenes too, and keep checkpoints
- Ship the fully trained water colour model
- Calm the default contrast and saturation

### Documentation

- Describe logbook sync
- Describe the water guard and the shared reference colours
- Describe the dive log, depth display, and logbook sync
- Describe the correction that follows the depth
- Explain the water colour model

### Fixed

- Keep positions, durations and saves intact
- Read clip lengths on Windows
- Leave no partial movies and keep letters in file names
- Keep the last edit when leaving the movie editor
- Keep colours in ffmpeg exports and clean up after failures
- Trim each video on its own and make exports cancellable
- Read missing video lengths before making a movie
- Restore videos in the previewed colours and never lose a file
- Remove colour speckles where cyan water turns blue
- Stop very dark scenes from blowing out
- Write the comparison image's captions in the app's language
- Use the full width of an upright iPad
- Keep picked photos and videos of a dive
- Skip damaged files instead of stopping the import
- Keep photos, notes and site names when devices join dives
- Keep notes when joined dives have the same change time
- Recognise a dive whose start another program rounded
- Rename a reserved word so the Apple kernel compiles
- Leave scenes without colour alone

### Performance

- Merge long logbooks away from the interface
## 1.6.0 - 2026-10-31

### Added

- Keep capture date, camera and location in exported photos
- Share exported photos and movies
- Before/after comparison image
- Localize editor, logbook, library and tour (WIP)

### Other

- Localize the movie editor
- Native language lists, notices, and movie fixes
## 1.5.0 - 2026-10-21

### Added

- Local dive logbook with map, UDDF import and export
- Tooltips everywhere, landscape and wide layouts, desktop shortcuts
- Drag to resize the photo and movie preview

### Fixed

- Full-size Photos picker and always-visible extra tracks
- Audit fixes for small, large-text, landscape and desktop layouts
## 1.4.0 - 2026-10-19

### Added

- Export video natively with a shared AVFoundation pipeline
- Export video on Android and Windows with a baked 3D LUT
- Add a timeline engine that renders photos and clips into one movie
- Add a Resolve-style mobile movie editor
- Match the movie editor to the app's design
- Tap-to-set white balance with temperature and tint
- Give the white balance picker the editor's glass chrome
- Render plan v2 with effects, overlays, titles and audio tracks
- Add an MCP server so Claude can restore dive media
- Live preview of the layered movie
- Render the v2 movie plan with Media3
- Render the v2 movie plan with ffmpeg on Windows and Linux
- Suggest a preset for each photo
- CapCut-style movie editor with lanes, toolbar and inspector

### Fixed

- Follow Apple's HIG across the editor, library and movies
- Import through permission-free system pickers
- Read .cube samples red-fastest and apply LUTs on packed buffers
- Pick movie media with the file_picker 13 API
- Give the preset suggestion room and a clear applied state
- Follow Apple's HIG for the preset suggestion and glass chrome
- Enable Export from the renderer's own backend

### Performance

- Render stills on packed buffers and parallel bands
## 1.3.2 - 2026-09-16

### Documentation

- Rebuild project and development guides
- Explain regional restoration weights
- Merge pull request #26 from FinnGrndl/feat/processing-docs
## 1.3.1 - 2026-09-16

### Fixed

- Align interactive preview and exported frame
- Improve motion and selection accessibility
- Recover Photos library permission access
- Validate unchanged release versions
## 1.3.0 - 2026-09-06

### Added

- Adopt Apple-style toolbars and stabilize export (#19)
- Edit crop and export page (#21)

### Fixed

- Open photo imports in editor (#20)
## 1.2.0 - 2026-08-10

### Added

- Add freeform ratios and straightening
- Add selectable preview frames and playback
- Continue long exports on iOS 26
- Replace sliders with haptic precision wheel

### Changed

- Unify floating glass control surfaces
- Compact crop and adjustment controls

### Documentation

- Update media editing and export behavior

### Fixed

- Make iPad Photos selection resilient
- Show media-specific format controls
- Keep iOS exports active during app switches
- Honor photo orientation in crop previews
- Build Apple checks with Xcode 26

### Performance

- Resolve Photos assets concurrently
## 1.1.2 - 2026-08-07

### Documentation

- Correct release line initialization (#12)

### Fixed

- Declare export compliance exemption (#13)
## 1.1.1 - 2026-08-07

### Fixed

- Declare required privacy purposes
- Use persistent major release lines
## 1.1.0 - 2026-08-07

### Added

- Add gitignore, readme
- Add app v0.1.0
- Design changes, refactoring
- Delete cocoapods
- Auto adjustments and test images
- New colors
- Update processing
- Archtiectural overview
- Add crop browser and image transformation features
- Add export library functionality and UI components
- Enhance editor tools and preview functionality
- Code release version 1.0.0 with major updates and enhancements
- Streamline multi-platform publication

### Fixed

- Restore file picker build compatibility
- Authenticate private validation fetch
- Correct mobile signing configuration
- Let archive select signing identity
- Scope distribution settings to Runner
- Require current App Store SDK

