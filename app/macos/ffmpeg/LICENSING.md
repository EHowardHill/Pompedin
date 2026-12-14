# FFmpeg in the macOS build

MP4 export (and waveforms for non-WAV audio) runs FFmpeg as a separate
process. The macOS build copies `ffmpeg-arm64` from this folder into
`Pompedin.app/Contents/Resources/ffmpeg` (see `bundle_ffmpeg.sh`). Set
`POMPEDIN_FFMPEG=/path/to/ffmpeg` to bundle a different binary.

## The bundled binary

| | |
|---|---|
| File | `ffmpeg-arm64` — Apple Silicon, static, ~4.7 MB |
| Source | unmodified [FFmpeg 9.0.2](https://ffmpeg.org/releases/ffmpeg-9.0.2.tar.xz) (SHA-256 `8c3850283eb25fa026482078a04051e0be17347b09ef81a0849bec15a96e002e`) |
| Build | `build_ffmpeg.sh` in this folder (exact configure flags) |
| License | **LGPL 2.1 or later** — no `--enable-gpl`, no non-free parts |
| Video | `h264_videotoolbox` / `hevc_videotoolbox` (Apple hardware encoder) |
| Audio | `aac_at` (Apple AudioToolbox AAC encoder); MP3/AAC/FLAC/ALAC/Vorbis/Opus/PCM decoders |
| Links | macOS system libraries and frameworks only |

Intel Macs aren't covered by this binary; the app then uses a system FFmpeg
(`/opt/homebrew/bin`, `/usr/local/bin`, `/usr/bin`, then `PATH`).

## Encoder selection

At export time the app asks the FFmpeg it found which encoders it has
(`ffmpeg -encoders`) and uses, in order: `h264_videotoolbox`, `libx264`,
`libopenh264`. VideoToolbox encodes at ~0.25 bits/pixel/frame (2–60 Mbit/s)
with `-allow_sw 1`, so it also works where no hardware encoder is available.
Audio is resampled to 48 kHz stereo and uses `aac_at` (192 kbit/s
constrained VBR) when available, else
FFmpeg's built-in `aac`; the bundled binary contains only `aac_at`.
A system FFmpeg that happens to be a GPL build (e.g. Homebrew's) is only
*used* when present, never distributed with the app.

## Obligations when distributing

FFmpeg runs as a separate executable (no linking), and the LGPL applies to
FFmpeg itself, not to Pompedin. To comply when shipping Pompedin.app:

- include FFmpeg's license (`LICENSE-FFMPEG.txt`, copied next to the binary;
  the About window credits FFmpeg under LGPL 2.1+);
- make the corresponding source available: the unmodified tarball above plus
  `build_ffmpeg.sh` are the complete source and build instructions;
- let users replace the binary — they can, by swapping
  `Contents/Resources/ffmpeg` (or building with `POMPEDIN_FFMPEG`).

Both H.264 and AAC are encoded by Apple's system frameworks (VideoToolbox
and AudioToolbox), which are licensed through macOS; the bundled FFmpeg
contains no H.264 or AAC encoder of its own.
