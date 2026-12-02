# Flutter WebRTC native bindings
-keep class com.cloudwebrtc.webrtc.** { *; }
-keep class org.webrtc.** { *; }
-keep class org.jni_zero.** { *; }

# SQLCipher native classes used by the encrypted Journal database.
-keep class net.sqlcipher.** { *; }

# Native CallKit / self-managed Telecom ConnectionService bindings.
-keep class com.hiennv.flutter_callkit_incoming.** { *; }
