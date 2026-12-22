# Phase 3.13 — Android Bug Fixes & Public Media Export Implementation

**Status:** Code complete locally (re-applied after container restart); awaiting `flutter pub get` lockfile refresh, push to `main`, CI rebuild, and physical-device validation  
**Scope:** Android Phase 3.13 fixes (highest priority). **Phase 4 has NOT been started.**  
**Baseline Remote Commit:** `7a6dc31376469f360ba8399284c83f6faf381e0b`  
**Confirmed Backend:** `https://boycottsub-api.onrender.com` (no trailing `/api/`)  
**Preserved Validation Doc:** `PHASE_3_13_ANDROID_DEVICE_VALIDATION.md` (untouched, 94 lines)

---

## 1. Root Causes Identified & Fixed

### A. Play/Pause Button Desync (`just_audio` 0.10.5 blocking `play()`)
- **Root cause:** In `just_audio` 0.10.5, `AudioPlayer.play()` awaits `playCompleter.future`, which does not complete until playback pauses, stops, finishes, or errors. Previously, `JustAudioPlaybackDriver.play()` awaited `_player.play()`, blocking `BoycottAudioHandler.loadTrack()` and `PlayerBloc._loadAndPlayIndex()` for the entire duration of the song and preventing clean play/pause state transitions.
- **Fix:**
  - `lib/features/playback/services/audio_playback_driver.dart`: `JustAudioPlaybackDriver.play()` dispatches `_player.play()` without awaiting the full-track completer and forwards async errors via `unawaited(playFuture.catchError(_forwardError))`.
  - `lib/features/playback/bloc/player_bloc.dart`: Added `_pauseRequestedDuringLoad` guard so pressing Pause while a track is resolving or loading prevents delayed auto-play once buffering completes.
  - `lib/features/playback/services/boycott_audio_handler.dart`: Added `bool Function()? shouldAutoPlay` guard in `loadTrack()`.
  - `lib/Ui/miniPlayer.dart` & `lib/Ui/player_page.dart`: Render buffering spinner (`CircularProgressIndicator`) and `'Loading...'` feedback during `loading`/`buffering` states while keeping the play/pause control synchronized with live `PlayerState` (using qualified `playback.PlaybackStatus`).

### B. Previous Song Continuing to Play While Skipping & Buffering
- **Root cause:** `PlayerBloc._loadAndPlayIndex()` previously awaited `_sourceResolver.resolve(...)` before calling `_audioHandler.loadTrack(...)` (where `_driver.stop()` occurred). On slow networks or track skips, the previous song kept playing until the new stream URL resolved and began loading.
- **Fix:**
  - `lib/features/playback/services/boycott_audio_handler.dart`: Added `haltForTrackChange()` to immediately stop/halt current playback.
  - `lib/features/playback/bloc/player_bloc.dart`: Calls `await _audioHandler.haltForTrackChange()` immediately *before* `_sourceResolver.resolve(...)`, forwards buffering state snapshots during resolution, resets `_resolvingProviderId = null` when superseded by a newer skip request, and unbinds media bridge callbacks on `close()`.

