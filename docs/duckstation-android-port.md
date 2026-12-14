# DuckStation Android Port Map

Source inspected:

```text
duckstation-latest/duckstation-latest
```

## What Is Present

The native DuckStation core has Android-aware code paths:

- `src/common/CMakeLists.txt` links Android `log`.
- `src/util/CMakeLists.txt` has `ANDROID` branches for EGL/OpenGL and avoids SDL/cubeb.
- `src/util/window_info.h` already defines `WindowInfoType::Android`.
- Vulkan swapchain code handles `ANativeWindow`.
- Input manager declares Android input support via `InputSource::CreateAndroidSource()`.

## What Is Missing

This source archive does not contain the Android app wrapper:

- no `AndroidManifest.xml`
- no `build.gradle` / `settings.gradle`
- no `gradlew`
- no Java/Kotlin activity
- no Android resources
- no JNI entry file
- no implementation of `InputSource::CreateAndroidSource()`
- no original `opengl_context_egl_android.h`, although `src/util/opengl_context.cpp` includes it for Android
- no Android `Host::...` implementation equivalent to `src/duckstation-qt/qthost.cpp`

## Added In This Workspace

An initial custom Android host scaffold has been added:

```text
duckstation-latest/duckstation-latest/android-app
```

It includes:

- Android Gradle application project.
- Full-screen `MainActivity` with a scrollable emulator menu.
- `SurfaceView` render host.
- Java/native bridge class.
- Native `onlinectr_duckstation` JNI library target.
- Surface, lifecycle, boot, touch, key, settings, reset, stop, save-state, and load-state JNI entry points.
- `ACTION_VIEW` import path for patched BIN files.
- Custom package name `com.onlinectr.duckstation`.
- In-app game picker.
- In-app BIOS picker.
- Persisted player name, renderer, fast boot, fullscreen, stretch display, touch controls, and save-state slot.
- Persisted Android audio backend selection.
- Control mapper with persisted button/key bindings.
- Touch control overlay.

Android-specific native stubs have also been added:

```text
duckstation-latest/duckstation-latest/android/opengl_context_egl_android.h
duckstation-latest/duckstation-latest/src/util/android_input_source.cpp
```

An OnlineCTR memory seam has been added inside DuckStation core:

```text
duckstation-latest/duckstation-latest/src/core/onlinectr_memory_bridge.h
duckstation-latest/duckstation-latest/src/core/onlinectr_memory_bridge.cpp
```

This exposes:

- `OnlineCTR::GetEmulatorMemoryView()`
- `OnlineCTR::ResolvePS1Address(address)`

The goal is to port the PC client away from external shared memory and into direct in-process DuckStation RAM access.

The OnlineCTR launcher now defaults to launching the custom package:

```text
android/app/src/main/java/com/onlinectr/launcher/LauncherSettings.java
```

## Required Port Pieces

To make a new Android DuckStation port from this tree, the minimum host layer needs:

- Android Gradle app project.
- Native CMake target that builds `common`, `util`, `core`, and a new Android host library.
- Java/Kotlin `Activity` with a `SurfaceView` or `NativeActivity` style surface.
- JNI bridge to pass:
  - app files directory
  - BIOS path
  - ROM path
  - `ANativeWindow`
  - lifecycle events
  - touch/gamepad input
- Android implementation of `Host::...` functions used by core/video/input.
- Android render window implementation returning `WindowInfoType::Android`.
- Android input source implementation for touchscreen/controller events.
- Android asset/resource lookup for DuckStation resources.

Remaining after the initial scaffold:

- Finish linking DuckStation `dep`, `common`, `util`, `core`, and `scmversion` targets into `onlinectr_duckstation`.
- Implement the Android `Host::...` functions currently provided by Qt on desktop.
- Replace the JNI logging boot stub with `System::BootSystem(...)`.
- Populate `WindowInfo` from `ANativeWindow` and connect it to the video thread.
- Translate the staged Android touch/gamepad/control mapper events into `InputManager` events.
- Package DuckStation resource files into Android assets or app storage.
- Wire more BIOS, display, save-state, and controller settings into the actual DuckStation configuration layer.
- Integrate OnlineCTR client logic in-process against DuckStation memory/state.

Current core-link blocker:

- The Android dependency package now exists for `arm64-v8a` under `android-deps/prebuilt/android-arm64`.
- `ONLINECTR_LINK_DUCKSTATION_CORE=ON` configures and links successfully for arm64 using that dependency prefix.
- The experimental target now intentionally references `System::GetState()`, so the linker keeps DuckStation core symbols instead of discarding the static library.
- The experimental target produces `libonlinectr_duckstation.so` with DuckStation `common`, `util`, `core`, `scmversion`, and the bundled Speex resampler object linked in.
- `gradle :app:assembleDebug -PenableDuckCore=true` builds an arm64 APK with the DuckStation dependency `.so` files packaged beside `libonlinectr_duckstation.so`.
- Remaining work has moved from "make the core link" to "make the linked core stable at runtime": replace the temporary Android host/UI no-ops with real Android behavior, connect the render surface/audio/input loops, package DuckStation resources, and test the first on-device boot logs.

