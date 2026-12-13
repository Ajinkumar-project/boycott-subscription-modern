# Boycott Sub — Phase 3.5: Playback Engine & Offline-First Player Integration

> **Implementation Baseline:** Built directly on verified Phases 3.1 (Architecture Foundation), 3.2 (Networking Foundation & API Client), 3.3 (Authentication & Session Management), and 3.4 (Backend Integration Contracts & Repository Layer). Existing Auth screens, navigation routes, backend DTO/repository contracts, and `pubspec.yaml` dependencies were preserved unchanged.

---

## 1. Pre-Implementation Audit & Fixes Applied

1. **Single-Player Lifecycle (`BoycottAppScope` + `MyApp` + `ServiceLocator`):**
   - `lib/app/di/injection.dart` now registers a single shared `AudioPlayer`, `AudioPlaybackDriver` (`JustAudioPlaybackDriver`), `BoycottAudioHandler`, `LocalMediaValidator`, `PlaybackSourceResolver`, `PlaybackQueueStorage` (`HivePlaybackQueueStorage`), `PlaybackTelemetryQueueStorage` (`HivePlaybackTelemetryQueueStorage`), `PlaybackTelemetryService`, `LyricsCubit`, and `PlayerBloc`.
   - `MyApp` resolves `AudioPlayer` from `sl<AudioPlayer>()` once in `initState()` (instead of instantiating inside `build`) and listens to `PlayerBloc`/`LyricsCubit` streams in `initState` rather than scheduling side effects during widget `build`.
   - `sl.reset()` cleanly closes `PlayerBloc` and `LyricsCubit`, disposes `BoycottAudioHandler` cleanly, and cancels active stream subscriptions without double-disposal errors.
2. **`Provider.of<T?>` Bug Fixed Across Screens:**
   - Replaced `context.read<PlayerBloc?>()` / `context.read<LyricsCubit?>()` lookups with `_maybeRead<T extends Object>(BuildContext)` in `app.dart`, `Ui/song_list.dart`, `Ui/miniPlayer.dart`, `Ui/player_page.dart`, `Ui/lyric_page.dart`, and `Lyrics/full_lyrics.dart` because `BlocProvider<T>` registers `T` (not nullable `T?`).
3. **UI Bugs Resolved During Migration:**
   - **Ending lyric wrap-around (`lib/Lyrics/lyric_model.dart`):** `_getActiveIndex()` previously fell back to `0` once playback position passed the last lyric timestamp. Now timestamps `>= widget.lyrics.last.timestamp` highlight `widget.lyrics.length - 1`.
   - **Empty queue / `-1` index & zero-duration `Slider`:** `Ui/player_page.dart`, `Ui/lyric_page.dart`, `Lyrics/full_lyrics.dart`, and `Ui/miniPlayer.dart` safely handle idle/empty queues (`currentTrack == null` or `-1` index) without `RangeError` and clamp `Slider` values cleanly when `duration == Duration.zero`.
   - **Duplicate `Timer` / `build()` side effects removed:** Eliminated build-time polling `Timer` instances in `Ui/miniPlayer.dart` and `Ui/player_page.dart` as well as direct `Lyrices.setLyrics()` API calls from UI widgets.
   - **Compact viewport layout safety:** Added `FittedBox(fit: BoxFit.scaleDown)` and `SingleChildScrollView` guards in `Ui/player_page.dart` and `Lyrics/full_lyrics.dart` so compact viewports do not trigger `RenderFlex` overflow.

---

## 2. Architecture & Component Summary

### 2.1 Audio Engine, Queue & Transport (`lib/features/playback/`)
- **`QueueItem` (`models/queue_item.dart`):** Immutable track wrapper supporting `NormalizedSong` and `QueueItem.fromLegacySong(...)`, persisted queue serialization (`toJson`/`fromJson`) that **never persists ephemeral signed `?st=` stream URLs**, and explicit `effectiveStreamUrl` redaction on debug output.
- **`AudioPlaybackDriver` & `JustAudioPlaybackDriver` (`services/audio_playback_driver.dart`):** Abstract playback driver wrapping a single `AudioPlayer` instance, enforcing clamped volume `[0.0, 1.0]`, normalizing `ProcessingState` and driver errors (detecting HTTP 401/403 status patterns cleanly), and translating `MediaItem` metadata for system controls.
- **`BoycottAudioHandler` (`services/boycott_audio_handler.dart`):** `BaseAudioHandler` / `SeekHandler` implementation driving OS lockscreen, notification, and hardware media controls (`play`, `pause`, `stop`, `seek`, `skipToNext`, `skipToPrevious`, `setRepeatMode`, `setShuffleMode`) and broadcasting `PlaybackState` + `MediaItem` updates via `playbackState` and `mediaItem`.
- **`PlayerBloc` (`bloc/player_bloc.dart`, `bloc/player_event.dart`, `bloc/player_state.dart`):**
  - Replaces legacy `ConcatenatingAudioSource` usage with single-track `AudioPlayer.setAudioSource` managed by `PlayerBloc`.
  - Supports queue mutations (`SetQueueRequested`, `AddToQueueRequested`, `PlayNextRequested`, `RemoveFromQueueRequested`, `ReorderQueueRequested`, `ClearQueueRequested`) with Fisher-Yates shuffle order (`shuffleIndices`) and `LoopMode` (`RepeatMode.off`, `RepeatMode.all`, `RepeatMode.one`).
  - Enforces Apple-Music/Spotify-style previous-track behavior (`position > 3s` restarts current track; `<= 3s` jumps to previous).
  - Serializes and discards stale async stream resolutions when users tap rapidly or tap the same loading/playing track twice (`_activeLoadRequestId`).
  - Reloads active remote tracks cleanly on quality change (`ChangeQualityRequested`) while preserving current playback `position` and play/pause state.
  - Persists queue snapshots (`HivePlaybackQueueStorage` in box `boycott_playback_queue`) and restores paused queue state during `bootstrap()` without auto-playing or persisting signed tickets.