### C. Android Media Notification Customization (Prev / Play-Pause / Next)
- **Root cause:** `just_audio_background` derives `hasPrevious`/`hasNext` from `AudioPlayer`'s single-item playlist, causing missing or disabled Previous/Next controls in the notification shade and lock screen.
- **Fix:**
  - Added `audio_service: ^0.18.18` as a direct dependency in `pubspec.yaml`.
  - Created `lib/features/playback/services/playback_media_bridge.dart` (`PlaybackMediaBridge`, `PlaybackMediaCallbacks`, `NoOpPlaybackMediaBridge`) to decouple `PlayerBloc` from `dart:io` and `audio_service` on Web/tests.
  - Created `lib/features/playback/services/boycott_media_audio_handler.dart` (`BoycottMediaAudioHandler extends BaseAudioHandler with SeekHandler`) implementing queue-aware `playbackState`, `queue`, and `mediaItem` mirroring from `PlayerBloc` with:
    - Compact action indices `androidCompactActionIndices: [0, 1, 2]` (Previous, Play/Pause, Next) plus Stop in expanded notification.
    - Rich metadata defaults (`Unknown Artist` / `Boycott Sub` album fallback, live duration).
    - Remote album artwork URI when valid HTTP(S), with cached fallback app logo (`assets/icon/app logo.jpg` copied to temporary cache as `boycott_sub_logo_art.jpg`) when artwork is missing or non-HTTP(S).
    - Preserved `SeekHandler` and system media actions (`seek`, `seekForward`, `seekBackward`, `play`, `pause`, `playPause`, `stop`, `skipToNext`, `skipToPrevious`).
  - Updated `lib/app/platform_bootstrap_io.dart` to initialize `AudioService.init<BoycottMediaAudioHandler>` while preserving the existing notification channel and icon:
    - Channel ID: `com.example.boycott_subscription.channel.audio`
    - Channel Name: `Boycott Sub Playback`
    - Channel Description: `Media playback controls for Boycott Sub`
    - Icon: `mipmap/ic_launcher`
    - `androidNotificationOngoing: true`, `androidStopForegroundOnPause: true`
  - Updated `lib/app/platform_bootstrap_stub.dart` to expose `activeMediaBridge => const NoOpPlaybackMediaBridge()`.
  - Updated `lib/app/di/injection.dart` to pass `activeMediaBridge` into `PlayerBloc`.
  - Updated `android/app/src/main/kotlin/com/example/boycott_subscription/MainActivity.kt` to extend `AudioServiceActivity()` and updated `android/app/src/main/AndroidManifest.xml` launcher `<activity android:name=".MainActivity">` so `audio_service` and custom MethodChannels share the primary `FlutterEngine`.
  - Note: Line 16 of `android/app/src/main/AndroidManifest.xml` still contains the legacy comment `(used by just_audio_background)` above `com.ryanheise.audioservice.AudioService`; the service component itself is the correct `audio_service` class.

### D. Android Public Audio & Matching `.lrc` Sidecar Export (`Music/Boycott Sub/`)
- **Why `media_store_plus` was not used for copying:**
  1. `media_store_plus-0.1.3` deletes `tempFilePath` after saving, which would destroy Boycott Sub's app-private offline file under `<app_support>/offline_media/`.
  2. `DirType.audio` rejects non-audio `.lrc` MIME types on Android 11+.
  *(Note: `MediaStore.ensureInitialized()` and `MediaStore.appFolder = 'Boycott Sub'` remain initialized in `platform_bootstrap_io.dart`.)*