Core-link progress in this workspace:

- `android/app/src/main/cpp/CMakeLists.txt` now has an experimental `ONLINECTR_LINK_DUCKSTATION_CORE` option.
- With that option enabled manually, CMake imports DuckStation `dep`, `src/common`, `src/util`, `src/core`, and `src/scmversion` without the Qt frontend.
- The official DuckStation Android dependency sources have been downloaded and verified in `android-deps/duckstation-dependencies/deps-build`.
- The `arm64-v8a` dependency build has been installed to `android-deps/prebuilt/android-arm64`.
- Built Android dependencies include zlib, zstd, libpng, libjpeg-turbo, WebP, libzip, brotli, freetype, harfbuzz, sqlite, shaderc, SPIRV-Cross, cpuinfo, plutosvg, and SoundTouch.
- SoundTouch needed a local manual rebuild with `CMAKE_INTERPROCEDURAL_OPTIMIZATION=OFF` because NDK clang rejected `-fuse-ld=gold`.
- The previous `src/util/animated_image.cpp` `png.h` blocker is fixed.
- Added Android-safe `FileSystem::GetDisplayNameFromPath(...)`.
- Fixed the Android input source stub to match DuckStation's current `DeviceList` tuple shape.
- Added no-op Android fullscreen UI/achievement hooks and excluded desktop fullscreen UI implementation files from Android core builds.
- Replaced the Android stretch compatibility reference to removed `DisplayAspectRatio::MatchWindow` with `DisplayAspectRatio::Stretch()`.
- Enabled DuckStation's POSIX path/file helpers for Android and switched shared memory creation to `ASharedMemory_create()`.
- Added temporary Android host, fullscreen UI, HTTP, crash, achievement, translation, and render-window stubs so the core-linked shared library can link.
- Added an initial real `DuckStationBridge.bootGame()` path: it creates DuckStation data/resource folders under the app files directory, initializes the base settings layer, applies renderer/audio/BIOS settings, starts a native core thread, and calls `System::BootSystem(...)`.
- Enabled DuckStation Vulkan and OpenGL in the experimental arm64 core-linked build.
- Fixed the embedded DuckStation util include path so `android/opengl_context_egl_android.h` is found when the launcher CMake project imports DuckStation.
- Added renderer selection (`Vulkan`, `OpenGL`, `Software`) to the embedded DuckStation options path and pass it through to DuckStation instead of forcing software.
- Added audio backend selection (`AAudio`, `OpenSLES`, `Muted`) to the embedded DuckStation options path.
- Implemented Android AAudio and OpenSL ES `AudioStream` bridges. OpenSL ES uses an Android simple buffer queue fed by DuckStation's audio callback.
- The experimental arm64 core-link build now succeeds and the core-enabled launcher APK is copied to `android-onlinectr-duckcore-arm64-debug.apk`.
- The normal non-core launcher APK still builds for `arm64-v8a`, `armeabi-v7a`, and `x86_64` without packaging DuckStation dependency libraries.

## OnlineCTR Integration Point

For OnlineCTR, integrating the client inside this Android DuckStation fork is better than using a separate process.

The PC client source reads/writes PS1 RAM through DuckStation shared memory. In-process Android integration can instead call directly into the emulator memory/state layer, avoiding Android app sandbox limits.

Relevant OnlineCTR client source:

```text
CTR-ModSDK/mods/Windows/OnlineCTR/Network_PC/Client/CL_main.cpp
```

Relevant DuckStation memory area to inspect next:

```text
duckstation-latest/duckstation-latest/src/core/bus.cpp
duckstation-latest/duckstation-latest/src/core/bus.h
duckstation-latest/duckstation-latest/src/core/system.cpp
duckstation-latest/duckstation-latest/src/core/host.h
```

## Build Environment Note

The workspace now has:

```text
C:/Program Files/Java/jdk-26.0.1
C:/Android/Sdk
```

Both Android debug APKs build:

```text
android/app/build/outputs/apk/debug/app-debug.apk
duckstation-latest/duckstation-latest/android-app/app/build/outputs/apk/debug/app-debug.apk
```

## License Note

The DuckStation source headers state `CC-BY-NC-ND-4.0` plus a packaging restriction. A local experimental port may be useful for development, but distributing an APK or public fork likely needs explicit permission from the DuckStation copyright holder.
