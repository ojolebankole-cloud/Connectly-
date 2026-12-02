# Connectly authentication callback configuration

Callback URI: `connectly://auth-callback`

## Android

`android/app/src/main/AndroidManifest.xml` declares the `INTERNET` permission required for Supabase HTTPS requests and an exported browsable VIEW intent filter for scheme `connectly` and host `auth-callback`.

## iOS and macOS

The `CFBundleURLTypes` entries in `ios/Runner/Info.plist` and `macos/Runner/Info.plist` register the `connectly` scheme. macOS Debug/Profile and Release entitlements enable the App Sandbox and outgoing network client access. The Supabase Flutter SDK handles the callback and session exchange.

## Windows

The Flutter Supabase SDK supports app links, but a packaged Windows desktop installation must register the custom protocol at the OS level. For a development install, create a `.reg` file with the actual absolute path to the built executable and merge it into the current user's registry:

```reg
Windows Registry Editor Version 5.00

[HKEY_CURRENT_USER\Software\Classes\connectly]
@="URL:Connectly authentication callback"
"URL Protocol"=""

[HKEY_CURRENT_USER\Software\Classes\connectly\shell\open\command]
@="\"C:\\FULL\\PATH\\TO\\connectly.exe\" \"%1\""
```

Replace the executable path before importing. Do not commit a machine-specific path. A future Windows installer should register and unregister this protocol as part of installation/removal.

## Supabase Dashboard

Add `connectly://auth-callback` under Authentication → URL Configuration → Additional Redirect URLs. The Site URL itself should remain a valid HTTPS origin used by the project. The project email templates should retain the Supabase confirmation/recovery confirmation URL variables and allow the redirect requested by the app.
