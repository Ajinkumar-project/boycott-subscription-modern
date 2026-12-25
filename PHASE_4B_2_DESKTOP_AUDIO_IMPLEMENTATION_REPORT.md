# Boycott Sub — Phase 4B.2 Implementation Report: Windows & Linux Desktop Audio

**Baseline commit:** `4fe94760b7ef29c078303a82dcd378bf9c935cc6` (`main`)  
**Stage:** 4B.2 (Windows & Linux native audio via `just_audio_media_kit`)  
**CI Flutter / Dart target:** Flutter `3.50.2` / Dart `3.14.2`  
**Local verification environment:** Flutter `3.50.4` / Dart `3.14.4` (`/tmp/flutter`, Linux x86_64 container without `.git`, Android SDK, Windows, Linux GTK, macOS, or iOS toolchains)  
**Production backend:** `https://boycottsub-api.onrender.com`  
**Status:** Implemented and locally verified (format, analyze, 313/313 tests, Web production build); native platform builds pending GitHub Actions CI. **macOS CI remains intentionally deferred and is not a blocker.**

---

## 1. Compatibility Inspection Findings

- **`just_audio` & audio stack:** Existing dependencies remain completely unchanged and un-upgraded:
  - `just_audio: 0.10.5`
  - `audio_service: 0.18.18`
  - `audio_session: 0.2.2`
  - `just_audio_background: 0.0.1-beta.17`
- **Desktop audio packages:** `just_audio_media_kit: ^2.1.0`, `media_kit_libs_linux: ^1.2.1`, and `media_kit_libs_windows_audio: ^1.0.9` resolved cleanly with zero conflicts and **zero upgrades to existing packages** (`pubspec.lock` diff verified).
- **Existing architecture:**
  - `PlatformCapabilities.requiresDesktopAudioBackend` already targets exclusively `AppTargetPlatform.windows` and `AppTargetPlatform.linux`.
  - `PlatformCapabilities.supportsAudioSession` remains exclusively `android`, `ios`, and `macos` (Stage 4B preserved).
  - `bootstrap.dart` already invokes `await initializeNativePlatformServices(resolvedCapabilities);` (line 106) before `configureDependencies(...)` (line 110) lazily constructs the single app-wide `AudioPlayer`.
  - `platform_bootstrap_stub.dart` isolates Web completely; verified `0` references to `JustAudioMediaKit` and `libmpv` in `build/web/main.dart.js`.
- **`MediaKitPlayer` API coverage:** Inspected cached `just_audio_media_kit-2.1.0/lib/mediakit_player.dart` and `lib/just_audio_media_kit.dart`. Implements `play`, `pause`, `seek`, `setVolume` (`volume * 100.0`), `setRate`, `setPitch`, `setLoopMode`, `setShuffle`, queue operations (`add`/`move`/`remove`), `playbackEventMessageStream`, `playerDataMessageStream`, and `release`/`dispose`. Supports `http`, `https`, `file`, `data`, `tls`, etc. in `protocolWhitelist`.

---

## 2. Exact Dependencies Added

Added to `pubspec.yaml` (direct main dependencies):
- `just_audio_media_kit: ^2.1.0` → resolved `2.1.0`
- `media_kit_libs_linux: ^1.2.1` → resolved `1.2.1`
- `media_kit_libs_windows_audio: ^1.0.9` → resolved `1.0.9`

Transitive additions in `pubspec.lock` (7 total changes, 0 unrelated upgrades):
- `media_kit: 1.2.6`
- `safe_local_storage: 2.0.9`
- `universal_platform: 1.1.0`
- `uri_parser: 3.0.2`

---

## 3. Native Platform Configuration & Security Review

### Linux (`media_kit_libs_linux 1.2.1`)
- **Critical finding (`mimalloc`):** Upstream `media_kit_libs_linux-1.2.1/linux/CMakeLists.txt` sets:
  ```cmake
  option(MIMALLOC_USE_STATIC_LIBS "Whether to prefer linking to mimalloc statically" ON)
  ```
  By default, this triggers a configure-time download of `https://github.com/microsoft/mimalloc/archive/refs/tags/v2.1.2.tar.gz` verified by **MD5 only** (`5179c8f5cf1237d2300e2d8559a7bc55`) and compiles `mimalloc.o`.
