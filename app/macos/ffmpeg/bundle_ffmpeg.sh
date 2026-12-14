#!/bin/sh
# Copies an FFmpeg binary into Pompedin.app/Contents/Resources/ffmpeg so MP4
# export works without a system install. Looks for, in order:
#   $POMPEDIN_FFMPEG, app/macos/ffmpeg/ffmpeg, the legacy Tauri sidecar.
# If none exists the app falls back to a system ffmpeg (Homebrew etc.).
set -e
DEST="$BUILT_PRODUCTS_DIR/$CONTENTS_FOLDER_PATH/Resources"
for c in "$POMPEDIN_FFMPEG" "$PROJECT_DIR/ffmpeg/ffmpeg" "$PROJECT_DIR/../../src-tauri/bin/ffmpeg-aarch64-apple-darwin"; do
  if [ -n "$c" ] && [ -f "$c" ]; then
    mkdir -p "$DEST"
    cp -f "$c" "$DEST/ffmpeg"
    chmod +x "$DEST/ffmpeg"
    if [ -n "$EXPANDED_CODE_SIGN_IDENTITY" ]; then
      codesign --force --sign "$EXPANDED_CODE_SIGN_IDENTITY" --timestamp=none "$DEST/ffmpeg" || true
    fi
    echo "Bundled FFmpeg from $c"
    exit 0
  fi
done
echo "warning: no FFmpeg binary found to bundle; MP4 export will use a system ffmpeg"
