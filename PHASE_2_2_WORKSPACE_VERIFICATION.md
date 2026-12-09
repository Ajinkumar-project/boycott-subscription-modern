# Boycott Sub — Phase 2.2: Workspace Restoration & Verification Report

> **Verification-Only Report — Zero Application Source Modifications**
>
> This report documents the verified restoration of the original Flutter repository (`Ajinkumar-project/Boycott-subscription`), placement of the backend API specification PDF (`docs/boycott-sub-backend-api-documentation.pdf`), preservation of Phase 2.1 documentation and the previous React rewrite backup, direct inspection of all 6 target platforms + `lib/` + `test/`, and honest toolchain execution status.

---

## 1. Executive Verification Summary & Provenance Legend

### Provenance Tags Used in This Report
- **`[Directly Inspected]`** — File contents read directly from `/app/applet` on disk during Phase 2.2 verification.
- **`[Command Verified]`** — Verified by executing shell, Git, filesystem, or HTTP inspection commands in `/app/applet`.
- **`[Blocked — Toolchain Unavailable]`** — Command or build could not run because Flutter, Dart, Java/Android SDK, Xcode, and desktop C++ toolchains are not installed in this Linux container.
- **`[Not Present]`** — Confirmed absent from the restored repository or host OS.
- **`[Owner-Supplied Backend Reference — Direct Repo Inaccessible]`** — Backend implementation details supplied by the project owner referencing `https://github.com/Ajinkumar-project/music-` (which remained inaccessible via Git/GitHub API).

### High-Level Outcome
| Objective | Status | Verified Outcome |
|---|---|---|
| **1. Preserve & Back Up React Rewrite** | **Complete** `[Command Verified]` | Full React rewrite + Phase 2 docs backed up to Git branch `backup/react-rewrite` (`0309a83e44cfdd6c6daeb82862431e340db5c638`) and verified archive `/tmp/boycott_react_workspace_backup.tar.gz` (96 entries, 13 MB). |
| **2. Restore Original Flutter Repo** | **Complete** `[Command Verified]` | Public repo `Ajinkumar-project/Boycott-subscription` cloned/fetched onto isolated Git branch `restore/flutter-original` at exact upstream `main` commit `c169723b044545f3a37f61c8ad62e215426e0ac0`. |
| **3. Place Backend API PDF** | **Complete** `[Command Verified]` | Copied to `docs/boycott-sub-backend-api-documentation.pdf` (`120,790` bytes, `%PDF-1.4`, 17 pages, byte-identical to source PDF). |
| **4. Inspect All Configs & 6 Platforms** | **Complete** `[Directly Inspected]` | Inspected `pubspec.yaml`, `pubspec.lock`, `analysis_options.yaml`, `.metadata`, `devtools_options.yaml`, all **19** Dart files in `lib/`, `test/widget_test.dart`, and all 6 platform directories (`android/`, `ios/`, `web/`, `macos/`, `windows/`, `linux/`). |
| **5. Preserve Phase 2.1 Docs** | **Complete** `[Command Verified]` | `PROJECT_AUDIT.md`, `PHASE_2_API_ENDPOINT_MAPPING.md`, and `PHASE_2_ARCHITECTURE_PLAN.md` preserved untouched on disk. |
| **6. Execute Flutter/Platform Builds** | `[Blocked — Toolchain Unavailable]` | Container (`Linux localhost 4.19.0-gvisor x86_64`) has no `flutter`, `dart`, `java`, Android SDK, Xcode, or C++ build toolchain installed. |

---

## 2. Initial Workspace State & React Rewrite Backup

- **Pre-Restoration Workspace `[Command Verified]`:** `/app/applet` contained an untracked non-Git React/TypeScript/Express rewrite (`package.json`, `server.ts`, `src/`, `node_modules/`, `dist/`, `public/`) alongside `PROJECT_AUDIT.md`, `PHASE_2_API_ENDPOINT_MAPPING.md`, `PHASE_2_ARCHITECTURE_PLAN.md`, and `boycott-sub-backend-api-documentation.pdf` (byte-identical to `public/assets/aistudio/boycott-sub-backend-api-documentation_932eea32.pdf` via `cmp -s`).
- **Tarball Backup `[Command Verified]`:** Created `/tmp/boycott_react_workspace_backup.tar.gz` (~13 MB, 96 entries verified via `tar -tzf`).
- **Git Branch Backup `[Command Verified]`:** Initialized Git in `/app/applet`, configured `git config --global --add safe.directory /app/applet`, and committed all 79 React + Phase 2 documentation files onto branch **`backup/react-rewrite`** at commit **`0309a83e44cfdd6c6daeb82862431e340db5c638`** (`Backup React rewrite and Phase 2 docs before restoring original Flutter repo`).
- **Cleanup Before Checkout `[Command Verified]`:** Removed untracked React runtime build artifacts (`node_modules/`, `dist/`, `public/`) only after verifying both the Git backup commit and tarball integrity. *(Note: an empty/tooling `.vite/` directory remains untracked in the workspace root alongside `.aistudio/` and the untracked Phase 2 Markdown/PDF documentation files.)*

