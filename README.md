# Gasmoxian Android

Unofficial Android launcher and embedded DuckStation-based runtime for Gasmoxian CTR online play.

This tree started as an OnlineCTR launcher port, but the Android app is now Gasmoxian-focused. The built APK is expected at:

`gasmoxian-android-arm64.apk`

## Current Status

- Gasmoxian is the default and only visible mod path.
- The Android client speaks the Gasmoxian protocol used by the PC client/server.
- Crossplay with PC players is supported through the embedded Gasmoxian client bridge.
- The included Android build targets `arm64-v8a`.
- The embedded emulator core uses older GPL DuckStation commit `aa955b8ae28314ae061613f0ddf13183a98aca03`.
- Users must provide their own legal PlayStation BIOS and Crash Team Racing disc image.

## Credits

- Original Gasmoxian, OnlineCTR, Project Saphi, DuckStation, xdelta3, ENet, CTR-ModSDK, and related project authors retain credit for their respective work.
- Android port direction and project request: BannedPenta AKA Jan Michael.

This repository does not include PlayStation BIOS files, Crash Team Racing disc images, or patched ROMs.

## Build

From the repository root:

```powershell
$env:JAVA_HOME='C:\Program Files\Java\jdk-26.0.1'
$env:ANDROID_HOME='C:\Android\Sdk'
$env:ANDROID_SDK_ROOT='C:\Android\Sdk'
$env:Path='C:\Program Files\Java\jdk-26.0.1\bin;C:\Gradle\bin;C:\Android\Sdk\platform-tools;' + $env:Path
Push-Location android
gradle :app:assembleDebug -PenableDuckCore=true
Pop-Location
```

After a successful build, copy the debug APK to the release filename:

```powershell
Copy-Item -LiteralPath 'android\app\build\outputs\apk\debug\app-debug.apk' -Destination 'gasmoxian-android-arm64.apk' -Force
```

## Notes

- Do not commit user ROMs, BIOS files, exported logs, or generated Android build folders.
- Keep `external-src/CTR-ModSDK/decompile/General/AltMods/Gasmoxian/global.h` aligned with the Gasmoxian PC client/server protocol.
- The launcher intentionally keeps private server input available for compatible Gasmoxian servers.
- `android-deps/prebuilt/android-arm64` is kept so the project can rebuild the embedded DuckStation core without rebuilding every native dependency first.
- Release cleanup removes Gradle/CMake outputs and vendored `.git` histories; rebuilds will recreate generated folders.
