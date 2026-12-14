# Pompedin (Flutter)

Frame-by-frame vector animation, rewritten in Flutter with a native look
on each platform (macOS uses [macos_ui](https://pub.dev/packages/macos_ui)).
It replaces the Tauri/Paper.js 1.x app.

## Requirements

- Flutter **3.50.1** (stable) — `brew install --cask flutter`
- Xcode with the iOS simulator runtime (for macOS and iPad builds)
- FFmpeg for MP4 export and non-WAV audio waveforms. The macOS build
  bundles a minimal LGPL build with VideoToolbox (`macos/ffmpeg/ffmpeg-arm64`,
  rebuilt by `macos/ffmpeg/build_ffmpeg.sh`) into
  `Pompedin.app/Contents/Resources/ffmpeg` (override with `$POMPEDIN_FFMPEG`;
  see [the licensing note](macos/ffmpeg/LICENSING.md)). Without a bundled
  binary the app falls back to a system FFmpeg (`brew install ffmpeg`).

## Run and build

```bash
cd app
flutter pub get
flutter run -d macos              # debug
flutter build macos --release     # build/macos/Build/Products/Release/Pompedin.app
```

### iPad

The iOS target is iPad-only (iPadOS 16+). Run it on a simulator or a
connected iPad:

```bash
open -a Simulator                          # boot an iPad simulator
flutter run -d "iPad Pro 13-inch (M5)"     # or the device's name
flutter build ios --simulator --debug      # simulator build only
flutter build ipa                          # App Store / TestFlight (needs signing)
```

On iPad:

- The menu bar becomes the ☰ toolbar menu; hardware-keyboard shortcuts
  still work.
- Fingers pinch, pan and twist the canvas; two-finger tap undoes,
  three-finger tap redoes. Once an Apple Pencil is used, fingers only
  navigate.
- Projects live in Files › On My iPad › Pompedin and save in place when
  the app goes to the background. Exports open the share sheet.
- MP4 export (H.264 + AAC) and audio decoding go through AVFoundation
  (`ios/Runner/MediaChannel.swift`, channel `pompedin/media`) instead of
  FFmpeg.
- `dart run tool/make_ios_icons.dart` regenerates the app icons from
  `assets/icon/app-icon.png`.

## Tests

```bash
flutter analyze --fatal-infos
flutter test                       # unit + widget tests
flutter test integration_test -d macos   # drives the real app
```

CI (`.github/workflows/flutter.yml`) runs formatting, analysis and tests on
Linux, then the integration tests and a release build on macOS, and uploads
the zipped app as an artifact. A third job builds the iPad app for the
simulator.

## Layout

| Path | What |
|---|---|
| `lib/core/` | Pure model: geometry, immutable project/layers, keyframe resolution (holds, tweens, loops, camera), file format v2 + v1 importer, document/undo, edit ops |
| `lib/render/` | Scene renderer (layers, blend modes, wobble, onion skins, grain, texture brushes) |
| `lib/editor/` | Editor state, view transform, tool interface |
| `lib/tools/` | Canvas tools (brush, eraser, fill, select, lasso, transforms, camera, view) |
| `lib/ui/` | Canvas, timeline, layers panel, inspector, dialogs |
| `lib/services/` | Preferences, project store (atomic saves, backups, autosave), export (PNG/GIF/spritesheet/MP4), audio |
| `lib/app/` | App shell, native menus (touch menu on iPad), keyboard commands |
| `lib/services/platform/` | File hosts (save panels vs. iPad Documents + share sheet), iOS media channel |

## Files

Projects save as `.pompedin` (JSON, format v2). Pompedin 1.x `.json`
projects open directly and are converted on load; saving them asks for a
new `.pompedin` file so the original is never overwritten.

Each save writes atomically and keeps three rolling backups
(`name.pompedin.bak1`–`bak3`). Unsaved work is autosaved every 60 s and
offered for recovery after a crash.