---

## 3. GitHub Repository Restoration (`Ajinkumar-project/Boycott-subscription`)

- **Repository Visibility `[Command Verified]`:** Queried `https://api.github.com/repos/Ajinkumar-project/Boycott-subscription` — confirmed **public** repository (`id: 1124638005`, `"private": false`, `"visibility": "public"`, `default_branch: "main"`).
- **Configured Remote `[Command Verified]`:**
  - `origin`: `https://github.com/Ajinkumar-project/Boycott-subscription.git` (fetch & push).
- **Checked-Out Branch & Commit `[Command Verified]`:**
  - Branch: **`restore/flutter-original`**
  - Commit SHA: **`c169723b044545f3a37f61c8ad62e215426e0ac0`** (`licence updated`, matching `origin/main` HEAD; parent commit `735f8bc` `showcase website added`).
- **Tracked Working Tree Status `[Command Verified]`:** `git status -s` shows **zero modified, staged, or deleted tracked Flutter files**. Only untracked documentation artifacts remain in the working tree:
  - `.aistudio/`
  - `.vite/`
  - `PHASE_2_API_ENDPOINT_MAPPING.md`
  - `PHASE_2_ARCHITECTURE_PLAN.md`
  - `PROJECT_AUDIT.md`
  - `docs/boycott-sub-backend-api-documentation.pdf`

---

## 4. Backend API PDF Verification (`docs/boycott-sub-backend-api-documentation.pdf`)

- **Workspace Path `[Command Verified]`:** `docs/boycott-sub-backend-api-documentation.pdf`
- **File Size `[Command Verified]`:** `120,790` bytes
- **Format & Page Count `[Command Verified]` / `[Directly Inspected]`:** Valid `%PDF-1.4` header, **17 pages** (`Generated from live backend source • v1.0`), covering all 12 mounted Django modules (`/api/health/`, `/api/auth/`, `/api/home/`, `/api/discover/`, `/api/search/`, `/api/songs/`, `/api/albums/`, `/api/artists/`, `/api/provider-playlists/`, `/api/playback/`, `/api/downloads/`, `/api/library/`, `/api/playlists/`, `/api/history/`, `/api/recommendations/`, `/api/analytics/`).
- **Integrity `[Command Verified]`:** Unmodified copy of the owner-supplied PDF (byte-identical to the pre-restoration PDF file).

---

## 5. Toolchain & Runtime Environment Verification

- **Host OS `[Command Verified]`:** `Linux localhost 4.19.0-gvisor #1 SMP x86_64` (Node.js sandbox container).
- **Installed Tool Audit `[Command Verified]`:**

| Tool | Command Result | Status |
|---|---|---|
| `flutter` | `NOT INSTALLED` | `[Blocked — Toolchain Unavailable]` |
| `dart` | `NOT INSTALLED` | `[Blocked — Toolchain Unavailable]` |
| `java` | `NOT INSTALLED` | `[Blocked — Toolchain Unavailable]` |
| `javac` | `NOT INSTALLED` | `[Blocked — Toolchain Unavailable]` |
| `adb` | `NOT INSTALLED` | `[Blocked — Toolchain Unavailable]` |
| `sdkmanager` | `NOT INSTALLED` | `[Blocked — Toolchain Unavailable]` |
| `google-chrome` | `NOT INSTALLED` | `[Blocked — Toolchain Unavailable]` |
| `chromium` | `NOT INSTALLED` | `[Blocked — Toolchain Unavailable]` |
| `clang++` | `NOT INSTALLED` | `[Blocked — Toolchain Unavailable]` |
| `cmake` | `NOT INSTALLED` | `[Blocked — Toolchain Unavailable]` |
| `ninja` | `NOT INSTALLED` | `[Blocked — Toolchain Unavailable]` |
| `pkg-config` | `NOT INSTALLED` | `[Blocked — Toolchain Unavailable]` |
| `xcodebuild` | `NOT INSTALLED` (Linux host) | `[Not Present]` |
| `pod` (CocoaPods) | `NOT INSTALLED` (Linux host) | `[Not Present]` |

---

## 6. Root Flutter Project Configuration

- **Package & Version (`pubspec.yaml:1-19`) `[Directly Inspected]`:**
  - `name: boycott_subscription`
  - `description: "A new Flutter project."` (default template placeholder)
  - `publish_to: 'none'`
  - `version: 1.0.0+1`
- **SDK Constraints (`pubspec.yaml:21-22`, `pubspec.lock:872-875`) `[Directly Inspected]`:**
  - Dart SDK: `^3.10.0` (`>=3.10.0 <4.0.0`)
  - Flutter SDK constraint in `pubspec.lock`: `>=3.35.0`
