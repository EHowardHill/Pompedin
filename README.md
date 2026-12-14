# Pompedin

Frame-by-frame vector animation. Built with Flutter, with a native look on
each platform; macOS and iPad are the supported targets today.

![Pompedin](marketing/banner.png)

Everything lives in [`app/`](app/README.md):

```bash
cd app
flutter pub get
flutter run -d macos             # run
flutter build macos --release    # build Pompedin.app
flutter run -d "iPad Pro 13-inch (M5)"   # run on an iPad simulator
flutter test                     # tests
```

Pompedin 1.x was a Tauri + Paper.js app; it was replaced by this rewrite in
2.0. Its last version is in git history (before the `flutter-rewrite`
branch), and 1.x `.json` projects open directly in 2.0.

## License

BSD 3-Clause — see [LICENSE](LICENSE). The macOS build bundles an LGPL build
of FFmpeg (VideoToolbox encoding) as a separate executable; see
[app/macos/ffmpeg/LICENSING.md](app/macos/ffmpeg/LICENSING.md). The iPad
build uses no FFmpeg: it encodes and decodes with AVFoundation.
