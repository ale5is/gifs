# Gasmoxian Android Port

This folder contains the Android app for the Gasmoxian launcher flow.

## Included

- Gasmoxian-only launcher UI.
- CTR BIN/CUE picker and app-private ROM staging.
- PS1 BIOS picker and validation.
- xdelta3 patch flow.
- Embedded GPL DuckStation runtime for `arm64-v8a`.
- Touch overlay and physical controller input bridge.
- Copy/export log actions for debugging.

## Not Included

The app does not include any PlayStation BIOS, Crash Team Racing disc image, or patched ROM. Users must provide their own legally dumped files.

## Build

From this folder:

```powershell
gradle :app:assembleDebug -PenableDuckCore=true
```

The final project-level APK is copied to `gasmoxian-android-arm64.apk` from the repository root after a successful build.