- **Fix:**
  - Created `lib/core/storage/public_media_exporter.dart`, `public_media_exporter_factory.dart`, `public_media_exporter_stub.dart`, and `public_media_exporter_io.dart` (`AndroidPublicMediaExporter`).
  - Implemented native scoped-storage MethodChannel `boycott_sub/public_media_export` (`exportTrack`) in `MainActivity.kt`:
    - **Zero broad storage permissions** (`READ_EXTERNAL_STORAGE`, `WRITE_EXTERNAL_STORAGE`, `MANAGE_EXTERNAL_STORAGE` are absent from `AndroidManifest.xml` — verified).
    - Keeps app-private `<app_support>/offline_media/` files untouched; exports a copy on a background single-thread `Executor`.
    - **Audio (API 29+):** Writes via `MediaStore.Audio.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)` with `RELATIVE_PATH = "Music/Boycott Sub/"`, `IS_MUSIC = 1`, `IS_PENDING` publish-then-commit (deleting pending row on failure), and real container extension preserved dynamically (`m4a`/`mp3`/`flac`/`ogg`/`opus`/`wav`/`webm` + accurate MIME type).
    - **Duplicate prevention:** Checks previously saved `content://` URI existence first, then queries `MediaStore` by `DISPLAY_NAME` + `RELATIVE_PATH` before inserting (prevents `(1)` duplicates).
    - **API < 29 fallback:** Copies to `Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_MUSIC)/Boycott Sub` and invokes `MediaScannerConnection.scanFile`.
    - **Matching `.lrc` sidecar:** Uses the exact same sanitized base filename with `.lrc` extension, preserving original lyrics and timestamps. Attempts `MediaStore.Files` in `Music/Boycott Sub/` first (MIME `application/octet-stream`); on strict Android 11+ OEM builds that reject non-audio files in `Music/`, falls back to `MediaStore.Downloads` at `Download/Boycott Sub` and returns a `lyricsWarning`. Missing/empty lyrics are handled gracefully without failing the audio export.
    - **Important clarification:** `.lrc` lyrics are exported as a **matching sidecar file**, NOT embedded inside audio container metadata.
    - **Error mapping:** Maps `INSUFFICIENT_STORAGE` (including `ENOSPC`/disk full), `PERMISSION_DENIED` (`SecurityException`), `SOURCE_NOT_FOUND`, and generic `EXPORT_IO_ERROR`/`EXPORT_FAILED` to typed `AppFailure` instances.
  - Updated `lib/core/storage/offline_media_storage.dart` and `offline_media_storage_io.dart` with optional export metadata fields (`exportedAudioUri`, `exportedLyricsUri`, `exportedFilename`, `exportedLyricsRelativePath`, `isExportedToPublicStorage`) and `updateExportMetadata(...)`.
  - Updated `lib/features/downloads/cubit/downloads_state.dart`, `downloads_cubit.dart`, and `lib/Ui/downloads_page.dart` with:
    - AppBar button (`Export All to Music/Boycott Sub`) and per-track export/verify menu action.
    - `'Exported'` subtitle badge shown only after public export succeeds.
    - SnackBar reporting audio/lyrics export outcome and any OEM fallback warning.
    - Existing download cancel, retry, recovery, and offline playback flows preserved.

---

## 2. Files Added & Modified

**New files (7, including Web config):**
- `lib/features/playback/services/playback_media_bridge.dart`
- `lib/features/playback/services/boycott_media_audio_handler.dart`
- `lib/core/storage/public_media_exporter.dart`
- `lib/core/storage/public_media_exporter_io.dart`
- `lib/core/storage/public_media_exporter_stub.dart`
- `lib/core/storage/public_media_exporter_factory.dart`
- `vercel.json` (Web deployment config — see `FLUTTER_WEB_PREVIEW_IMPLEMENTATION.md`)

**Modified files (13 Android/shared + 2 Web):**
- `pubspec.yaml` (direct `audio_service: ^0.18.18`)
- `lib/features/playback/services/audio_playback_driver.dart`
- `lib/features/playback/services/boycott_audio_handler.dart`
- `lib/features/playback/bloc/player_bloc.dart`
- `lib/app/platform_bootstrap_io.dart`
- `lib/app/platform_bootstrap_stub.dart`
- `lib/app/di/injection.dart`
- `lib/core/storage/offline_media_storage.dart`
- `lib/core/storage/offline_media_storage_io.dart`
- `lib/features/downloads/cubit/downloads_state.dart`
- `lib/features/downloads/cubit/downloads_cubit.dart`
- `lib/Ui/downloads_page.dart`
- `lib/Ui/miniPlayer.dart`
- `lib/Ui/player_page.dart`
- `android/app/src/main/kotlin/com/example/boycott_subscription/MainActivity.kt`
- `android/app/src/main/AndroidManifest.xml`
- `web/index.html`, `web/manifest.json` (Web branding — see `FLUTTER_WEB_PREVIEW_IMPLEMENTATION.md`)

**Test files created/updated (3):**
- `test/features/playback/phase_3_13_fixes_test.dart`
- `test/core/platform/android_runtime_hardening_test.dart`
- `test/features/recommendations_smart_queue_analytics_widgets_test.dart`

---

## 3. Verification Status

### Pre-rollback Flutter 3.50.2 run (identical source code)
- `dart format --output=none --set-exit-if-changed lib test`: **204 files (0 changed)**
- `flutter analyze --no-pub`: **No issues found**
- Full test suite: **253/253 passed** (252/253 on full run + 4/4 after fixing `test/features/recommendations_smart_queue_analytics_widgets_test.dart`, whose pre-existing `_StubPlaybackRepo` lacked `resolveStreamUri` and `_StubDriver` emitted no snapshots; also replaced `pumpAndSettle()` with bounded `tester.pump(...)` because `_PlaybackVisualizerBars` animates continuously while `isPlaying == true`).