- **Flutter Metadata (`.metadata:6-31`) `[Directly Inspected]`:**
  - `revision: "f5a8537f90d143abd5bb2f658fa69c388da9677b"`, `channel: "stable"`, `project_type: app`
  - Tracks `root` and `web` migration platforms; marks `lib/main.dart` and `ios/Runner.xcodeproj/project.pbxproj` as `unmanaged_files`.
- **Analyzer Rules (`analysis_options.yaml:10-15`) `[Directly Inspected]`:**
  - Includes `package:flutter_lints/flutter.yaml`
  - **Suppresses 3 analyzer checks globally:** `file_names: ignore`, `dead_code: ignore`, `avoid_print: ignore`.
- **DevTools (`devtools_options.yaml`) `[Directly Inspected]`:**
  - Standard default file with empty `extensions:` block.
- **Assets, Launcher Icons & Splash (`pubspec.yaml:70-119`, `assets/icon/`) `[Directly Inspected]`:**
  - Runtime asset declared: `assets/icon/app logo.jpg` (filename contains a space).
  - `assets/icon/1024.png` (`1,198,377` bytes) and `assets/icon/splash/splash_logo.png` exist on disk for build-time generators.
  - `flutter_launcher_icons`: `android: true`, `ios: true`, `adaptive_icon_background: "#121212"`.
  - `flutter_native_splash`: `color: "#a657f0"`, `image: assets/icon/splash/splash_logo.png` (including `android_12`).

---

## 7. Dependencies & Lockfile Verification (`pubspec.yaml` & `pubspec.lock`)

- **Direct Dependencies (`pubspec.yaml:30-56`) `[Directly Inspected]`:** 20 pub packages + `flutter` SDK.
- **Direct Dev Dependencies (`pubspec.yaml:57-66`) `[Directly Inspected]`:** `flutter_test` (SDK) + `flutter_lints: ^6.0.0`.
- **Key Findings (`[Directly Inspected]`):**
  - **6 Unused / Redundant Direct Dependencies:** `ytmusicapi_dart: ^2.3.0`, `youtube_explode_dart: ^3.0.5`, `jiosaavn: ^0.1.1`, `uri: ^1.0.0`, `html: ^0.15.4`, and `flutter_cache_manager: ^3.4.1` are declared in `pubspec.yaml` but never imported in `lib/`.
  - **Build-Time Tools Misplaced in `dependencies`:** `flutter_launcher_icons: ^0.14.3` (locked `0.14.4`) and `flutter_native_splash: ^2.4.6` (locked `2.4.7`) are listed under `dependencies` instead of `dev_dependencies`.
  - **Dual HTTP Stacks:** Both `http: ^1.6.0` and `dio: ^5.9.0` are used separately.
  - **Audio & Background Stack:** `just_audio: ^0.10.5`, `just_audio_background: ^0.0.1-beta.17` (beta), transitive `audio_service: 0.18.18`, `audio_session: 0.2.2`.
  - **Storage & Tagging:** Legacy `hive: ^2.2.3` + `hive_flutter: ^1.1.0`; native FFI `metadata_god: ^1.1.0` (pulls `flutter_rust_bridge: 2.11.1`); Android-centric `media_store_plus: ^0.1.3`; `path_provider: ^2.1.5`; transitive `sqflite: 2.4.2`.
  - **No Lockfile Drift Attempted:** `pubspec.lock` (875 lines) was left untouched.

---

## 8. Android Platform Verification (`android/`)

- **Gradle & SDK Configuration `[Directly Inspected]`:**
  - `android/app/build.gradle.kts:8-40`: `namespace = "com.example.boycott_subscription"`, `applicationId = "com.example.boycott_subscription"`, `compileSdk = flutter.compileSdkVersion`, `ndkVersion = flutter.ndkVersion`, `minSdk = flutter.minSdkVersion`, `targetSdk = flutter.targetSdkVersion`, `JavaVersion.VERSION_17`, `jvmTarget = "17"`.
  - `android/settings.gradle.kts:20-24`: AGP `com.android.application` **`8.11.1`**, Kotlin `org.jetbrains.kotlin.android` **`2.2.20`**, `dev.flutter.flutter-plugin-loader` `1.0.0`.
  - `android/gradle/wrapper/gradle-wrapper.properties:5`: **`gradle-8.14-all.zip`**.
- **Release Signing Risk (`android/app/build.gradle.kts:34-38`) `[Directly Inspected]`:**
  - `buildTypes.release` explicitly uses `signingConfig = signingConfigs.getByName("debug")` (blocks production/Play Store release).