- **Mitigation applied:** Added `set(MIMALLOC_USE_STATIC_LIBS OFF CACHE BOOL "Whether to prefer linking to mimalloc statically" FORCE)` in `linux/CMakeLists.txt` immediately before `include(flutter/generated_plugins.cmake)`. This avoids the external download/build entirely and falls back cleanly to optional system `libmimalloc.so` or the standard system allocator.
- **System dependency (`libmpv`):** Updated `.github/workflows/flutter-ci.yml` (`build_linux`, `ubuntu-24.04`) to install `libmpv-dev mpv` alongside the existing GTK/CMake dependencies.

### Windows (`media_kit_libs_windows_audio 1.0.9`)
- **External binary download finding (for owner review):** Upstream `media_kit_libs_windows_audio-1.0.9/windows/CMakeLists.txt` downloads a prebuilt archive at CMake configure time:
  - URL: `https://github.com/media-kit/libmpv-win32-audio-build/releases/download/2023-09-24/mpv-dev-x86_64-20230924-git-652a1dd.7z`
  - Transport: HTTPS from the official `media-kit` GitHub organization, pinned to release tag `2023-09-24` (audio-only `libmpv-2.dll`).
  - Integrity check: **MD5 only** (`cd738e16e2a19626d7cfa48801524f8c`); CMake aborts with `FATAL_ERROR` on mismatch. **Not SHA-256.**
  - Binary age: September 24, 2023 (`mpv@652a1dd`).
- **Caveat & future hardening note:** This is the standard upstream `media_kit` Windows audio packaging mechanism (HTTPS + pinned tag + integrity check), not plain HTTP or an unverified floating URL. However, MD5 is cryptographically weaker than SHA-256, it introduces a configure-time GitHub network dependency during `build_windows`, and the prebuilt binary is from 2023. If stricter supply-chain hardening is required later, consider mirroring or vendoring a SHA-256-verified modern `libmpv-2.dll` artifact.
- `windows/CMakeLists.txt` was **not** modified.

---

## 4. Initialization Architecture & Capability Handling

