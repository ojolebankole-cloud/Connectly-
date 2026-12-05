# Android FFmpeg native-license status — pinned package 2.5.8

Connectly pins `ffmpeg_kit_flutter_new_full` 2.5.8. Its versioned upstream README documents the Windows bundle's `LICENSES/` and `NOTICE.txt` files, but does not document an equivalent Android AAR notice bundle. The 2.5.8 changelog says there were no changes to native libraries; the Android Maven coordinate is `com.antonkarpenko:ffmpeg-kit-full:2.2.3`.

No synthetic `NOTICE.txt` or reconstructed `LICENSES/` directory is supplied here. The Android CI build is allowed to proceed with the package-level LGPL/GPL license texts and dependency inventory, but the native FFmpeg distribution-license check remains visibly pending. Do not publicly distribute Connectly until the exact native component notices, corresponding source/relinking materials, and LGPL obligations have been authoritatively verified and supplied.
