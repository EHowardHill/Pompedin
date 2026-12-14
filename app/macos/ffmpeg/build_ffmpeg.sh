#!/bin/sh
# Rebuilds macos/ffmpeg/ffmpeg-arm64: a minimal, static, LGPL-2.1+ FFmpeg
# that uses Apple's VideoToolbox (H.264/HEVC) and AudioToolbox, links only
# system libraries, and contains no GPL or non-free components.
#
#   ./build_ffmpeg.sh            # needs Xcode command line tools
#
set -eu
VERSION=9.0.2
SHA256=8c3850283eb25fa026482078a04051e0be17347b09ef81a0849bec15a96e002e
HERE=$(cd "$(dirname "$0")" && pwd)
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
cd "$WORK"

curl -sSfLO "https://ffmpeg.org/releases/ffmpeg-$VERSION.tar.xz"
echo "$SHA256  ffmpeg-$VERSION.tar.xz" | shasum -a 256 -c -
tar xf "ffmpeg-$VERSION.tar.xz"
cd "ffmpeg-$VERSION"

./configure \
  --prefix="$WORK/out" --arch=arm64 --target-os=darwin --cc=clang \
  --extra-cflags="-mmacosx-version-min=11.0" --extra-ldflags="-mmacosx-version-min=11.0" \
  --enable-static --disable-shared --disable-doc --disable-ffplay --disable-ffprobe \
  --disable-network --disable-autodetect --disable-debug \
  --enable-videotoolbox --enable-audiotoolbox --enable-zlib \
  --disable-everything \
  --enable-encoder=h264_videotoolbox,hevc_videotoolbox,aac,aac_at,pcm_f32le,pcm_s16le,rawvideo,png \
  --enable-decoder=rawvideo,png,aac,aac_at,aac_latm,mp3,mp3float,mp3_at,flac,alac,alac_at,vorbis,opus,'pcm_*','adpcm_*' \
  --enable-demuxer=rawvideo,wav,w64,aiff,mp3,aac,flac,ogg,mov,matroska,caf,image2,image2pipe,png_pipe,pcm_f32le,pcm_s16le \
  --enable-muxer=mp4,mov,ipod,pcm_f32le,pcm_s16le,wav,null,rawvideo \
  --enable-parser=aac,aac_latm,mpegaudio,flac,opus,vorbis,h264,hevc,png \
  --enable-bsf=aac_adtstoasc,h264_mp4toannexb,extract_extradata \
  --enable-protocol=file,pipe,fd \
  --enable-filter=pad,scale,format,null,anull,aformat,aresample,volume,setpts,fps,trim,atrim,copy,acopy,apad,amix,pan,transpose,crop,colorspace

make -j"$(sysctl -n hw.ncpu)"
./ffmpeg -hide_banner -L 2>&1 | grep -q 'GNU Lesser General Public' || { echo "not LGPL!" >&2; exit 1; }
strip -o "$HERE/ffmpeg-arm64" ffmpeg
cp LICENSE.md "$HERE/LICENSE-FFMPEG.txt"
printf '\n\n-----\n\n' >> "$HERE/LICENSE-FFMPEG.txt"
cat COPYING.LGPLv2.1 >> "$HERE/LICENSE-FFMPEG.txt"
"$HERE/ffmpeg-arm64" -hide_banner -version | head -1
