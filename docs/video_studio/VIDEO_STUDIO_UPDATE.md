# Connectly Video Studio — Editing and export update

## Timeline splitting

The selected clip's preview playhead is now the split point. The editor seeks with microsecond precision, rejects cuts too close to either trim edge, keeps both resulting segments linked to the same imported source file, preserves the clip's edit settings, and selects the new right-hand segment after the split. The timeline scrubber is source-time based so trim and speed changes do not introduce a guessed midpoint.

## Editable drawing overlays

Drawing overlays are stored as vector stroke data (normalized points, per-stroke ARGB colour and brush width), not flattened bitmaps. The drawing tool includes a multi-colour palette, four brush sizes, a pen and a proximity eraser. Saved drawings can be reopened for editing; old point-list drawings remain readable through a compatibility path. Export rasterizes the vector strokes at the chosen output dimensions, preserving transparent overlay compositing.

## Media compatibility and encoding

The editor accepts MP4, MOV, M4V, MKV, WebM, AVI, 3GP/3G2, MPEG/MPG, TS/M2TS, FLV, WMV and OGV sources and uses FFprobe metadata to reject files without a readable video stream. If the native platform preview decoder rejects an otherwise readable source, the editor creates a small H.264 preview proxy in the project's cache while keeping the original source untouched for export and splitting. FFmpeg performs source decoding and normalizes the output to broadly compatible H.264/AVC, AAC, yuv420p MP4 with `avc1` tagging and fast-start metadata. Hardware encoder candidates are attempted by platform; any non-cancel hardware failure removes the partial output and retries with the bundled `libopenh264` software encoder. Output dimensions are clamped to a safe range and made even for 4:2:0, with resolution/frame-rate-aware H.264 level and bitrate selection.

This is a best-effort compatibility strategy, not a guarantee that every malformed or unsupported source codec can be decoded or that every device exposes a hardware encoder. If hardware encoding fails, software fallback can be slower and use more battery/CPU.

## FFmpeg licence distribution gate

Connectly exposes an Open-source licenses screen and a strict native distribution verifier. The exact platform native `NOTICE.txt` and `LICENSES/` bundles are not present in the supplied project; placeholder files cannot satisfy distribution obligations. The pinned 2.5.8 package documentation describes the Windows notice bundle, but does not document an equivalent Android/iOS/macOS/Linux bundle. Do not assume those files exist in an artifact or reconstruct them from a generic library list. Use `tool/collect_ffmpeg_licenses.sh` only when the exact artifact root actually contains both files, then run `tool/verify_ffmpeg_distribution.sh`. Android CI may produce test/release build artifacts while the native legal gate remains pending; public distribution is not cleared.

The native notices are necessary but not the whole LGPL review. The release owner must still verify the linkage form, replacement/relinking method, corresponding source, application code needed for relinking, and installation information where required. Do not distribute release binaries until these checks pass. See `THIRD_PARTY_NOTICES.md` and `assets/licenses/ffmpeg/native/README.md`.

## Validation status

Static source inspection and repository-level structural checks were performed. Flutter/Dart SDKs are unavailable in this environment, so `dart format`, `flutter analyze`, unit tests, platform builds, real device exports, hardware encoder selection and codec compatibility testing could not be run here. Do not treat source-level changes as proof of runtime support on every camera/video device.