### Post-restart container checks (current disk state)
- A subsequent `flutter build web --release` attempt hit `RPC::DEADLINE_EXCEEDED` on this 4.0 GiB RAM / 0 swap container, restarting the container and wiping `/tmp/flutter`.
- All new, modified, and test files listed above were **re-applied verbatim** and confirmed present on disk.
- Static checks passed on disk:
  - Broad storage permissions (`READ_EXTERNAL_STORAGE`, `WRITE_EXTERNAL_STORAGE`, `MANAGE_EXTERNAL_STORAGE`) confirmed **absent** from `android/app/src/main/AndroidManifest.xml`.
  - Key symbols (`haltForTrackChange`, `_pauseRequestedDuringLoad`, `shouldAutoPlay`, `unawaited(playFuture.catchError(_forwardError))`, `unbindCallbacks`) confirmed present in `lib/features/playback/`.
  - `boycott_sub/public_media_export` MethodChannel and `AudioServiceActivity` confirmed in `MainActivity.kt`.
  - `PHASE_3_13_ANDROID_DEVICE_VALIDATION.md` confirmed intact (94 lines).
  - `.github/workflows/flutter-ci.yml` confirmed untouched (preserves `gradle/actions/setup-gradle@v4`, Maven retry, `sha256sum`, `boycott-sub-android-debug-apk` artifact upload, and production `--dart-define` values).
- **Fresh Flutter 3.50.2 post-restart verification:**
  - `pubspec.lock`: `audio_service` `0.18.18` updated to `dependency: "direct main"`.
  - Fixed a nullable promotion analyzer error in `lib/core/storage/public_media_exporter_io.dart` (`final tempLyricsPath = isTempLyricsFile ? lyricsPath : null;`) and formatted the file cleanly.
  - `flutter analyze --no-pub`: **No issues found!**
  - Focused suite (`test/features/playback/phase_3_13_fixes_test.dart`, `test/core/platform/android_runtime_hardening_test.dart`): **14/14 passed**.

---

## 4. Android APK Build & Artifact Status

- **Local APK build:** Not possible in this container (no Android SDK, Java 17, or `adb` installed).
- **Git push:** Not performed (`GITHUB_TOKEN` / `GH_TOKEN` are unset, and `/app/applet` has no `.git` directory).
- **Latest CI APK artifact:** GitHub Actions Run #22 (`7a6dc31`, `https://github.com/Ajinkumar-project/boycott-subscription-modern/actions/runs/50516722370`, artifact `boycott-sub-android-debug-apk`, 96,393,454 bytes) **predates these Phase 3.13 fixes**. A new push to `main` and CI rebuild are required to test the updated APK on a physical Android device.

---

## 5. Required Physical-Device Testing Checklist (After CI Rebuild)

1. Play/pause rapidly while streaming, buffering, and paused; verify UI icon, `Miniplayer`, `PlayerPage`, and Android notification stay synchronized.
2. Skip Next/Previous rapidly on slow/normal networks; verify the previous song stops immediately before the next stream resolves and no stale track starts playing after pause.
3. Verify lock-screen and notification shade show Previous / Play-Pause / Next in compact view (`[0, 1, 2]`), Stop in expanded view, track metadata, album artwork, and fallback Boycott Sub logo when artwork is missing.
4. Test background playback, audio focus (incoming call/other app), headset/Bluetooth media buttons, and swipe-to-dismiss behavior.
5. Download a track offline, confirm app-private playback works offline, then trigger single and "Export All" export to `Music/Boycott Sub/`:
   - Confirm file appears in system Music/File Manager apps with original container extension (e.g., `.m4a`/`.mp3`/`.flac`/`.ogg`).
   - Confirm matching `.lrc` sidecar exists in `Music/Boycott Sub/` (or `Download/Boycott Sub/` with warning on strict OEM Android 11+ builds) with original timestamps.
   - Re-run export on an already-exported track and confirm no `(1)` duplicate is created.
   - Delete or export a track without lyrics and confirm audio export still succeeds cleanly.
   - Verify app-private offline copy still plays if the public exported file is deleted.