- **New file:** `lib/features/playback/services/desktop_audio_backend.dart`
  - `DesktopAudioBackendCoordinator` accepts an injectable `registerBackend` callback and optional `onError` handler.
  - Strictly gates execution on `capabilities.requiresDesktopAudioBackend` (Windows and Linux only).
  - Enforces a one-time initialization guard (`_initialized`) so duplicate registration cannot occur on repeated calls (whether the first call succeeded or failed).
  - Wraps registration in `try`/`catch`, recording `lastError` and `isAvailable = false` without crashing app startup (e.g., if `libmpv.so` is absent on a user's Linux machine).
- **Updated file:** `lib/app/platform_bootstrap_io.dart`
  - Configures `JustAudioMediaKit.title = 'Boycott Sub'` and invokes:
    ```dart
    JustAudioMediaKit.ensureInitialized(
      linux: linux,
      windows: windows,
      android: false,
      iOS: false,
      macOS: false,
    );
    ```
  - Runs at the start of `initializeNativePlatformServices(...)`, before DI lazily creates the single `AudioPlayer`.
  - Exposes `desktopAudioBackend` getter for diagnostics.
- **Unchanged boundaries:**
  - `lib/app/platform_bootstrap_stub.dart` (Web isolation preserved).
  - `lib/app/di/injection.dart` (single `AudioPlayer`, `JustAudioPlaybackDriver`, `BoycottAudioHandler`, `AudioSessionCoordinator` unchanged).
  - Android notifications, `just_audio_background`, auth, API endpoints, downloads, offline storage, playlists, queue architecture, and bundle IDs untouched.

---

## 5. Tests Added & Local Verification Results

- **New test file:** `test/features/playback/desktop_audio_backend_test.dart` (8 tests):
  - Initializes only Windows backend on Windows (`windows: true, linux: false`).
  - Initializes only Linux backend on Linux (`linux: true, windows: false`).
  - Skips initialization on Android, iOS, macOS, Web, and Fuchsia.
  - Enforces one-time initialization on repeated calls.
  - Captures initialization failures safely without crashing startup or retrying.
  - Preserves Stage 4B `supportsAudioSession` vs `requiresDesktopAudioBackend` separation.
  - Verifies `initializeNativePlatformServices` skips desktop backend on Web and macOS targets.
  - Verifies `JustAudioPlaybackDriver` + `BoycottAudioHandler` lifecycle (`setAudioSource`, `play`, `seek`, `setVolume`, `setSkipSilence`, `pause`, `stop`, idempotent `dispose`).

### Local Verification Summary
| Check | Command | Result |
| --- | --- | --- |
| Dependency resolution | `flutter pub get` + `diff pubspec.lock` | **PASS** (7 added, 0 unrelated upgrades) |
| Formatting | `dart format --output=none --set-exit-if-changed lib test` | **PASS** (`213 files (0 changed)`) |
| Static analysis | `flutter analyze --no-pub` | **PASS** (`No issues found!`, `5.6s`) |
| Full test suite | `flutter test --no-pub --concurrency=1 --timeout=30s -r compact` | **PASS** (`313/313` in `01:37`) |
| Production Web build | `flutter build web --release --no-pub --no-wasm-dry-run --no-source-maps -O1 --dart-define=APP_ENV=production --dart-define=API_BASE_URL=https://boycottsub-api.onrender.com` | **PASS** (`56.2s`, `build/web`, `0` `JustAudioMediaKit`/`libmpv` refs) |
| Android debug APK build | Not available locally (no Android SDK) | **Blocked locally / Pending CI** |
| Windows build | Not available locally (Linux container) | **Blocked locally / Pending CI** |
| Linux build | Not available locally (no GTK/libmpv build toolchain) | **Blocked locally / Pending CI** |
| iOS no-codesign build | Not available locally (non-macOS) | **Blocked locally / Pending CI** |
| macOS build | Deferred per project plan | **Deferred (non-blocking)** |

---

## 6. Files Changed in Stage 4B.2

- `pubspec.yaml` (added `just_audio_media_kit`, `media_kit_libs_linux`, `media_kit_libs_windows_audio`)
- `pubspec.lock` (7 new package entries only)
- `linux/CMakeLists.txt` (forced `MIMALLOC_USE_STATIC_LIBS OFF`)
- `.github/workflows/flutter-ci.yml` (added `libmpv-dev mpv` to `build_linux`)
- `lib/features/playback/services/desktop_audio_backend.dart` (new coordinator)
- `lib/app/platform_bootstrap_io.dart` (wired gated one-time init before `AudioPlayer` creation)
- `test/features/playback/desktop_audio_backend_test.dart` (8 new unit tests)
- `PHASE_4B_2_DESKTOP_AUDIO_IMPLEMENTATION_REPORT.md` (this report)

---

## 7. Known Limitations & Remaining Verification

- **No actual audio output verified:** Unit tests verify platform gating, one-time initialization, failure handling, and driver lifecycle with fakes; real audible playback on Windows and Linux hardware has **not** been tested yet.
- **Native CI builds pending:** Windows (`libmpv-2.dll` download + extraction + MSVC compile), Linux (`libmpv-dev` link + `MIMALLOC_USE_STATIC_LIBS=OFF`), Android debug APK, and iOS no-codesign builds must pass on GitHub Actions CI after committing and pushing.
- **Windows upstream binary caveat:** `media_kit_libs_windows_audio 1.0.9` downloads a 2023-09-24 prebuilt `libmpv` `.7z` archive from GitHub over HTTPS checked with **MD5** (not SHA-256).
- **Linux runtime prerequisite:** End-user Linux systems must have `libmpv` installed at runtime for audio playback to initialize; if missing, `DesktopAudioBackendCoordinator` fails gracefully without crashing app startup.
- **No Git commit/push performed:** This workspace does not contain a `.git` directory, and changes are left ready for review and external commit/push approval.
- **Stage 4C not started:** Work stops strictly at Stage 4B.2 completion.
