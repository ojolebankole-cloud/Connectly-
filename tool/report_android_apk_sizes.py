#!/usr/bin/env python3
"""Report ABI, native-library, DEX, resource and total APK sizes."""
from __future__ import annotations

import sys
import zipfile
from pathlib import Path

EXPECTED_ABIS = {"armeabi-v7a", "arm64-v8a", "x86_64"}


def human(size: int) -> str:
    value = float(size)
    for unit in ("B", "KiB", "MiB", "GiB"):
        if value < 1024 or unit == "GiB":
            return f"{value:.2f} {unit}"
        value /= 1024
    return f"{size} B"


def report(directory: Path, variant: str) -> None:
    for abi in sorted(EXPECTED_ABIS):
        apk = directory / f"app-{abi}-{variant}.apk"
        if not apk.is_file() or apk.stat().st_size == 0:
            raise SystemExit(f"Missing ABI APK: {apk}")
        with zipfile.ZipFile(apk) as archive:
            entries = [item for item in archive.infolist() if not item.is_dir()]
            native = [item for item in entries if item.filename.startswith("lib/") and item.filename.endswith(".so")]
            found_abis = {
                parts[1]
                for item in native
                if len(parts := item.filename.split("/")) >= 3
            }
            if found_abis != {abi}:
                raise SystemExit(
                    f"{apk.name} should contain only {abi} native libraries; found {sorted(found_abis)}"
                )
            dex_bytes = sum(item.file_size for item in entries if item.filename.endswith(".dex"))
            resource_bytes = sum(
                item.file_size
                for item in entries
                if item.filename == "resources.arsc" or item.filename.startswith("res/")
            )
            native_bytes = sum(item.file_size for item in native)
            asset_bytes = sum(item.file_size for item in entries if item.filename.startswith("assets/"))
            print(f"\n{apk.name}: {human(apk.stat().st_size)}")
            print(f"  Native .so total: {human(native_bytes)} across {len(native)} libraries")
            print(f"  DEX total:        {human(dex_bytes)}")
            print(f"  Resources:        {human(resource_bytes)}")
            print(f"  Assets:           {human(asset_bytes)}")
            for item in sorted(native, key=lambda entry: entry.file_size, reverse=True)[:8]:
                print(f"    {human(item.file_size):>10}  {item.filename}")


def main() -> None:
    if len(sys.argv) != 3 or sys.argv[2] not in {"debug", "release"}:
        raise SystemExit("Usage: report_android_apk_sizes.py <flutter-apk-output-dir> <debug|release>")
    report(Path(sys.argv[1]), sys.argv[2])


if __name__ == "__main__":
    main()