- **Manifest Configuration (`android/app/src/main/AndroidManifest.xml:1-74`) `[Directly Inspected]`:**
  - `android:label="Boycott Sub"`
  - **Security Risk (line 11):** `android:usesCleartextTraffic="true"` is enabled globally.
  - **Permissions (lines 3-6):** `FOREGROUND_SERVICE_MEDIA_PLAYBACK`, `INTERNET`, `WAKE_LOCK`, `FOREGROUND_SERVICE`. *(Note: no `READ_MEDIA_AUDIO` or `WRITE_EXTERNAL_STORAGE` declared in `main/AndroidManifest.xml`, which impacts direct `/storage/emulated/0/Download` directory scanning on Android 11+ / 13+.)*
  - **Services & Activity (lines 15-60):** Declares **both** `com.ryanheise.just_audio_background.JustAudioBackgroundService` (`exported="false"`) and `com.ryanheise.audioservice.AudioService` (`exported="true"`), `MediaButtonReceiver`, and launches `com.ryanheise.audioservice.AudioServiceActivity` directly as `MAIN`/`LAUNCHER` — leaving `android/app/src/main/kotlin/com/example/boycott_subscription/MainActivity.kt` unused by the manifest.

---

## 9. iOS Platform Verification (`ios/`)

- **Xcode Project Settings (`ios/Runner.xcodeproj/project.pbxproj`) `[Directly Inspected]`:**
  - `PRODUCT_BUNDLE_IDENTIFIER = com.example.boycottSubscription` (lines 371, 550, 572) and `.RunnerTests` (lines 387, 404, 419).
  - `IPHONEOS_DEPLOYMENT_TARGET = 13.0` (lines 349, 475, 526).
  - `CODE_SIGN_STYLE = Automatic`.
- **Info.plist (`ios/Runner/Info.plist:1-52`) `[Directly Inspected]`:**
  - `CFBundleDisplayName`: `Boycott Subscription`
  - `CFBundleName`: `boycott_subscription`
  - **CRITICAL Gap:** **`UIBackgroundModes` (`audio`) is missing** from `ios/Runner/Info.plist`, so background audio playback and lock-screen media continuation are not configured on iOS.
- **AppDelegate (`ios/Runner/AppDelegate.swift:1-13`) `[Directly Inspected]`:**
  - Standard Flutter `@main class AppDelegate: FlutterAppDelegate` calling `GeneratedPluginRegistrant.register(with: self)`.
- **Missing Files `[Not Present]`:**
  - **`ios/Podfile` is `[Not Present]`** (must be generated/committed or created via `pod install` / `flutter build ios` with iOS deployment target `>=13.0` when adding CocoaPods plugins).
  - **`ios/Runner/*.entitlements` is `[Not Present]`**.

---

## 10. Web Platform Verification (`web/`)

- **HTML Entry & PWA Manifest (`web/index.html`, `web/manifest.json`) `[Directly Inspected]`:**
  - `web/index.html:19-30`: Default placeholders `<meta name="description" content="A new Flutter project.">`, `<title>boycott_subscription</title>`, `<meta name="apple-mobile-web-app-title" content="boycott_subscription">`.
  - `web/index.html:52-126`: Uses `flutter_native_splash` inline CSS (`background-color: #a657f0`, light/dark `splash/img/*` `<picture>`), and `<script src="flutter_bootstrap.js" async="">`.
  - `web/manifest.json:2-8`: `"name": "boycott_subscription"`, `"short_name": "boycott_subscription"`, `"description": "A new Flutter project."`, `"background_color": "#0175C2"`, `"theme_color": "#0175C2"` (conflicts with `#a657f0` splash background).
- **Web Runtime Blockers `[Directly Inspected]`:**
  - Current code imports `dart:io` (`Directory`, `File`) directly in `lib/Bloc/bloc_model.dart` and `lib/Downloads/song_pipeline_service.dart`, which fails to compile/run on Web.
  - `media_store_plus` (Android-only), `metadata_god` (Rust FFI desktop/mobile), `just_audio_background` (mobile notification service), and raw `/storage/emulated/0/Download` paths are incompatible with Web.
  - Backend PDF notes browser `Origin` checks + `HttpOnly` `boycott_refresh` cookie (`Path=/api/auth/`) + `?st=` stream tickets for HTML5 `<audio>`, requiring Web-aware HTTP credentials (`withCredentials`) in the Phase 3 rewrite.

---

## 11. macOS Platform Verification (`macos/`)

- **Xcode & App Info (`macos/Runner.xcodeproj/project.pbxproj`, `macos/Runner/Info.plist`, `macos/Runner/Configs/AppInfo.xcconfig`) `[Directly Inspected]`:**
  - `PRODUCT_BUNDLE_IDENTIFIER = com.example.boycottSubscription`
  - `MACOSX_DEPLOYMENT_TARGET = 10.15` (lines 464, 546, 596)
  - `GeneratedPluginRegistrant.swift:8-17` registers `audio_service`, `audio_session`, `just_audio`, and `sqflite_darwin`.
- **CRITICAL Entitlements Blocker (`macos/Runner/Release.entitlements`, `macos/Runner/DebugProfile.entitlements`) `[Directly Inspected]`:**
  - **`macos/Runner/Release.entitlements:5-6`** enables `com.apple.security.app-sandbox = true` and **omits `com.apple.security.network.client`**, blocking ALL outbound HTTPS API/audio requests in sandboxed macOS release builds.
  - **`macos/Runner/DebugProfile.entitlements:5-10`** enables `app-sandbox`, `cs.allow-jit`, and `network.server`, also **missing `com.apple.security.network.client`**.