### 2.2 Local-First Resolution & Non-Destructive Fallback
- **`LocalMediaValidator` (`services/local_media_validator*.dart`):** Uses conditional imports (`_io.dart` for native `File.existsSync()` / `lengthSync() > 0`; `_stub.dart` for Web Hive/data-URI checks without importing `dart:io`).
- **`PlaybackSourceResolver` (`services/playback_source_resolver.dart`):**
  1. Checks `OfflineMediaStorage` first by `providerId`, validating readability non-destructively (zero network calls when readable).
  2. Falls back cleanly to legacy title lookup (`resolveAudioLocationByTitle`) if readable.
  3. If an offline file is unreadable/empty/corrupted, marks `fellBackFromUnreadableOffline = true` **without deleting the user's file** and resolves remotely via `PlaybackRepository.resolveStream`.
  4. On Web, plays `WebOfflineMediaStorage` `data:audio/...` URIs directly with zero `dart:io` usage.

### 2.3 Signed `?st=` Ticket Preservation & Bounded 401 Recovery
- Remote stream URIs (`?quality=...&st=...`) returned by `PlaybackRepository.resolveStream` are passed verbatim to `AudioPlaybackDriver.setAudioSource(...)` with **no URL mutation, no Bearer header injection, and no ticket logging**.
- **Proactive refresh:** Tracks `streamResolvedAt` and refreshes stale remote tickets near the 900s (`15m`) window (`ticketRefreshThreshold = Duration(minutes: 13)`).
- **Reactive mid-playback 401 recovery:** On HTTP 401 driver errors during load or playback, `PlayerBloc` preserves the exact current `position`, suppresses duplicate skip/error telemetry, re-resolves a fresh `?st=` ticket (bounded by `maxTicketRefreshAttempts = 1`), seeks to the preserved `position`, and resumes playback—**never clearing `AuthCubit`, `AccessTokenStore`, or `AuthCredentialStorage`**. When bounded retries are exhausted, `PlayerBloc` emits `PlaybackStatus.error` with an `AuthenticationFailure` while keeping the user logged in.

### 2.4 Playback Telemetry & Offline FIFO Queue
- **`PlaybackTelemetryService` (`services/playback_telemetry_service.dart`):**
  - Issues unique per-play `session_id` values (`<trackId>_<micros>_<counter>`).
  - Deduplicates `start`, `complete`, and `skip` per `session_id`, tracks cumulative `listenedSeconds`, emits `pause`/`resume`, and throttles `progress` heartbeats (`defaultProgressInterval = Duration(seconds: 15)`).
  - Handles `{"recorded": false, "reason": "privacy_setting"}` silently without UI interruption or requeuing.
  - Enqueues failed network telemetry into `HivePlaybackTelemetryQueueStorage` (box `boycott_telemetry_queue`, capped at 250 entries) and flushes queued entries strictly FIFO before dispatching new live events when connectivity returns.

### 2.5 Lyrics Engine (`lib/features/lyrics/`)
- **`LrcParser` (`utils/lrc_parser.dart`):** Pure-Dart parser supporting `[mm:ss.xx]`, `[mm:ss.xxx]`, `[m:ss]`, multiple timestamps per line, metadata tags (`[ar:]`, `[ti:]`, etc.), and chronological sorting.
- **`LyricsCubit` (`cubit/lyrics_cubit.dart`, `cubit/lyrics_state.dart`):**
  - Checks `OfflineMediaStorage.readLyrics(providerId)` first (zero network call on downloaded tracks with sidecar lyrics).
  - Falls back to `LyricsRepository.getSongLyrics(providerId, cancelToken: ...)`, cancelling previous in-flight requests cleanly on rapid track changes and tolerating `404` / unavailable lyrics with `LyricsStatus.unavailable`.
  - Updates `activeLineIndex` smoothly from `PlayerBloc` `positionStream` (`syncPosition`), distinguishing synced, plain-text fallback, and unavailable states.

---

## 3. File Inventory

