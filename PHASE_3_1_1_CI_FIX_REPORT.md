# Phase 3.1.1 — GitHub Actions CI Fix Report

**Repository:** `Ajinkumar-project/boycott-subscription-modern`  
**Base Branch:** `main` (`e54a55172ead9491f91ffeaff5aa8542a39c2845`)  
**Fix Branch:** `fix/phase-3-1-ci-failures`  
**Reference Failing CI Run:** `https://github.com/Ajinkumar-project/boycott-subscription-modern/actions/runs/48323251291`  
**Pinned Toolchain:** Flutter `3.50.2` (`stable`), Dart `3.14.2`

---

## 1. Inspected Android & Plugin Versions

| Component | Configured / Resolved Version | Notes |
|---|---|---|
| Flutter SDK | `3.50.2` (`stable`) | Dart `3.14.2` |
| Gradle Wrapper | `9.5.0` (`gradle-9.5.0-all.zip`) | Required by Flutter `3.50.2` (`>= 9.3.1` error, `9.5.0` recommended) |
| Android Gradle Plugin (AGP) | `9.3.1` | Configured in `android/settings.gradle.kts` |
| Kotlin Gradle Plugin (KGP) | `2.4.20` | Configured in `android/settings.gradle.kts` |
| App Android SDK Config | `compileSdk = 36`, `minSdk = 24`, `targetSdk = 36` | Via `flutter.*` in `android/app/build.gradle.kts` |
| Android Compatibility Flags | `android.newDsl=false`, `android.builtInKotlin=false` | Intentionally retained in `android/gradle.properties` |
| Previous Metadata Plugin | `metadata_god: ^1.1.0` | Latest release on `pub.dev` (published `2025-08-18`) |
| Replacement Metadata Plugin | `flutter_taglib: ^1.7.0` | TagLib `2.3` via Dart Native Assets (`hooks`); `compileSdk = 34` |
| Audio Session Plugin | `audio_session: 0.2.2` | Transitive dependency of `just_audio: ^0.10.5`; `compileSdk = 35` |
| MediaStore Export Plugin | `media_store_plus: 0.1.3` | Latest release on `pub.dev` (`SNNafi/media_store_plus` `main` `7d3760c`); `compileSdkVersion 33` |

---

## 2. Root Causes Identified

### A. Android Failure: `metadata_god-1.1.0/cargokit/gradle/plugin.gradle` line 63
- Error: `Could not find method exec() ... on project ':metadata_god'`.
- `metadata_god 1.1.0` embeds Cargokit (`cargokit/gradle/plugin.gradle`), which calls `project.exec { ... }` at lines 63 and 68 inside `@TaskAction def build()`.
- **Gradle 9.0 removed `Project.exec(Closure)`** (requiring injected `ExecOperations` instead).
- Inspection of `metadata_god`'s `CHANGELOG.md`, `pub.dev`, `KRTirtho/frb_plugins`, and `irondash/cargokit` showed:
  - `metadata_god 1.1.0` is already the newest release on `pub.dev` (no newer upstream release exists).
  - Upstream `irondash/cargokit` (`main`) still calls `project.exec` in `gradle/plugin.gradle`.
  - `KRTirtho/frb_plugins` stopped shipping prebuilt GitHub release binaries after `metadata_god-v0.5.3` (`1.1.0` has empty `cargokit.yaml` and requires `rustup` + `cargo` source compilation on every build host).

### B. Web Failure & Conditional Import Isolation
- `metadata_god 1.1.0` (`frb_generated.web.dart:183:36`) failed under Dart `3.14.2` (`extension type` syntax rejected with `sdk: >=3.0.0 <4.0.0`).
- Platform-specific packages (`flutter_taglib`, `media_store_plus`, `just_audio_background`, `dart:io`) are isolated behind `if (dart.library.io)` conditional exports (`lib/Downloads/song_pipeline_service.dart`, `lib/Downloads/download_lookup.dart`, `lib/app/platform_bootstrap.dart`). Web builds never import or execute unsupported native metadata/filesystem code.

### C. Formatting, Analyzer & Smoke Test Fixes (Run `48323251291`)
- Flutter `3.50.2` deprecated `package:flutter/material.dart` in favor of `package:material_ui/material_ui.dart` (`13` analyzer warnings). Resolved cleanly by adding `material_ui: ^1.13.0` and updating imports without suppressing analyzer checks.
- Replaced obsolete counter-template assertions in `test/widget_test.dart` with an offline, leak-free smoke test for `configureDependencies(...)`, `BoycottAppScope`, and `MyApp`.
- Formatted all Dart sources in `lib/` and `test/` with `dart format`.