---

## 6. Stage 2, Step 1 — Android CI Kotlin Null-Safety Fix (`MainActivity.kt`)

- **Reported CI failure:** GitHub Actions run `51103598284` (commit `fd2d3167565438caf133447484b4a21e96847a89`) failed Kotlin compilation in `android/app/src/main/kotlin/com/example/boycott_subscription/MainActivity.kt` at lines `52`, `56`, and `57` with: *"Only safe (`?.`) or non-null asserted (`!!.`) calls are allowed on nullable `String?` receivers."*
- **Root cause:** `call.argument<String>(...)?.trim()` returns `String?`, and `.ifEmpty { ... }` requires a non-null `String` receiver.
- **Exact fix applied (`handleExportTrack()` in `MainActivity.kt`):**
  - Line 52 (`audioMimeType`): `call.argument<String>("audioMimeType")?.trim().takeUnless { it.isNullOrEmpty() } ?: "audio/mp4"`
  - Line 56 (`folderName`): `call.argument<String>("folderName")?.trim().takeUnless { it.isNullOrEmpty() } ?: DEFAULT_FOLDER`
  - Line 57 (`relativePath`): `call.argument<String>("relativePath")?.trim().takeUnless { it.isNullOrEmpty() } ?: "Music/$folderName"`
- **Full `handleExportTrack()` & `MainActivity.kt` audit:**
  - Confirmed lines 50–51 & 53–55 use `.trim().orEmpty()` (null-safe).
  - Confirmed lines 58–62 (`existingAudioUri`, `sourceLyricsPath`, `lyricsFilename`, `existingLyricsUri`, `existingLyricsRelativePath`) are safely checked with `!isNullOrEmpty()` or `?:` at every call site (`lines 95, 180, 296, 303`).
  - Confirmed `ensureTrailingSlash()` (`path: String`) and `isOutOfSpace()` (`error.message?.lowercase().orEmpty()`) have no nullable-receiver hazards.
  - Confirmed zero remaining `.ifEmpty` / `.ifBlank` calls in `MainActivity.kt` and no other `.kt` source files in `android/`.
  - Preserved `AudioServiceActivity`, `boycott_sub/public_media_export`, scoped-storage `Music/Boycott Sub/` export, original container extension/MIME type handling, duplicate prevention, matching `.lrc` sidecar export (with `Download/Boycott Sub/` OEM fallback), zero broad storage permissions (`READ_EXTERNAL_STORAGE`, `WRITE_EXTERNAL_STORAGE`, `MANAGE_EXTERNAL_STORAGE` confirmed absent), backend URLs, auth, Web proxy config, `.github/workflows/flutter-ci.yml`, and `PHASE_3_13_WEB_COMPLETION_AND_VERIFICATION.md`.

### Verification Results (Stage 2, Step 1)
- **Kotlin/Gradle Android compilation & APK build:** **Not run locally** — `java`, `javac`, `gradle`, `kotlinc`, and Android SDK are not installed in this container. No APK was generated here; a CI run after pushing to `main` is required to confirm Kotlin compilation and APK generation.
- **Broad storage permissions check (`AndroidManifest.xml`):** **PASS** — none found.
- **Dart formatting (`dart format --output=none --set-exit-if-changed lib test`):** **PASS** — 205 files (0 changed).
- **Static analysis (`flutter analyze --no-pub`):** **PASS** — `No issues found!` (19.3s).
- **Focused Android runtime & export tests (`test/core/platform/android_runtime_hardening_test.dart`, `test/features/playback/phase_3_13_fixes_test.dart`):** **PASS** — 14/14 passed.
- **Full Flutter test suite (`flutter test --no-pub --concurrency=1 --timeout=30s -r compact`):** **PASS** — 276/276 passed (02:48).
- **Git status:** **Not committed or pushed** — no `.git` directory or GitHub credentials exist in this workspace.