### Added Files (`lib/`)
- `lib/features/playback/models/queue_item.dart`
- `lib/features/playback/bloc/player_event.dart`
- `lib/features/playback/bloc/player_state.dart`
- `lib/features/playback/bloc/player_bloc.dart`
- `lib/features/playback/services/audio_playback_driver.dart`
- `lib/features/playback/services/boycott_audio_handler.dart`
- `lib/features/playback/services/local_media_validator.dart`
- `lib/features/playback/services/local_media_validator_io.dart`
- `lib/features/playback/services/local_media_validator_stub.dart`
- `lib/features/playback/services/playback_source_resolver.dart`
- `lib/features/playback/services/playback_queue_storage.dart`
- `lib/features/playback/services/playback_telemetry_service.dart`
- `lib/features/lyrics/utils/lrc_parser.dart`
- `lib/features/lyrics/cubit/lyrics_state.dart`
- `lib/features/lyrics/cubit/lyrics_cubit.dart`

### Modified Files (`lib/`)
- `lib/app/di/injection.dart`
- `lib/app/bootstrap.dart`
- `lib/app/app.dart`
- `lib/Bloc/bloc_model.dart`
- `lib/Lyrics/lyric_model.dart`
- `lib/Lyrics/full_lyrics.dart`
- `lib/Ui/song_list.dart`
- `lib/Ui/miniPlayer.dart`
- `lib/Ui/player_page.dart`
- `lib/Ui/lyric_page.dart`

### Added / Updated Tests (`test/`)
- `test/features/playback/playback_source_resolver_test.dart` (new)
- `test/features/playback/playback_telemetry_service_test.dart` (new)
- `test/features/playback/player_bloc_test.dart` (new)
- `test/features/playback/player_widgets_test.dart` (new)
- `test/features/lyrics/lyrics_cubit_and_parser_test.dart` (new)
- `test/app/di/injection_test.dart` (updated with Phase 3.5 DI & queue restore coverage)
- `test/widget_test.dart` (updated to include `PlayerBloc` & `LyricsCubit` DI/scope checks)

---

## 4. Platform Audio Configuration & Verification Notes

| Platform | Verified in This Environment | Configuration / Status Notes |
|---|---|---|
| **Web (Chrome / Wasm dry run)** | **Compiled (`flutter build web`)** | `LocalMediaValidatorStub` + `WebOfflineMediaStorage` use Hive IndexedDB and `data:` URIs; zero `dart:io` imports on Web (`Wasm dry run succeeded`). |
| **Android** | Verified manifest config; native binary builds run in GitHub Actions CI | `android/app/src/main/AndroidManifest.xml` already declares `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_MEDIA_PLAYBACK`, `WAKE_LOCK`, `INTERNET`, `AudioServiceActivity`, `JustAudioBackgroundService`, `AudioService`, and `MediaButtonReceiver`. |
| **iOS** | Verified config; no-codesign build runs in GitHub Actions CI | `JustAudioPlaybackDriver` maps `MediaItem` artwork/title/artist metadata for `just_audio_background`. Note: `ios/Runner/Info.plist` does not currently declare `UIBackgroundModes -> audio`; add if background lockscreen playback is enabled for App Store iOS builds. |
| **macOS** | Verified entitlements; native build runs in GitHub Actions CI | Both `macos/Runner/DebugProfile.entitlements` and `Release.entitlements` retain `com.apple.security.app-sandbox`. Note: release macOS sandbox builds will require `com.apple.security.network.client` for remote `?st=` streaming if Sandboxed Release is distributed. |
| **Windows & Linux** | Native builds run in GitHub Actions CI | `just_audio` + `just_audio_media_kit` / `audio_service` paths remain intact without `dart:io` violations in shared UI/BLoC code; Android/desktop binary builds are not executed inside this Linux Web/test container. |

---

## 5. Verification Results (Actual Observed Outputs)

- **Formatting check:**
  - `dart format --output=none --set-exit-if-changed lib test` -> **Exit code 0** (`Formatted 127 files (0 changed)`).
- **Static analyzer:**
  - `flutter analyze` -> **Exit code 0** (`No issues found!`).
- **Automated unit & widget tests:**
  - `flutter test` -> **Exit code 0** (**118/118 tests passed** across Phase 3.1, 3.2, 3.3, 3.4, and Phase 3.5 suites, including `playback_source_resolver_test.dart`, `playback_telemetry_service_test.dart`, `player_bloc_test.dart`, `player_widgets_test.dart`, `lyrics_cubit_and_parser_test.dart`, `injection_test.dart`, and `widget_test.dart`).
- **Web production build:**
  - `flutter build web` -> **Exit code 0** (`✓ Built build/web`, Wasm dry run succeeded).
- **Static boundary & security audit (`grep`):**
  - `ConcatenatingAudioSource` in `lib/`: **0 matches**.
  - `dart:io` in `lib/`: restricted exclusively to `_io.dart` files (`network_error_classifier_io.dart`, `offline_media_storage_io.dart`, `local_media_validator_io.dart`).
  - No `print(` logging statements introduced in any Phase 3.5 or migrated file, and signed `?st=` query tokens / bearer tokens are redacted from diagnostic strings.