---

## 12. Windows Platform Verification (`windows/`)

- **CMake & Runner (`windows/CMakeLists.txt`, `windows/runner/Runner.rc`, `windows/runner/main.cpp`) `[Directly Inspected]`:**
  - `BINARY_NAME = "boycott_subscription"` (`windows/CMakeLists.txt:7`)
  - Default template window/company metadata (`com.example`).
- **CRITICAL Plugin Gap (`windows/flutter/generated_plugins.cmake`, `windows/flutter/generated_plugin_registrant.cc`) `[Directly Inspected]`:**
  - `FLUTTER_PLUGIN_LIST` is **empty**; `FLUTTER_FFI_PLUGIN_LIST` contains **only `metadata_god`**.
  - `generated_plugin_registrant.cc` registers **zero plugins**.
  - **No Windows audio backend exists** (`just_audio` does not support Windows out-of-the-box without adding `just_audio_media_kit` / `media_kit_libs_windows_audio` or `media_kit`).
  - `lib/Downloads/song_pipeline_service.dart` uses Android `MediaStore` and `Bloc/bloc_model.dart` uses `/storage/emulated/0/Download`.

---

## 13. Linux Platform Verification (`linux/`)

- **CMake & Runner (`linux/CMakeLists.txt`, `linux/runner/my_application.cc`) `[Directly Inspected]`:**
  - `BINARY_NAME = "boycott_subscription"`, `APPLICATION_ID = "com.example.boycott_subscription"` (`linux/CMakeLists.txt:7, 10`).
- **CRITICAL Plugin Gap (`linux/flutter/generated_plugins.cmake`, `linux/flutter/generated_plugin_registrant.cc`) `[Directly Inspected]`:**
  - `FLUTTER_PLUGIN_LIST` is **empty**; `FLUTTER_FFI_PLUGIN_LIST` contains **only `metadata_god`**.
  - `generated_plugin_registrant.cc` registers **zero plugins**.
  - **No Linux audio backend exists** (`just_audio_media_kit` / `media_kit_libs_linux` or equivalent required for Linux playback).

---

## 14. Application Source Code Inventory (`lib/` — All 19 Dart Files)

Verified via `find lib -type f | sort` `[Command Verified]` and direct reads `[Directly Inspected]`:

