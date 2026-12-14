# Pompedin (Flutter)

Frame-by-frame vector animation, rewritten in Flutter with a native look
on each platform (macOS uses [macos_ui](https://pub.dev/packages/macos_ui)).
It replaces the Tauri/Paper.js 1.x app.

## Requirements

- Flutter **3.50.1** (stable) — `brew install --cask flutter`
- Xcode (for macOS builds)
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

## Tests

```bash
flutter analyze --fatal-infos
flutter test                       # unit + widget tests
flutter test integration_test -d macos   # drives the real app
```

CI (`.github/workflows/flutter.yml`) runs formatting, analysis and tests on
Linux, then the integration tests and a release build on macOS, and uploads
the zipped app as an artifact.

## Layout

| Path | What |
|---|---|
| `lib/core/` | Pure model: geometry, immutable project/layers, keyframe resolution (holds, tweens, loops, camera), file format v2 + v1 importer, document/undo, edit ops |
| `lib/render/` | Scene renderer (layers, blend modes, wobble, onion skins, grain, texture brushes) |
| `lib/editor/` | Editor state, view transform, tool interface |
| `lib/tools/` | Canvas tools (brush, eraser, fill, select, lasso, transforms, camera, view) |
| `lib/ui/` | Canvas, timeline, layers panel, inspector, dialogs |
| `lib/services/` | Preferences, project store (atomic saves, backups, autosave), export (PNG/GIF/spritesheet/MP4), audio |
| `lib/app/` | App shell, native menus, keyboard commands |

## Files

Projects save as `.pompedin` (JSON, format v2). Pompedin 1.x `.json`
projects open directly and are converted on load; saving them asks for a
new `.pompedin` file so the original is never overwritten.

Each save writes atomically and keeps three rolling backups
(`name.pompedin.bak1`–`bak3`). Unsaved work is autosaved every 60 s and
offered for recovery after a crash.