### D. Android Failure: `:media_store_plus:checkDebugAarMetadata` (`compileSdk 33` vs AndroidX `>= 34`)
- **Error:** `15 issues were found when checking AAR metadata` — `:media_store_plus` compiled against `android-33`, while resolved AndroidX dependencies (`androidx.core:core:1.13.1`, `androidx.exifinterface:exifinterface:1.4.1`, `androidx.fragment:fragment:1.7.1`, `androidx.lifecycle:*:2.7.0`, and transitive AndroidX artifacts pulled via `io.flutter:flutter_embedding_debug` and app plugins) declare `minCompileSdk=34` in `aar-metadata.properties`.
- **Why `:app`'s `compileSdk = 36` did not cover `:media_store_plus`:** In Flutter/Gradle multi-module Android builds, `:app`'s `compileSdk = flutter.compileSdkVersion` (`36`) applies only to `:app`; each plugin subproject configures its own `compileSdk`. Meanwhile, `media_store_plus 0.1.3` (already the latest release on `pub.dev` and `SNNafi/media_store_plus` `main` `7d3760c`) hardcodes `compileSdkVersion 33` in `android/build.gradle`.
- **Other plugin `compileSdk` values inspected:** `sqflite_android: 36`, `path_provider_android: flutter.compileSdkVersion (36)`, `audio_service: 35`, `audio_session: 35`, `just_audio: 35`, `flutter_native_splash: 35`, `flutter_taglib: 34`, `media_store_plus: 33`.
- **Fix applied in `android/build.gradle.kts`:** Added a `subprojects` hook (before `project.evaluationDependsOn(":app")`) for `com.android.library` using `LibraryAndroidComponentsExtension.finalizeDsl` to raise any library plugin's `compileSdk` below `35` up to `35` (when `compileSdkPreview == null`).
  - Raises `media_store_plus` (`33 -> 35`) and `flutter_taglib` (`34 -> 35`) while leaving `35`/`36` plugins untouched and staying `<= :app`'s `36`.
  - Verified `MediaStorePlusPlugin.kt`, `DocumentTreeInfo.kt`, and `SaveInfo.kt` use standard Android `MediaStore`, `ContentResolver`, `DocumentFile`, and Flutter plugin APIs compatible with API 35, preserving all public-Downloads audio and lyrics saving behavior.
  - Preserved `minSdk`, `targetSdk`, AndroidX dependency versions, `android.newDsl=false`, `android.builtInKotlin=false`, and `:checkDebugAarMetadata` validation (no checks disabled or downgraded).
- **CI SDK provisioning in `.github/workflows/flutter-ci.yml`:** Added an explicit `sdkmanager` step to `build_android` to accept Android SDK licenses and install `platforms;android-35`, `platforms;android-36`, `build-tools;35.0.0`, and `build-tools;36.0.0` before `flutter build apk --debug`.

---

## 3. Metadata Package Evaluation & Resolution

Evaluated alternatives to `metadata_god 1.1.0` without downgrading Gradle `9.5.0`:

| Candidate | Evaluation Result |
|---|---|
| Newer `metadata_god` release | None exists (`1.1.0` is latest on `pub.dev`). |
| Minimal local patch to `metadata_god` | Would require vendoring the entire crate + Cargokit and still relies on `rustup` + `cargo` NDK cross-compilation on every runner due to missing `1.1.0` prebuilt binaries. |
| `audiotags 1.4.5` | Also uses Cargokit (`rust_builder/cargokit/gradle/plugin.gradle`) with `project.exec`, `compileSdkVersion 31`, and `kotlin_version 1.6.10`. |
| `metatagger 2.3.1` | Pure Dart, but its MP4/M4A writer updates `moov` without relocating `stco`/`co64` chunk offsets when `moov` precedes `mdat`. |
| `haudiotagger 3.2.0` | Sets `compileSdkVersion 37` and `kotlin { jvmToolchain(17) }` without applying `kotlin-android` (incompatible with `android.builtInKotlin=false`). |
| **`flutter_taglib 1.7.0` (Selected)** | Maintained release (`2026-11-25`) wrapping **TagLib 2.3** via Dart Native Assets (`hooks`). Ships prebuilt binaries for Android (`arm64-v8a`, `armeabi-v7a`, `x86_64`), Linux (`x64`), and Windows (`x64`), and compiles TagLib `2.3` via Clang C++17 on iOS/macOS. Uses `android/build.gradle.kts` (`JvmTarget.JVM_17`, no `cargokit`, no `project.exec`). |

### Implementation Details
- Replaced `metadata_god: ^1.1.0` with `flutter_taglib: ^1.7.0` in `pubspec.yaml`.
- Updated `lib/Downloads/song_pipeline_service_io.dart` to write all track metadata (`title`, `artist`, `album`, `albumArtist`, `genre`, `track`, `trackTotal`, `year`) and embedded cover artwork (`setCover` with image MIME-type detection) using `TagLibFile.open`, `setProperties`, `save()`, and `close()`.
- Updated `lib/app/platform_bootstrap_io.dart` to probe `TagLibFile.isSupported` on native startup instead of `MetadataGod.initialize()`.
- Preserved `lib/Downloads/song_pipeline_service_stub.dart` and `lib/app/platform_bootstrap_stub.dart` so Web remains completely isolated.
- Updated iOS minimum deployment target (`IPHONEOS_DEPLOYMENT_TARGET` and `MinimumOSVersion`) from `13.0` to `14.0` in `ios/Runner.xcodeproj/project.pbxproj` and `ios/Flutter/AppFrameworkInfo.plist` to match `flutter_taglib.podspec` (`s.platform = :ios, '14.0'`).
- Added `test/downloads/song_pipeline_service_test.dart` to verify real native metadata + cover art round-trip writing and reading via TagLib.