| # | File Path | Verified Role | Key Verified Defects / Coupling |
|---|---|---|---|
| 1 | `lib/main.dart` | Entry point, Hive init, `JustAudioBackground.init`, `MultiBlocProvider`, `MyApp` | Creates `AudioPlayer()` inside `MyApp.build()`, attaches uncancelled `playerStateStream` listener in `build()`, calls `loadFavoriteSongs()` on rebuild, passes `player` down widget trees, uses demo channel `'com.ryanheise.bg_demo.channel.audio'`. |
| 2 | `lib/API_Calls/playlist&song_fetcher.dart` | JioSaavn playlist metadata & song list HTTP calls | Unauthenticated raw `http.get` without timeouts/retries; strips `<!--`/`-->` from HTML-commented JSON responses. |
| 3 | `lib/Bloc/bloc_model.dart` | 10 `Cubit` classes (`PlayIndex`, `Isplaying`, `Continueplaying`, `Seeker`, `Position`, `SongDuration`, `Lyrices`, `SongDownloads`, `Apptheam`, `ActiveColor`) | Uncancelled `.listen()` subscriptions in `PlayIndex.current()`, `Position.position()`, `SongDuration.duration()`; no `close()` overrides; `PlayIndex` defaults to `-1`; `SongDownloads.checkIfDownloaded` calls `Directory('/storage/emulated/0/Download').listSync()` synchronously; `fetchlrc` calls `lrc.toString()` on `List<LyricLine>` fallback. |
| 4 | `lib/Downloads/song_pipeline_service.dart` | Downloads `.m4a` via `Dio`, artwork bytes, `MetadataGod` tagging, `MediaStore` save, `.lrc` file write | Android-only `media_store_plus` + `dart:io`; unsanitized song title paths; saves audio to `DirName.download` root while `.lrc` goes to `relativePath: 'Boycott Music'`. |
| 5 | `lib/Lyrics/full_lyrics.dart` | Full-screen synced LRC view (`Fulllyx`) | Fixed `_lineHeight = 100` clips/misaligns wrapped lyrics; `didUpdateWidget` calls `setState(() {})`. |
| 6 | `lib/Lyrics/id&lrc_convertor.dart` | iTunes Search API `trackId` lookup + `parseLRC` | Unauthenticated direct call to `itunes.apple.com`; raw `print` logging. |
| 7 | `lib/Lyrics/lyric_model.dart` | `LyricLine` model + `CenterLyricsView` 2-line preview | `_getActiveIndex()` returns `0` once past final timestamp. |
| 8 | `lib/Lyrics/lyric_provider.dart` | Paxsenix Apple Music & Spotify LRC scraping | Fragile community API; duplicated functions (`fetchLyricsFromQuery`/`fetchLyricsFromQuery1`, `fetchLyricLinesFromTitleArtist2`/`3`); `fetchLyricsFromQuery1` returns `List<LyricLine>` instead of `String` on error. |
| 9 | `lib/Models/playlist_model.dart` | `JiosaavnPlaylist` DTO | Typo `discription`; dead `operator +`; external Vecteezy fallback artwork URL. |
| 10 | `lib/Models/song_model.dart` | `JioSaavnSong` DTO + `toJson`/`fromJson` | **Line 139:** `rights: Map<String, String>.from(json["artistMap"] ?? {})` copies `artistMap` instead of `rights` (and crashes on non-String values); **Lines 100–105:** `firstWhere(...)` without `orElse` crashes on missing quality; `320kbps` `fromJson` checks `"true"` string vs `bool` in `toJson`. |
| 11 | `lib/Song_Data/playingSong.dart` | Global `nowplayingdata`, `favoriteSongs`, Hive `"favorite"` helpers | Global mutable lists without reactive stream notifications; unsafe casts. |
| 12 | `lib/Song_Data/playlist_collection.dart` | 8 hardcoded JioSaavn playlist token arrays + global lists | Launches **56** eager HTTP calls; `topGenresMalayalam` duplicates token `8XHj9btcj6SdFAUQTknEXA__`; `topGenresEnglish` includes trailing `?` in `"v6gwjI,5dnc_?"`. |
| 13 | `lib/Song_Decoder/decoder.dart` | DES-ECB decryption of JioSaavn `encrypted_media_url` | 4 nearly identical copy-pasted DES functions using hardcoded key; to be removed when backend `/api/playback/resolve/` replaces client decryption. |
| 14 | `lib/Ui/home.dart` | Home screen with 8 horizontal carousels + settings drawer | Uses `Future(voidAsyncFn)` inside `FutureBuilder`s (resolves immediately); external Vecteezy URL for Favorites card; hardcoded card heights (`290`); contrast issues in light mode. |
| 15 | `lib/Ui/lyric_page.dart` | Full-screen lyrics page wrapper (`LyricPage`) | Hardcodes white `Scaffold` around `Fulllyx`; fixed `width: 200` header text. |
| 16 | `lib/Ui/miniPlayer.dart` | Persistent bottom miniplayer overlay | Fixed `width: 370` overflows `<370dp` screens; creates `Timer` inside `build()`; indexes `nowplayingdata[currentint]` without bounds check. |
| 17 | `lib/Ui/player_page.dart` | Now Playing screen, scrubber, download/favorite buttons | Fixed `350x350` art; unclamped `Slider(value: ..., max: duration...)`; calls `checkIfDownloaded()` (`listSync()`) and `isfav()` inside `build()`; duplicates 40-line download invocation; `// ignore_for_file: use_build_context_synchronously`. |
| 18 | `lib/Ui/search.dart` | `SearchDelegate` calling JioSaavn search endpoints directly | Clear `IconButton` has empty `onPressed: () {}` (lines 22–23); search query not URI-encoded; fires unthrottled network calls per keystroke; API logic embedded inside UI file. |
| 19 | `lib/Ui/song_list.dart` | Playlist / Favorites / Search results track listing | Uses `Future(songFinder)` (`void async`); deprecated `ConcatenatingAudioSource`; duplicates list rendering 3 times; search mode omits `Scaffold`/miniplayer clearance. |

---

## 15. Test Suite Verification (`test/widget_test.dart`)

- **Present Test Files `[Command Verified]`:** Only `test/widget_test.dart` (`31` lines). No `integration_test/` directory or unit/bloc/repository tests exist.
- **Direct Code Inspection (`test/widget_test.dart:14-29`) `[Directly Inspected]`:**
  - Contains the unmodified Flutter counter template test (`'Counter increments smoke test'`), calling `await tester.pumpWidget(const MyApp());` and asserting `find.text('0')`, `find.byIcon(Icons.add)`, and `find.text('1')`.
  - **Broken by Inspection:** `MyApp` has no counter UI (`0`/`1`/`Icons.add`), requires un-mocked Hive boxes (`"favorite"`, `"settings"`), and allocates `AudioPlayer` + `JustAudioBackground` platform channels.
- **Execution Status:** `flutter test` is **`[Blocked — Toolchain Unavailable]`**.

---

## 16. Build & Command Execution Matrix

