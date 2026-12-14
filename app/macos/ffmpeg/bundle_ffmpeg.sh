#!/bin/sh
# Copies an FFmpeg binary into Pompedin.app/Contents/Resources/ffmpeg so MP4
# export works without a system install. Uses, in order:
#   $POMPEDIN_FFMPEG, then the pinned arm64 build next to this script.
# If neither exists the app falls back to a system ffmpeg (Homebrew etc.).
set -e
DEST="$BUILT_PRODUCTS_DIR/$CONTENTS_FOLDER_PATH/Resources"
for c in "$POMPEDIN_FFMPEG" "$PROJECT_DIR/ffmpeg/ffmpeg-arm64"; do
  if [ -n "$c" ] && [ -f "$c" ]; then
    mkdir -p "$DEST"
    cp -f "$c" "$DEST/ffmpeg"
    chmod +x "$DEST/ffmpeg"
    cp -f "$PROJECT_DIR/ffmpeg/LICENSE-FFMPEG.txt" "$DEST/LICENSE-FFMPEG.txt" 2>/dev/null || true
    if [ -n "$EXPANDED_CODE_SIGN_IDENTITY" ]; then
      codesign --force --sign "$EXPANDED_CODE_SIGN_IDENTITY" --timestamp=none "$DEST/ffmpeg" || true
    fi
    echo "Bundled FFmpeg from $c"
    exit 0
  fi
done
echo "warning: no FFmpeg binary found to bundle; MP4 export will use a system ffmpeg"
