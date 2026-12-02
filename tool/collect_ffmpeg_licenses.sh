#!/usr/bin/env bash
set -euo pipefail

# Point this at the extracted LICENSES directory from the exact FFmpegKit
# native artifact used for the release (not a different package/version).
: "${FFMPEG_LICENSES_DIR:?Set FFMPEG_LICENSES_DIR to the extracted native LICENSES directory}"

if [[ ! -d "$FFMPEG_LICENSES_DIR" ]]; then
  echo "FFMPEG_LICENSES_DIR is not a directory: $FFMPEG_LICENSES_DIR" >&2
  exit 1
fi
if [[ ! -f "$FFMPEG_LICENSES_DIR/NOTICE.txt" ]]; then
  echo "NOTICE.txt not found. Use the LICENSES directory from the exact native FFmpegKit artifact." >&2
  exit 1
fi

PLATFORM="${FFMPEG_PLATFORM:-unknown}"
DEST="assets/licenses/ffmpeg/native/$PLATFORM"
mkdir -p "$DEST"
cp -a "$FFMPEG_LICENSES_DIR/." "$DEST/"

if ! grep -qi "ffmpeg" "$DEST/NOTICE.txt"; then
  echo "Copied NOTICE.txt does not appear to describe FFmpeg; review the source artifact." >&2
  exit 1
fi

echo "Copied FFmpeg notices to $DEST"
echo "Review NOTICE.txt for every bundled library, license, version, and source URL."