---

## 4. Kotlin Gradle Plugin (KGP) Warning Review

Flutter `3.50.2`'s `DependencyVersionChecker` / `FlutterPluginUtils.detectApplyingKotlinGradlePlugin` warns when `android.builtInKotlin=false` or `org.jetbrains.kotlin.android` is still applied by the app or plugins:

- **App (`android/app/build.gradle.kts`):** Currently applies `org.jetbrains.kotlin.android` (`2.4.20`) with `kotlin { compilerOptions { jvmTarget = JvmTarget.JVM_17 } }`. Kept `android.builtInKotlin=false` and `android.newDsl=false` in `android/gradle.properties` for plugin compatibility.
- **`audio_session`:** `just_audio: ^0.10.5` transitively resolves `audio_session: 0.2.2`, which still applies `kotlin-android` in Groovy `build.gradle`. Upstream `audio_session: 0.2.4` **does** support AGP 9 / Built-in Kotlin (via `build.gradle.kts` checking `agpMajor < 9` and setting `minSdk = 24`).
- **`media_store_plus`:** `0.1.3` is the **latest** release on `pub.dev`; its `android/build.gradle` still applies `kotlin-android` (`kotlin_version = 1.7.20`, `jvmTarget = 1.8`). No Built-in Kotlin compatible release exists yet.
- **`flutter_taglib`:** `1.7.0` uses `android/build.gradle.kts` with `JvmTarget.JVM_17` and explicitly applies `id("kotlin-android")`.
- **Conclusion:** Enabling AGP 9 Built-in Kotlin (`android.builtInKotlin=true`) right now would break `media_store_plus: 0.1.3` (and `flutter_taglib` / `audio_session 0.2.2`). Following the constraint against broad Android migrations merely to silence warnings, `android.builtInKotlin=false` and `android.newDsl=false` are intentionally retained.

---

## 5. Verification Results (Flutter `3.50.2` / Dart `3.14.2`)

| Check | Status | Details |
|---|---|---|
| `flutter pub get` | Passed | Resolved `flutter_taglib 1.7.0`, `media_store_plus 0.1.3`, removed `metadata_god 1.1.0` & `flutter_rust_bridge` |
| `dart format --output=none --set-exit-if-changed lib test` | Passed | `Formatted 46 files (0 changed) in 0.39 seconds.` |
| `flutter analyze` | Passed | `No issues found!` |
| `flutter test` | Passed | `24/24` tests passed (includes real native TagLib write/read test & `widget_test.dart`) |
| `flutter build web` | Passed (prior run) | Not re-run after Android-only `android/build.gradle.kts` and `.github/workflows/flutter-ci.yml` edits |
| `flutter build apk --debug` | Blocked Locally (Pending CI Runner) | Failed locally with `[!] No Android SDK found. Try setting the ANDROID_HOME environment variable.` (`java` and Android SDK are not installed in this container); must run on GitHub Actions `build_android` |
| `flutter build windows / linux / macos / ios` | Pending CI Runner | Native toolchains (`clang`, `cmake`, `ninja`, Visual Studio, Xcode) unavailable in local container |

### Separate Runner Note (macOS Capacity)
- In Run `48323251291`, `build_macos` was cancelled due to GitHub Actions macOS runner capacity/acquisition rather than a code compilation error. That runner-capacity issue is independent of the `metadata_god` / Gradle 9 / `media_store_plus` / Web fixes and should be retried in the subsequent Actions run if `macos-latest` experiences queueing.

---

## 6. Commit & Push Status

- `git status` in this container reports `fatal: not a git repository (or any of the parent directories): .git` (the workspace snapshot does not include `.git` metadata or remote credentials).
- Consequently, committing and pushing to `fix/phase-3-1-ci-failures` and triggering live GitHub Actions verification could not be executed from this container.
- Stage and push the updated workspace files (`android/build.gradle.kts`, `.github/workflows/flutter-ci.yml`, `PHASE_3_1_1_CI_FIX_REPORT.md`, and prior Phase 3.1.1 changes) on branch `fix/phase-3-1-ci-failures` from your local Git clone to trigger `.github/workflows/flutter-ci.yml` across all 7 CI jobs (`quality_checks`, `build_android`, `build_web`, `build_windows`, `build_linux`, `build_macos`, `build_ios`).
