<p align="center">
  <img src="Resources/AppIcon-preview.png" width="128" alt="AudioSlicer icon">
</p>

<h1 align="center">AudioSlicer</h1>

<p align="center">
  A simple macOS app for marking sections of an audio file and exporting them as numbered clips.
</p>

<p align="center">
  <a href="https://github.com/ChrisParish/audiosclicer/actions/workflows/ci.yml"><img src="https://github.com/ChrisParish/audiosclicer/actions/workflows/ci.yml/badge.svg?branch=main" alt="CI"></a>
  <a href="https://github.com/ChrisParish/audiosclicer/actions/workflows/release.yml"><img src="https://github.com/ChrisParish/audiosclicer/actions/workflows/release.yml/badge.svg" alt="Release build"></a>
  <a href="https://github.com/ChrisParish/audiosclicer/releases/latest"><img src="https://img.shields.io/github/v/release/ChrisParish/audiosclicer?sort=semver" alt="Latest release"></a>
  <a href="https://github.com/ChrisParish/audiosclicer/releases"><img src="https://img.shields.io/github/downloads/ChrisParish/audiosclicer/total" alt="Downloads"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-blue?logo=apple" alt="macOS 14+">
  <img src="https://img.shields.io/badge/Apple%20silicon%20%2B%20Intel-universal-lightgrey" alt="Universal binary">
  <img src="https://img.shields.io/badge/Swift-5.9%2B-F05138?logo=swift&logoColor=white" alt="Swift 5.9+">
</p>

---

## Features

