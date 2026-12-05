#!/usr/bin/env bash
set -euo pipefail

PLATFORM="${FFMPEG_PLATFORM:-unknown}"
DEST="assets/licenses/ffmpeg/native/$PLATFORM"
TEMP_DIR=""
cleanup() {
  if [[ -n "$TEMP_DIR" && -d "$TEMP_DIR" ]]; then rm -rf "$TEMP_DIR"; fi
}
trap cleanup EXIT

ARTIFACT_DIR="${FFMPEG_ARTIFACT_DIR:-}"

if [[ -n "${FFMPEG_AAR_PATH:-}" ]]; then
  if [[ ! -s "$FFMPEG_AAR_PATH" ]]; then
    echo "FFMPEG_AAR_PATH is missing or empty: $FFMPEG_AAR_PATH" >&2
    exit 1
  fi
  command -v unzip >/dev/null 2>&1 || { echo "unzip is required to inspect the Android AAR." >&2; exit 1; }
  TEMP_DIR="$(mktemp -d)"
  unzip -q "$FFMPEG_AAR_PATH" -d "$TEMP_DIR"
  ARTIFACT_DIR="$TEMP_DIR"
elif [[ -z "$ARTIFACT_DIR" && -n "${FFMPEG_LICENSES_DIR:-}" ]]; then
  # Backward-compatible input: accept either the artifact root or its LICENSES folder.
  if [[ -s "$FFMPEG_LICENSES_DIR/NOTICE.txt" && -d "$FFMPEG_LICENSES_DIR/LICENSES" ]]; then
    ARTIFACT_DIR="$FFMPEG_LICENSES_DIR"
  elif [[ -s "$(dirname "$FFMPEG_LICENSES_DIR")/NOTICE.txt" && -d "$FFMPEG_LICENSES_DIR" ]]; then
    ARTIFACT_DIR="$(dirname "$FFMPEG_LICENSES_DIR")"
  fi
fi

if [[ -z "$ARTIFACT_DIR" || ! -d "$ARTIFACT_DIR" ]]; then
  echo "Set FFMPEG_AAR_PATH (Android AAR) or FFMPEG_ARTIFACT_DIR (extracted native artifact root)." >&2
  exit 1
fi
if [[ ! -s "$ARTIFACT_DIR/NOTICE.txt" ]]; then
  echo "The exact native artifact root does not contain NOTICE.txt: $ARTIFACT_DIR" >&2
  exit 1
fi
if [[ ! -d "$ARTIFACT_DIR/LICENSES" ]] || ! find "$ARTIFACT_DIR/LICENSES" -type f -size +0c -print -quit | grep -q .; then
  echo "The exact native artifact does not contain a non-empty LICENSES/ directory." >&2
  exit 1
fi
if ! grep -qi 'ffmpeg' "$ARTIFACT_DIR/NOTICE.txt"; then
  echo "NOTICE.txt does not identify FFmpeg; refusing to copy it." >&2
  exit 1
fi

mkdir -p "$DEST"
rm -rf "$DEST/LICENSES"
cp "$ARTIFACT_DIR/NOTICE.txt" "$DEST/NOTICE.txt"
cp -a "$ARTIFACT_DIR/LICENSES" "$DEST/LICENSES"

echo "Copied the exact $PLATFORM FFmpegKit native NOTICE.txt and LICENSES/ bundle to $DEST"
