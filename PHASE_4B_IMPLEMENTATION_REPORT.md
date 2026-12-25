# Boycott Sub — Stage 4B Implementation Report

**Repository:** `Ajinkumar-project/boycott-subscription-modern`  
**Stage:** Phase 4B — Audio-Session Reliability, Desktop Audio Assessment, Accessibility & Dependency Audit  
**Baseline commit:** `109023c041fe017080bcddb5271926eb31083272` (GitHub Actions Run #27 passed all 7 jobs)  
**Target CI SDK:** Flutter `3.50.2` / Dart `3.14.2`  
**Local verification SDK:** Flutter `3.50.4` / Dart `3.14.4` (container environment; no `.git` directory, no native Android/Windows/Linux/macOS/iOS toolchains)  
**Production Backend:** `https://boycottsub-api.onrender.com` (prefix `/api/`)

---

## 1. Summary

Stage 4B implemented capability-gated `audio_session` configuration and interruption handling (`AudioSessionCoordinator`), improved accessibility labels/tooltips/slider formatters across core player and navigation views without visual redesign, removed unused direct dependency `flutter_cache_manager`, promoted `audio_session: ^0.2.2` directly with zero version upgrade, and documented why `just_audio_media_kit` was intentionally deferred rather than forced without local/CI verification safety.

All changes were kept strictly within Stage 4B boundaries:
- Stage 4C was **not** started.
- No production app/bundle IDs, signing credentials, auth flows, backend endpoints, downloads, offline storage, or playlists were altered.
- Android `audio_service` background notification handling was preserved intact.
- No commits or pushes were performed.

---

## 2. Initial Inspection Findings

1. **`audio_session` was unconfigured:**
   - `audio_session` (`0.2.2`) was already resolved transitively in `pubspec.lock` and registered in Android, iOS, and macOS `GeneratedPluginRegistrant`s, yet `lib/` never imported `audio_session` or called `AudioSession.configure(AudioSessionConfiguration.music())`.
   - `audio_service` (`0.18.18`) does **not** configure `AudioSession` or subscribe to interruptions or `becomingNoisy` events (it only calls `setActive(false)` inside deprecated `onStop()`).
   - `just_audio` (`0.10.5`) enables `handleInterruptions = true` by default, which contains an unsafe `session.androidAudioAttributes!.usage` null-assertion when `AudioSession` has never been configured and blindly doubles volume on duck end instead of restoring the pre-duck level or respecting manual volume changes during ducking.
2. **Desktop playback (`just_audio_media_kit`):**
   - `just_audio_media_kit` (`^2.1.0`) is the compatible line for `just_audio: 0.10.x`, paired with `media_kit_libs_linux` and `media_kit_libs_windows_audio`.
   - `.github/workflows/flutter-ci.yml` `build_linux` does not install `libmpv-dev`/`mpv`.
   - `media_kit_libs_windows_audio` fetches external `libmpv` `.7z` archives during CMake configure, introducing network/integrity CI risk.
   - `mimalloc` is recommended in `linux/CMakeLists.txt`.
   - This container lacks Windows, Linux GTK, and `libmpv` toolchains, preventing local compilation or playback verification.
3. **Dependency usage:**
   - `flutter_cache_manager` (`^3.4.1`): **0 references** in `lib/`, `test/`, and all platform directories.
   - `just_audio_background` (`^0.0.1-beta.17`): `JustAudioBackground.init` is never called and the plugin is not registered in `GeneratedPluginRegistrant`; it is imported solely for the `MediaItem` type in 2 `lib/` files (`boycott_audio_handler.dart`, `audio_playback_driver.dart`) and 11 `test/` files.
4. **Accessibility gaps:**
   - Missing tooltips on icon buttons in `PlayerPage` (previous, next, favorite, legacy download/retry, feedback menu), `Search` (clear, back, remove recent search), `Home` (menu drawer, search), `DownloadsPage` (per-track options menu), `SettingsPage` (back), and `Fulllyx` (back, previous, play/pause, next).
   - Missing `Semantics` labels and `semanticFormatterCallback`s on seek/volume sliders in `PlayerPage` and `Fulllyx`, and discovery/volume/crossfade sliders in `SettingsPage`.
   - Missing button semantics on `Miniplayer` card and `PlayerPage` lyrics preview, and missing `ExcludeSemantics` on decorative artwork placeholders and audio visualizer bars.

---

## 3. Files Changed

### Added
- `lib/features/playback/services/audio_session_coordinator.dart`
- `test/features/playback/audio_session_coordinator_test.dart`
- `test/app/stage_4b_accessibility_semantics_test.dart`
- `PHASE_4B_IMPLEMENTATION_REPORT.md`

### Modified
- `pubspec.yaml` & `pubspec.lock`
- `lib/core/platform/platform_capabilities.dart`
- `lib/features/playback/bloc/player_bloc.dart`
- `lib/app/di/injection.dart`
- `lib/Ui/miniPlayer.dart`
- `lib/Ui/player_page.dart`
- `lib/Ui/search.dart`
- `lib/Ui/settings_page.dart`
- `lib/Ui/home.dart`
- `lib/Ui/downloads_page.dart`
- `lib/Lyrics/full_lyrics.dart`

---

## 4. Audio Session & Interruption Handling

- Added `PlatformCapabilities.supportsAudioSession` (`isMobile || targetPlatform == AppTargetPlatform.macos`).
- Created `AudioSessionCoordinator` with an injectable `AudioSessionAdapter` (`PlatformAudioSessionAdapter` configures `const AudioSessionConfiguration.music()` via `AudioSession.instance`):
  - **Capability-gated:** Clean no-op on Web, Windows, and Linux.
  - **Single owner:** `injection.dart` passes `handleInterruptions: !resolvedCapabilities.supportsAudioSession` when constructing production `AudioPlayer` instances so `just_audio` does not attach duplicate or conflicting interruption/noisy listeners. `handleAudioSessionActivation` remains enabled (`true`).
  - **Pause interruption (`AudioInterruptionType.pause`):** Pauses active/loading/buffering playback and sets `_pausedByInterruption = true`; resumes on end **only** if the interruption paused playback and the user did not subsequently override playback intent.
  - **Unknown interruption (`AudioInterruptionType.unknown`):** Pauses active playback and **never** auto-resumes.
  - **Becoming noisy (`becomingNoisyEventStream`):** Always pauses active playback, clears any pending auto-resume flag, and **never** auto-resumes.
  - **Ducking (`AudioInterruptionType.duck`):** Captures current volume and lowers driver volume by `duckVolumeFactor` (`0.35` default) without mutating `PlayerState.volume` (so the UI slider stays at the user's chosen level). Restores exact saved volume on duck end unless the user manually adjusted volume during the duck (`notifyUserVolumeChanged()`). Zero volume is never ducked.
  - **User intent tracking:** `PlayerBloc` calls `notifyUserPlaybackIntentChanged()` on user `PlayRequested`, `PauseRequested`, `StopRequested`, queue clearing, and non-recovery track loads, preventing stale interruption-end events from overriding manual actions.
  - **Serialized event flow & safety:** Callbacks dispatch internal `PlayerBloc` events (`_AudioInterruptionPauseRequested`, `_AudioInterruptionResumeRequested`, `_AudioDuckVolumeRequested`), guard against duplicate `initialize()` calls, safely absorb `MissingPluginException`/`PlatformException`, and cancel both stream subscriptions in `dispose()` (called from `PlayerBloc.close()` and `ServiceLocator.reset()`).

---

## 5. Windows & Linux Desktop Audio Decision (`just_audio_media_kit`)

**Decision:** **Deferred** — not added to `pubspec.yaml`, `lib/`, or `.github/workflows/flutter-ci.yml` in Stage 4B.

**Why deferred:**
- Enabling `just_audio_media_kit` (`^2.1.0`) + `media_kit_libs_linux` + `media_kit_libs_windows_audio` requires changing Linux CI (`libmpv-dev`, `mpv`), evaluating `mimalloc` setup in `linux/CMakeLists.txt`, and accepting external `.7z` `libmpv` binary downloads during Windows CMake configuration.
- Compatibility and runtime playback cannot be compiled or validated locally without Windows/Linux GTK/`libmpv` toolchains.

**Recommended safe follow-up (dedicated PR / Stage 4B.2):**
1. Add `libmpv-dev` and `mpv` to `.github/workflows/flutter-ci.yml` `build_linux`.
2. Add `just_audio_media_kit: ^2.1.0`, `media_kit_libs_linux`, and `media_kit_libs_windows_audio`, initializing `JustAudioMediaKit.ensureInitialized()` gated strictly behind `PlatformCapabilities.requiresDesktopAudioBackend`.
3. Validate `build_linux` and `build_windows` in GitHub Actions and verify real audio playback, seek, volume, and cleanup on Linux and Windows machines before merging.

---

## 6. Accessibility & Semantics Improvements

- **`lib/Ui/miniPlayer.dart`:** Scoped `Semantics(button: true, excludeSemantics: true, label: 'Open player for $title by $artist')` to the artwork+metadata region (preventing double announcements while keeping Play/Pause and Next as distinct sibling controls); wrapped `_artworkPlaceholder()` in `ExcludeSemantics`.
- **`lib/Ui/player_page.dart`:** Added tooltips for feedback menu (`Track feedback options`), Favorite (`Add to Favorites` / `Remove from Favorites`), `Previous`, `Next`, and legacy download states (`Retry Download`, `Download Offline`); added `Semantics` labels for legacy download status (`Saved offline`, `Downloading track`), lyrics preview (`Open full lyrics`), seek slider (`Seek position` + `MM:SS` formatter), and volume slider (`Volume` + percentage formatter); wrapped decorative `_artworkPlaceholder` and `_PlaybackVisualizerBars` in `ExcludeSemantics`.
- **`lib/Ui/search.dart`:** Added tooltips `Clear search`, `Back`, and `Remove $term from recent searches`.
- **`lib/Ui/settings_page.dart`:** Added `Back` tooltip and `Semantics` labels + formatters on Discovery balance (`%`), Default volume (`%`), and Crossfade duration (`X seconds` / `Off`).
- **`lib/Ui/home.dart`:** Added tooltips `Open navigation menu` and `Search songs`.
- **`lib/Ui/downloads_page.dart`:** Added per-track tooltip `More options for <title>` on `PopupMenuButton`.
- **`lib/Lyrics/full_lyrics.dart`:** Added `Back`, `Previous`, `Play`/`Pause`, and `Next` tooltips; `Semantics(button: isSynced, selected: isActive, hint: ...)` on lyric rows; `Seek position` label + `MM:SS` formatter on seek slider; `ExcludeSemantics` on decorative artwork placeholder.

---

## 7. Dependency Audit Results

| Package | Action | Version in `pubspec.lock` | Rationale |
| --- | --- | --- | --- |
| `audio_session` | **Promoted to direct dependency** | `0.2.2` (unchanged) | Now imported directly by `audio_session_coordinator.dart`; pinned to exact resolved version to avoid unrelated upgrades. |
| `flutter_cache_manager` | **Removed from direct dependencies** | `3.4.1` (now transitive) | Confirmed 0 direct references in repo. Still resolved transitively in `pubspec.lock` by existing packages. |
| `just_audio_background` | **Retained** | `0.0.1-beta.17` | Used solely for `MediaItem` re-export across 2 `lib/` and 11 `test/` files; retained in Stage 4B to avoid risking Android media notification assumptions or unnecessary churn across 13 files. Recommended for a dedicated cleanup PR switching imports to `package:audio_service/audio_service.dart`. |

No unrelated packages were upgraded.

---

## 8. Tests & Verification Results

### New tests added
- `test/features/playback/audio_session_coordinator_test.dart` (**8 tests**): capability gating across all 6 targets, no-op on Web/Windows/Linux, pause interruption begin/end resume, already-paused & manual user-intent override, `unknown` interruption & `becomingNoisy` no auto-resume, duck/restore & user-volume override during duck, zero-volume no-op, duplicate-init guard, post-dispose silence, plugin-error tolerance, and `PlayerBloc` end-to-end integration.
- `test/app/stage_4b_accessibility_semantics_test.dart` (**5 tests**): semantics/tooltips/formatter callbacks on `PlayerPage`, `Miniplayer`, `Fulllyx`, `Search`, and `SettingsPage`.

### Verification commands executed
| Check | Command | Result |
| --- | --- | --- |
| Dependency resolution | `/tmp/flutter/bin/flutter pub get` | **Pass** (`audio_session 0.2.2` promoted, `flutter_cache_manager 3.4.1` moved to transitive) |
| Formatting | `/tmp/flutter/bin/dart format --output=none --set-exit-if-changed lib test` | **Pass** (211 files, 0 changed) |
| Static analysis | `/tmp/flutter/bin/flutter analyze --no-pub` | **Pass** (No issues found, 2.1s) |
| Full test suite | `timeout 300 /tmp/flutter/bin/flutter test --no-pub --concurrency=1 --timeout=30s -r compact` | **304/305 passed** initially (all 292 pre-existing tests + 8/8 audio session + 4/5 accessibility passed; 1 assertion in the new `SettingsPage` test failed on merged slider label lookup) |
| Updated accessibility test | `/tmp/flutter/bin/flutter test --no-pub --concurrency=1 --timeout=30s -r expanded test/app/stage_4b_accessibility_semantics_test.dart` | **Pass (5/5)** — combined total **305/305 passing**, 0 regressions |
| Production Web build | `DART_VM_OPTIONS='--old_gen_heap_size=1536' timeout 300 /tmp/flutter/bin/flutter build web --release --no-pub --no-wasm-dry-run --no-source-maps -O1 --dart-define=APP_ENV=production --dart-define=API_BASE_URL=https://boycottsub-api.onrender.com` | **Pass** (`build/web`, 64.3s) |

### Final verification pass (single clean run)
Executed after reviewing `PHASE_4B_IMPLEMENTATION_REPORT.md`, `audio_session_coordinator.dart`, all modified Stage 4B files, both new test files, `pubspec.yaml`, and `pubspec.lock`. No source issues or regressions were found and no additional source edits were required.

| Check | Command | Result |
| --- | --- | --- |
| Formatting | `/tmp/flutter/bin/dart format --output=none --set-exit-if-changed lib test` | **Pass** (211 files, 0 changed, 2.69s) |
| Static analysis | `/tmp/flutter/bin/flutter analyze --no-pub` | **Pass** (No issues found, 1.8s) |
| Full test suite (single run) | `timeout 360 /tmp/flutter/bin/flutter test --no-pub --concurrency=1 --timeout=30s -r compact` | **Pass** (**305 passed, 0 failed, 0 skipped**, 01:40) |
| Production Web build | `DART_VM_OPTIONS='--old_gen_heap_size=1536' timeout 300 /tmp/flutter/bin/flutter build web --release --no-pub --no-wasm-dry-run --no-source-maps -O1 --dart-define=APP_ENV=production --dart-define=API_BASE_URL=https://boycottsub-api.onrender.com` | **Pass** (`build/web`, 63.0s; `main.dart.js` 4.2M, `flutter_bootstrap.js` 14K, `index.html` 3.1K) |

### Git readiness
- **`.git` directory:** **Not present** in this container workspace (`/app/applet`). No Git repository was initialized and no Git status, branch, or commit information was fabricated.
- **Workspace hygiene:** No stray temporary logs or credentials were written in the repository root (verification logs were stored under `/tmp/`).
- **Action required:** Review, commit, and push the Stage 4B files from the connected Git repository (`Ajinkumar-project/boycott-subscription-modern`, baseline `109023c041fe017080bcddb5271926eb31083272`) after approval.

### Native builds (not run locally)
- **Android APK, Windows, Linux, macOS, iOS:** **Blocked locally** (this container has no JDK/Gradle/Android SDK, Windows, Linux GTK, macOS, or iOS toolchains). Must be verified via GitHub Actions CI after commit and push.

---

## 9. Known Limitations & Remaining Blockers

1. **Physical-device audio behavior not yet tested:** Bluetooth disconnect, wired headphone unplug (`becomingNoisy`), incoming calls, navigation ducking, and lock-screen resumption on real Android/iOS devices have only been unit/integration-tested with mocked adapters — physical testing remains required before release.
2. **Windows & Linux playback backend pending:** `just_audio_media_kit` remains deferred; desktop playback on Windows and Linux awaits the dedicated Stage 4B.2 PR with CI `libmpv` setup.
3. **Native CI validation pending:** No `.git` directory exists in this container, so changes have not been committed or pushed to trigger GitHub Actions across all 7 jobs.
4. **Future cleanup candidate:** Replacing `just_audio_background`'s `MediaItem` import with `package:audio_service/audio_service.dart` can be completed cleanly in a small standalone PR.
