# Pompedin (Flutter)

Frame-by-frame vector animation, rewritten in Flutter with a native look
on each platform (macOS uses [macos_ui](https://pub.dev/packages/macos_ui)).
It replaces the Tauri/Paper.js 1.x app.

## For Moho users

Pompedin's default shortcuts follow Moho Pro 14 wherever the two apps share
a command, and strokes draw the way Moho's Freehand tool does:

- **Tools:** G Select, F Freehand, E Eraser, P Paint Bucket, W Line Width, H Hide Edge,
  M Transform Layer, L Eyedropper, 4 Track Camera, 8 Rotate Workspace.
  Shift+Z returns to the previous tool. Hold a tool key while you use the
  canvas, or for 2 s, and the previous tool comes back when you release it.
- **Timeline:** Space plays, ←/→ step frames, ⌥←/⌥→ jump between keyframes,
  ⇧←/⇧→ go to the first/last frame, F5/F6/⇧F5 add/duplicate/delete frames.
- **View:** Home resets the view, ⇧Home fits it, ⌘G grid, ⌘L onion skins
  (past red, future green), ⇧⌘V safe zones. Esc deselects.
- **Strokes:** every point carries its own line width. Pen pressure and
  Taper Start/End (Inspector › Brush) produce smooth variable-width
  outlines that stay editable vector paths. The Line Width tool (W) drags
  a point's width sideways, ⌥-click resets it; ⌘D randomizes and ⌘⌥L
  resets the widths of the selected shapes.
  Strokes render on the GPU with round caps and joins, and the brush
  preview while you draw is the final outline. Texture brushes stamp
  their texture as you draw, as in Moho.
- **Sidebar:** the Inspector sits above Layers, which fits its rows; drag
  the divider for your own height, drag it back near the fit or
  double-click it to snap.

Keys that Moho uses for tools Pompedin lacks (T, R, S, Z…) are left free.
Everything can be rebound in Help › Keyboard Shortcuts….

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
- As on the Mac, one sidebar on the right holds the Inspector and the
  Layers panel; the sidebar button hides both.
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

Projects save as `.pompedin` (JSON, format v2). A path point is `[x, y]`,
`[[x, y], [in], [out]]` with handles, plus a fourth number when its line
width differs from the shape's (a multiplier; older readers ignore it). Pompedin 1.x `.json`
projects open directly and are converted on load; saving them asks for a
new `.pompedin` file so the original is never overwritten.

Each save writes atomically and keeps three rolling backups
(`name.pompedin.bak1`–`bak3`). Unsaved work is autosaved every 60 s and
offered for recovery after a crash.
