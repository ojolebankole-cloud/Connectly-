#!/usr/bin/env bash
set -euo pipefail

if [[ ! -s pubspec.lock ]]; then
  echo "pubspec.lock is missing. Run the 'Resolve and lock Flutter dependencies' GitHub Actions workflow and commit its artifact." >&2
  exit 1
fi

python3 - <<'PYLOCK'
import re
from pathlib import Path

text = Path("pubspec.lock").read_text(encoding="utf-8")
def locked_version(package: str) -> str | None:
    match = re.search(
        rf"(?ms)^  {re.escape(package)}:\n(?P<body>(?:^[ \t]+.*\n)*)",
        text,
    )
    if not match:
        return None
    version = re.search(r'(?m)^    version: "([^"]+)"$', match.group("body"))
    return version.group(1) if version else None

expected = {
    "ffmpeg_kit_flutter_new_full": "2.5.8",
    "camera_windows": "0.2.6+5",
}
for package, wanted in expected.items():
    actual = locked_version(package)
    if actual != wanted:
        raise SystemExit(f"{package} lock mismatch: expected {wanted}, found {actual}")
PYLOCK

test -s assets/licenses/dependencies/LICENSE_INDEX.md || {
  echo "Missing generated package license inventory. Run the dependency-lock workflow and commit its assets/licenses/dependencies artifact." >&2
  exit 1
}

for license in assets/licenses/ffmpeg/LGPL-3.0.txt assets/licenses/ffmpeg/GPL-3.0.txt; do
  test -s "$license" || { echo "Missing license text: $license" >&2; exit 1; }
done

platforms="${RELEASE_PLATFORMS:-android ios}"
for platform in $platforms; do
  notice="assets/licenses/ffmpeg/native/$platform/NOTICE.txt"
  test -s "$notice" || {
    echo "Missing exact FFmpeg native notice for $platform: $notice" >&2
    echo "Collect it from the matching FFmpegKit 2.5.8 native artifact." >&2
    exit 1
  }
done

echo "Dependency lock and FFmpeg notice checks passed for: $platforms"