| Command / Verification Target | Outcome | Evidence Tag | Notes |
|---|---|---|---|
| `flutter --version` | Not run (`flutter` missing) | `[Blocked — Toolchain Unavailable]` | `.metadata` records original revision `f5a8537f90d143abd5bb2f658fa69c388da9677b` (`stable`). |
| `flutter doctor -v` | Not run (`flutter` missing) | `[Blocked — Toolchain Unavailable]` | Container lacks Flutter/Dart/Android/Xcode/Desktop SDKs. |
| `flutter pub get` | Not run (`flutter` missing) | `[Blocked — Toolchain Unavailable]` | `pubspec.lock` inspected directly (875 lines). |
| `flutter analyze` | Not run (`flutter` missing) | `[Blocked — Toolchain Unavailable]` | `analysis_options.yaml` inspected directly. |
| `flutter test` | Not run (`flutter` missing) | `[Blocked — Toolchain Unavailable]` | `test/widget_test.dart` inspected directly (broken template test). |
| `flutter build apk --debug` | Not run (`flutter`/`java`/Android SDK missing) | `[Blocked — Toolchain Unavailable]` | `android/` configs inspected directly. |
| `flutter build web` | Not run (`flutter`/Chrome missing) | `[Blocked — Toolchain Unavailable]` | `web/` configs + `dart:io` blockers inspected directly. |
| `flutter build windows` | Not run (Linux host, no Windows SDK/Flutter) | `[Blocked — Toolchain Unavailable]` | Missing desktop audio plugin (`generated_plugins.cmake`). |
| `flutter build linux` | Not run (no `clang++`/`cmake`/`ninja`/Flutter) | `[Blocked — Toolchain Unavailable]` | Missing desktop audio plugin (`generated_plugins.cmake`). |
| `flutter build macos` | Not run (Linux host, no Xcode/Flutter) | `[Blocked — Toolchain Unavailable]` | Missing `com.apple.security.network.client` entitlement. |
| `flutter build ios --no-codesign` | Not run (Linux host, no Xcode/CocoaPods/Flutter) | `[Blocked — Toolchain Unavailable]` | Missing `ios/Podfile` and `UIBackgroundModes` (`audio`). |

---

## 17. Differences from `PROJECT_AUDIT.md`

When Phase 1 (`PROJECT_AUDIT.md`) was written, the React rewrite was on disk and the Flutter directories had been removed after a partial earlier read. Restoring the complete repository onto `restore/flutter-original` revealed several concrete updates and newly verified findings:

1. **Dart Source File Count Correction:** `PROJECT_AUDIT.md` (line 8) listed all 19 filenames under `lib/` but misstated the count as *"15 Dart source files"*; `find lib -type f` confirms **19 `.dart` files**.
2. **Previously Unverified Root Files Now Verified `[Directly Inspected]`:** `pubspec.lock` (Flutter `>=3.35.0`, transitive `audio_service`, `audio_session`, `sqflite`, `flutter_rust_bridge`), `.metadata` (`f5a8537f90d143abd5bb2f658fa69c388da9677b`), `devtools_options.yaml`, and `analysis_options.yaml` (explicitly ignoring `file_names`, `dead_code`, and `avoid_print`).
3. **Previously Unverified `test/widget_test.dart` Now Verified `[Directly Inspected]`:** Confirmed to be the untouched default Flutter counter test rather than a custom widget test.
4. **Previously Unverified Android Files Now Verified `[Directly Inspected]`:**
   - `AndroidManifest.xml` sets `android:usesCleartextTraffic="true"` (new medium security finding), declares **both** `JustAudioBackgroundService` and `AudioService`, uses `AudioServiceActivity` (bypassing `MainActivity.kt`), and omits storage/media-audio permissions (`READ_MEDIA_AUDIO`/`WRITE_EXTERNAL_STORAGE`).
   - `settings.gradle.kts` uses AGP `8.11.1` and Kotlin `2.2.20`; `gradle-wrapper.properties` uses `gradle-8.14-all.zip`.
5. **Previously Unavailable Non-Android Platforms Now Audited `[Directly Inspected]`:**
   - **iOS:** Missing `ios/Podfile`, missing `*.entitlements`, and missing `UIBackgroundModes` (`audio`) in `Info.plist`.
   - **macOS:** Missing `com.apple.security.network.client` in both `Release.entitlements` and `DebugProfile.entitlements`.
   - **Windows & Linux:** Both lack any audio playback plugin (`generated_plugins.cmake` contains only `metadata_god`).
   - **Web:** Manifest theme color `#0175C2` mismatches `#a657f0` splash background, template title/description placeholders remain, and `dart:io`/Android-only plugins block compilation.

---

## 18. Phase 2.1 Documentation & Backend Reference Status

- **`PHASE_2_API_ENDPOINT_MAPPING.md` & `PHASE_2_ARCHITECTURE_PLAN.md` `[Command Verified]`:** Both files were preserved completely untouched during repository restoration (`44,917` bytes and `37,439` bytes respectively).
- **Backend Repository Access (`https://github.com/Ajinkumar-project/music-`):** Direct inspection remains unavailable in this container (`HTTP 404` / Git authentication prompt). All claims sourced from the Phase 2.1 backend clarification brief retain explicit **`[Owner-Supplied Backend Reference — Direct Repo Inaccessible]`** provenance tags in the Phase 2.1 reports, while the 17-page PDF at `docs/boycott-sub-backend-api-documentation.pdf` serves as the **`[PDF-Verified]`** baseline contract.