- **Waveform display** with a time ruler, smooth zooming and an overview strip of the whole file.
- **Scrubbing**: click or drag anywhere on the waveform to move the playhead, with optional audible scrubbing.
- **In and out markers** that can be set, moved and removed with single keystrokes or the mouse.
- **Highlighted clips**: the region between each in and out point is shaded and numbered.
- **Clip list** showing each clip's start, end and length. You can name, play, select or delete clips from it.
- **Clip-bounded playback**: while a clip is selected, playback stops at its end. Hold Space to preview, and release to jump back to where playback started.
- **Batch export** of every clip as a numbered file, using the clip names if set.
- **Volume adjustment** (−24 to +24 dB) that you hear during playback, see on the waveform (clipped peaks turn red) and that is applied on export.
- **Normalization**: optionally set each exported clip's loudest peak to a chosen level.
- **Projects**: save your markers and clip names, then pick up where you left off.
- **Most major audio formats** in and out (see [Supported formats](#supported-formats)).
- Undo/redo for marker changes.
- Native, lightweight and universal (Apple silicon and Intel).

## Installation

1. Download the latest `AudioSlicer-x.y.z.dmg` from the [Releases page](https://github.com/ChrisParish/audiosclicer/releases/latest).
2. Open the DMG and drag **AudioSlicer** onto **Applications**.
3. The first time you open it, macOS will block it because the app isn't notarized by Apple.
   Open **System Settings → Privacy & Security**, scroll down and click **Open Anyway**.
   You only need to do this once.

### Optional: ffmpeg

AudioSlicer uses macOS's built-in audio support for most formats. If [ffmpeg](https://ffmpeg.org) is installed, it also handles extra formats (Ogg Vorbis, WMA, APE, video files and more) and exports MP3, Ogg Vorbis and Opus.

```sh
brew install ffmpeg
```

AudioSlicer finds ffmpeg automatically in `/opt/homebrew/bin`, `/usr/local/bin`, `/opt/local/bin` or `/usr/bin`.

## Usage

1. **Open a file** with ⌘O, by dropping it onto the window, or with Finder's *Open With → AudioSlicer*.
2. **Move the playhead** by clicking or dragging on the waveform, or with the arrow keys.
3. Press **I** to set an **in point** and **O** to set an **out point**. The section between them is shaded green and numbered.
4. Repeat for as many clips as you need. Drag markers to fine-tune them.
5. Optionally **name the clips** in the list below the waveform.
6. Press **⌘E** to **export** all clips.
7. Press **⌘S** to **save a project** if you want to come back to it later.

### How markers pair up

Each in point (green, **I** flag) is paired with the next out point (red, **O** flag) to form a clip. Markers without a partner are shown dashed and faded, and are ignored on export. If two in points occur in a row, the later one is used. An out point and an in point can share the same position, so clips can run back to back.

### Keyboard shortcuts

| Key | Action |
| --- | --- |
| <kbd>Space</kbd> (tap) | Play / pause |
| <kbd>Space</kbd> (hold) | Play while held; on release, stop and return the playhead to where playback started |
| <kbd>I</kbd> | Set an in point at the playhead |
| <kbd>O</kbd> | Set an out point at the playhead |
| <kbd>X</kbd> / <kbd>⌫</kbd> / <kbd>⌦</kbd> | Remove the selected marker, or the marker at the playhead |
| <kbd>[</kbd> / <kbd>]</kbd> | Jump to the previous / next marker (and select it) |
| <kbd>←</kbd> / <kbd>→</kbd> | Seek 1 second back / forward |
| <kbd>⇧</kbd> <kbd>←</kbd> / <kbd>⇧</kbd> <kbd>→</kbd> | Seek 10 seconds back / forward |
| <kbd>Home</kbd> / <kbd>End</kbd> | Go to the start / end of the file |
| <kbd>=</kbd> / <kbd>-</kbd> (or <kbd>⌘</kbd> <kbd>=</kbd> / <kbd>⌘</kbd> <kbd>-</kbd>) | Zoom in / out |
| <kbd>⌘</kbd> <kbd>0</kbd> | Zoom to fit the whole file |
| <kbd>Esc</kbd> | Deselect the marker and clip |
| <kbd>⌘</kbd> <kbd>O</kbd> | Open an audio file or project |
| <kbd>⌘</kbd> <kbd>S</kbd> | Save the project |
| <kbd>⇧</kbd> <kbd>⌘</kbd> <kbd>S</kbd> | Save the project as a new file |
| <kbd>⌘</kbd> <kbd>E</kbd> | Export clips |
| <kbd>⌘</kbd> <kbd>Z</kbd> / <kbd>⇧</kbd> <kbd>⌘</kbd> <kbd>Z</kbd> | Undo / redo marker changes |

Single-key shortcuts are disabled while you're typing in a text field. Press <kbd>Return</kbd> or click the waveform to leave a clip-name field.

### Mouse and trackpad

| Gesture | Action |
| --- | --- |
| Click / drag on the waveform | Move the playhead (scrub) |
| Drag a marker line or flag | Move the marker |
| <kbd>⌥</kbd>-click a marker | Remove it |
| Right-click on the waveform | Set an in/out point there, remove a marker, or play/remove the clip under the pointer |
| Scroll up/down or pinch | Zoom around the pointer |
| Scroll left/right (or <kbd>⇧</kbd> + mouse wheel) | Pan |
| Click / drag the overview strip | Move the zoomed view |

The speaker button in the toolbar at the bottom of the window turns audible scrubbing on or off. The zoom slider next to it sets the zoom level.

### Volume

The volume slider at the bottom of the window adjusts the overall level from −24 dB to +24 dB in 0.5 dB steps. Double-click the dB value to reset it to 0.

- Playback and the waveform both reflect the setting.
- If the setting pushes the loudest peaks past full scale, the dB value turns red and the clipped parts of the waveform are drawn in red.
- The setting is applied to exported clips (unless you normalize them) and saved with the project.

### The clip list

- **Click a clip** to select it. The playhead jumps to its start, and playback stops at its end. Click the waveform outside the clip or press <kbd>Esc</kbd> to deselect it.
- **Type a name** in the name field to label the clip. Names appear on the waveform and in the exported file names.
- **▶︎** plays the clip and **🗑** removes its markers.
- The clip under the playhead is tinted green.

## Projects

A project saves your work on an audio file so you can come back to it later. Save with **File → Save Project** (<kbd>⌘</kbd> <kbd>S</kbd>) or **Save Project As…** (<kbd>⇧</kbd> <kbd>⌘</kbd> <kbd>S</kbd>). Open a project with <kbd>⌘</kbd> <kbd>O</kbd>, by dropping it onto the window, or by double-clicking it in Finder.

A project saves:

- the location of the audio file
- all in and out markers
- clip names
- the playhead position and zoom
- the volume setting

The audio itself isn't copied into the project. Projects remember both the full path to the audio and its path relative to the project, so a project still opens if you move it together with its audio. If the audio can't be found, AudioSlicer asks you to locate it.

When there are unsaved changes, a dot appears in the window's close button. AudioSlicer asks whether to save before you close the window, quit, or open another file.

Project files (`.audioslicer`) are plain, human-readable JSON:

```json
{
  "audioPath" : "/Users/me/Recordings/interview.wav",
  "audioRelativePath" : "interview.wav",
  "gainDB" : -3,
  "markers" : [
    { "kind" : "in", "name" : "Intro", "time" : 1.5 },
    { "kind" : "out", "time" : 42.25 }
  ],
  "playhead" : 0,
  "version" : 1,
  "visibleDuration" : 120,
  "visibleStart" : 0
}
```

## Exporting

Press **⌘E** (or click **Export**) and choose:

- **Format**, plus **bit depth** or **bitrate** where relevant.
- **File name prefix**, which defaults to the source file's name. Clear it to use numbers only.
- **Normalize each clip** (optional), plus the **peak level** to normalize to (0 to −6 dBFS, default −1 dBFS).
- **Folder**, which defaults to the source file's folder.

### Volume and normalization on export

- **Without normalization**, the volume setting is applied to every clip.
- **With normalization**, each clip is scaled on its own so that its loudest peak reaches the chosen level. The volume setting is ignored. Quiet and loud clips end up with the same peak level.
- **Overloads**: samples pushed past full scale are clipped to full scale, except in 32-bit float WAV and CAF, which can store them. The export dialog warns when the current volume will clip.
- **Lossy formats** (AAC, MP3, Ogg, Opus) can overshoot the target peak slightly after encoding, so −1 dBFS is a safe choice for those.
- Normalization works on peak level, not perceived loudness (LUFS).

Files are named `prefix_NN_clip name.ext`. Parts that are empty are left out:

| Prefix | Clip name | File name |
| --- | --- | --- |
| `interview` | `Intro` | `interview_01_Intro.wav` |
| `interview` | *(none)* | `interview_02.wav` |
| *(none)* | `Outro` | `03_Outro.wav` |

Numbers are zero-padded to at least two digits. AudioSlicer asks before overwriting existing files. Cuts are sample-accurate and keep the source's sample rate and channel count, except where a format requires otherwise (see below).

## Supported formats

### Input

| Format | Native | Via ffmpeg |
| --- | :---: | :---: |
| WAV, AIFF, CAF | ✅ | |
| MP3 | ✅ | |
| AAC / M4A, Apple Lossless (ALAC) | ✅ | |
| FLAC | ✅ | |
| Opus | ✅ | |
| Ogg Vorbis | | ✅ |
| WMA, APE, WavPack, AC3 and others | | ✅ |
| Audio from video files (MP4, MOV, MKV, WebM…) | | ✅ |

Files that macOS can open but can't jump around in accurately are converted with ffmpeg first, so cuts stay exact. Ogg Vorbis is one of these.

### Output

| Format | Extension | Options | Needs ffmpeg |
| --- | --- | --- | :---: |
| WAV | `.wav` | 16-bit, 24-bit, 32-bit float | |
| AIFF | `.aiff` | 16-bit, 24-bit | |
| CAF | `.caf` | 16-bit, 24-bit, 32-bit float | |
| FLAC | `.flac` | 16-bit, 24-bit | |
| Apple Lossless | `.m4a` | 16-bit, 24-bit | |
| AAC | `.m4a` | 128–320 kbps (max 48 kHz) | |
| MP3 | `.mp3` | 128–320 kbps | ✅ |
| Ogg Vorbis | `.ogg` | ~128–320 kbps (VBR) | ✅ |
| Opus | `.opus` | 64–256 kbps (always 48 kHz) | ✅ |

## Building from source

### Requirements

- macOS 14 Sonoma or later
- Swift 5.9 or later. The Xcode Command Line Tools are enough (`xcode-select --install`); full Xcode isn't required.

### Build

```sh
git clone https://github.com/ChrisParish/audiosclicer.git
cd audiosclicer
./build.sh
open build/AudioSlicer.app
```

`build.sh` compiles a universal (arm64 + x86_64) release build and creates:

- `build/AudioSlicer.app`
- `build/AudioSlicer-<version>.dmg`

Set the version with `VERSION=1.2.0 ./build.sh` (default `1.0.0`).

For quick development runs without building an app bundle:

```sh
swift run
```

### Tests

The tests use [Swift Testing](https://developer.apple.com/xcode/swift-testing/), which is included with the Command Line Tools, and generate all their audio on the fly:

```sh
swift test
```

They cover:

| Area | What's checked |
| --- | --- |
| Audio loading | Native decoding, the ffmpeg fallback, and rejection of non-audio files |
| Waveform | Durations, peak values, multi-channel peaks, zoom levels |
| Export | Exact clip lengths for every built-in format and bit depth, sample-accurate cut points, AAC resampling, end-of-file handling, overwriting, MP3/Ogg/Opus via ffmpeg |
| Volume and normalization | Gain applied on export, clipping in fixed-point formats, overloads kept in 32-bit float, per-clip peak normalization (including silence, lossy formats and ffmpeg formats) |
| Playback | Position tracking, seeking and clamping |
| File naming | Prefix, number padding, clip names, removal of unsafe characters |
| Projects | JSON round-trip, version checks, relative and absolute audio paths, opening and saving through the app |
| App model | Marker pairing and sorting, removal, dragging, undo/redo, clip names, clip selection, zoom and panning, volume and clipping detection, unsaved-change tracking |

Tests that need ffmpeg are skipped automatically if it isn't installed.

### Continuous integration

The [CI workflow](.github/workflows/ci.yml) runs on every push to `main` and on every pull request. It installs ffmpeg so that every test runs, runs the tests, then builds the universal app and DMG. The DMG is attached to the run as a downloadable artifact for 7 days. The [Release workflow](.github/workflows/release.yml) also runs the tests before publishing.

### Signing and notarization (optional)

Without credentials, the app is ad-hoc signed, and users see the Gatekeeper prompt described in [Installation](#installation). With an [Apple Developer Program](https://developer.apple.com/programs/) membership you can produce a signed, notarized DMG that opens without warnings:

```sh
# One-time: store notarization credentials in the keychain
xcrun notarytool store-credentials AudioSlicerNotary \
  --apple-id you@example.com --team-id TEAMID

SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
NOTARY_PROFILE=AudioSlicerNotary \
VERSION=1.2.0 ./build.sh
```

### Regenerating the icon

The icon is drawn in code. Edit [Scripts/make-icon.swift](Scripts/make-icon.swift) and run:

```sh
swift Scripts/make-icon.swift
```

This writes `Resources/AppIcon.icns` and `Resources/AppIcon-preview.png`.

## Releasing

Releases are built and published by the [Release workflow](.github/workflows/release.yml) on GitHub Actions, which is free for public repositories. Push a version tag:

```sh
git tag v1.2.0
git push origin v1.2.0
```

The workflow builds the universal app on a macOS runner, creates the DMG and publishes a GitHub Release with the DMG attached and auto-generated release notes. Progress is shown on the [Actions tab](https://github.com/ChrisParish/audiosclicer/actions).

To write your own release notes, add `release-notes/<tag>.md` (for example [`release-notes/v1.2.0.md`](release-notes/v1.2.0.md)) before pushing the tag. It's used as the release description, followed by GitHub's list of changes. Without it, generic installation instructions are used.

To release manually instead, run `VERSION=1.2.0 ./build.sh`. Then go to **Releases → Draft a new release**, create the tag and upload the DMG from `build/`.

## Project structure

```
Package.swift                    Swift package definition (macOS 14+)
build.sh                         Builds the universal .app and .dmg
Resources/
  Info.plist                     App bundle metadata, document and project file types
  AppIcon.icns                   App icon
Scripts/
  make-icon.swift                Icon generator
Sources/AudioSlicer/
  AudioSlicerApp.swift           App entry point, menus, app delegate, window close guard
  SlicerModel.swift              State: playback, markers, clips, zoom, undo, projects, shortcuts
  Project.swift                  Project file format (.audioslicer)
  Audio/
    AudioSupport.swift           File loading, ffmpeg integration, helpers
    Waveform.swift               Peak (min/max) extraction for drawing
    Exporter.swift               Export formats, clip writing, volume and normalization
    PlaybackEngine.swift         Playback with seeking and a gain stage
  Views/
    ContentView.swift            Main window, transport bar, clip list
    WaveformView.swift           Waveform drawing, scrubbing, marker editing, zoom
    OverviewView.swift           Whole-file overview strip
    ExportSheet.swift            Export options dialog
Tests/AudioSlicerTests/          Swift Testing suites and audio fixtures
.github/workflows/ci.yml         Tests and build on every push / pull request
.github/workflows/release.yml    Tag-triggered release pipeline
```

## Troubleshooting

- **"AudioSlicer can't be opened because Apple cannot check it for malicious software."**
  Use **System Settings → Privacy & Security → Open Anyway** (see [Installation](#installation)). As an alternative, run `xattr -dr com.apple.quarantine /Applications/AudioSlicer.app`.
- **A file won't open / "This format isn't supported natively."**
  Install ffmpeg (`brew install ffmpeg`) and try again.
- **MP3, Ogg Vorbis or Opus are missing from the export formats.**
  These need ffmpeg. Install it and reopen the export dialog.
- **Keyboard shortcuts stopped working.**
  You're probably still in a clip-name field. Press <kbd>Return</kbd> or click the waveform.
