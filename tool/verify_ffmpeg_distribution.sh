#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BASE="$ROOT/assets/licenses/ffmpeg/native"
platforms="${FFMPEG_PLATFORMS:-android ios macos windows linux}"
missing=0
for platform in $platforms; do
  dir="$BASE/$platform"
  if [[ ! -s "$dir/NOTICE.txt" ]]; then
    echo "MISSING: $platform/NOTICE.txt (copy from the exact ffmpeg_kit_flutter_new_full 2.5.8 native artifact)"
    missing=1
    continue
  fi
  if ! grep -qi 'ffmpeg' "$dir/NOTICE.txt"; then
    echo "INVALID: $platform/NOTICE.txt does not identify FFmpeg"
    missing=1
  fi
  if [[ ! -d "$dir/LICENSES" ]]; then
    echo "MISSING: $platform/LICENSES/ directory"
    missing=1
  elif ! find "$dir/LICENSES" -type f -size +0c -print -quit | grep -q .; then
    echo "EMPTY: $platform/LICENSES/"
    missing=1
  fi
done
for license in LGPL-3.0.txt GPL-3.0.txt; do
  [[ -s "$ROOT/assets/licenses/ffmpeg/$license" ]] || { echo "MISSING: $license"; missing=1; }
done
if [[ "$missing" -ne 0 ]]; then
  echo "FFmpeg distribution gate FAILED. Do not publish binaries until all exact native notices and license files are present."
  exit 1
fi
echo "FFmpeg notice bundle is present. Verify relinking/source obligations separately for each shipped platform before release."