---

## 19. Cross-Platform Readiness & Modernization Blockers

### P0 — Critical Runtime, Security & Platform Blockers
1. **Android Cleartext & Release Signing:** Remove `android:usesCleartextTraffic="true"` (`AndroidManifest.xml:11`) and replace debug signing in `buildTypes.release` (`android/app/build.gradle.kts:37`) for production releases.
2. **macOS Outbound Network Blocked:** Add `<key>com.apple.security.network.client</key><true/>` to `macos/Runner/DebugProfile.entitlements` and `macos/Runner/Release.entitlements`.
3. **Windows & Linux Audio Playback Missing:** `just_audio` alone has zero Windows/Linux plugin registration; add `just_audio_media_kit` + platform `media_kit_libs_*` packages for desktop playback.
4. **iOS Background Audio & CocoaPods:** Add `UIBackgroundModes` -> `audio` to `ios/Runner/Info.plist` and generate/maintain `ios/Podfile` (`platform :ios, '13.0'`).
5. **Web & Desktop `dart:io` / `MediaStore` Incompatibilities:** Isolate file I/O behind platform-aware storage abstractions (no `dart:io` on Web; no `/storage/emulated/0/Download` or `MediaStore` on iOS/macOS/Windows/Linux/Web).
6. **Crash & Lifecycle Bugs in `lib/`:** `AudioPlayer()` created in `MyApp.build()`, uncancelled stream `.listen()` calls, `PlayIndex(-1)` indexing, unclamped `Slider`, `firstWhere` without `orElse`, `song_model.dart:139` `rights`/`artistMap` mismatch, and `lrc.toString()` on `List<LyricLine>`.

### P1 — Architecture, Backend Migration & Offline Persistence
1. **Replace Unofficial Third-Party APIs:** Migrate away from direct JioSaavn (`www.jiosaavn.com/api.php`), hardcoded DES decryption (`lib/Song_Decoder/decoder.dart`), iTunes Search, and Paxsenix LRC APIs onto the authenticated Django REST API (`/api/...` per `docs/boycott-sub-backend-api-documentation.pdf`).
2. **JWT Auth & Web/Native Refresh Flow:** Implement `/api/auth/` (Bearer JWT + `flutter_secure_storage` for native/desktop, `HttpOnly` `boycott_refresh` cookie + trusted `Origin` handling on Web, `?st=` signed stream ticket refresh every <=15 min).
3. **Offline Storage & Sync Architecture:** Replace Hive v2 + raw `Directory.listSync()` with structured local database (`Drift` / SQLite or IndexedDB/OPFS on Web) + verified offline `.m4a` + `.lrc`/`.txt` storage and cleanup of the 6 unused packages in `pubspec.yaml`.

### P2 — UI/UX Polish, Metadata & Test Coverage
1. **Google Stitch Unified Design System:** Replace hardcoded pixel dimensions (`370`, `350x350`, `290`, `_lineHeight = 100`), broken search clear button, and template titles (`"boycott_subscription"`, `"Music Api"`).
2. **Testing & CI Tooling:** Replace template `test/widget_test.dart`, add unit/Bloc/repository/widget tests, remove global `dead_code`/`avoid_print`/`file_names` lint ignores in `analysis_options.yaml`, and execute builds in a Flutter/Android/Xcode/Desktop CI environment.

---

## 20. Phase 2.2 Completion Checklist & Gate for Phase 3 Approval

- [x] React rewrite + prior Phase 2 docs backed up to Git branch `backup/react-rewrite` (`0309a83`) and `/tmp/boycott_react_workspace_backup.tar.gz`.
- [x] Original Flutter repository `Ajinkumar-project/Boycott-subscription` restored onto isolated branch `restore/flutter-original` (`c169723b044545f3a37f61c8ad62e215426e0ac0`) with zero edits to tracked files.
- [x] `docs/boycott-sub-backend-api-documentation.pdf` placed and verified (`120,790` bytes, `%PDF-1.4`, 17 pages).
- [x] `PHASE_2_API_ENDPOINT_MAPPING.md`, `PHASE_2_ARCHITECTURE_PLAN.md`, and `PROJECT_AUDIT.md` preserved untouched.
- [x] Full verification across root configs, all 6 platforms (`android/`, `ios/`, `web/`, `macos/`, `windows/`, `linux/`), all 19 Dart files in `lib/`, `test/widget_test.dart`, and toolchain availability documented with explicit provenance tags.
- [ ] **Awaiting Owner Approval:** Phase 3 implementation (modernization, backend integration, cross-platform fixes, and Stitch UI build) will not begin until you review this verification report and approve proceeding.
