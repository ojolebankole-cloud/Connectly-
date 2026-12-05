# Flutter WebRTC native bindings
-keep class com.cloudwebrtc.webrtc.** { *; }
-keep class org.webrtc.** { *; }
-keep class org.jni_zero.** { *; }

# SQLCipher native classes used by the encrypted Journal database.
-keep class net.sqlcipher.** { *; }

# Native CallKit / self-managed Telecom ConnectionService bindings.
-keep class com.hiennv.flutter_callkit_incoming.** { *; }

# FFmpegKit JNI entry points and callbacks must survive R8 in release builds.
# The pinned 2.5.8 plugin also ships consumer rules; this app-level rule is a
# defensive guarantee for the exact Android Maven implementation.
-keep class com.antonkarpenko.ffmpegkit.** { *; }
-dontwarn com.antonkarpenko.ffmpegkit.**
