# FFmpeg in the macOS build

MP4 export (and waveforms for non-WAV audio) runs FFmpeg as a separate
process. The macOS build copies `ffmpeg-arm64` from this folder into
`Pompedin.app/Contents/Resources/ffmpeg` (see `bundle_ffmpeg.sh`). Set
`POMPEDIN_FFMPEG=/path/to/ffmpeg` to bundle a different binary.

## The pinned binary

| | |
|---|---|
| File | `ffmpeg-arm64` (Apple Silicon, ~60 MB, static) |
| Version | `N-123388-g5085432f8b` from martin-riedl.de |
| Configuration | includes `--enable-gpl` (libx264 etc.) |

Intel Macs and other platforms are not bundled; the app looks for a system
FFmpeg (`/opt/homebrew/bin`, `/usr/local/bin`, `/usr/bin`, then `PATH`) and
shows an install hint if none is found.

## License

This is a **GPL** build of FFmpeg. Pompedin only runs it as a separate
executable (no linking), but distributing the binary still carries the GPL's
obligations for FFmpeg itself:

- ship FFmpeg's license text (`LICENSE-FFMPEG.txt`, mentioned in About);
- offer the corresponding FFmpeg source for the exact build, e.g. by linking
  the builder's source/config page in release notes;
- don't imply the FFmpeg binary is covered by Pompedin's BSD license.

To avoid GPL obligations entirely, bundle an LGPL build (no
`--enable-gpl`, no libx264) and switch the encoder from `libx264` to
`h264_videotoolbox` in `lib/services/export/ffmpeg.dart`.
