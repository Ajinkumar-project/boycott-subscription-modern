# Phase 3.12 — Android Runtime & Device Integration

**Repository:** `Ajinkumar-project/boycott-subscription-modern`  
**Scope:** Android-only runtime audit, minimal hardening fixes, focused unit tests, and verification (Phase 4 not started; no unrelated platform edits; no commits or pushes performed).  
**Pinned Toolchain:** Flutter `3.50.2`, Dart `3.14.2`, AGP `9.3.1`, Gradle `9.5.0`, Kotlin Gradle Plugin `2.4.20`.

---

## 1. Initial Audit Findings

| Feature | Existing Implementation | Identified Problem or Missing Behavior | Required Change | Relevant Files |
| --- | --- | --- | --- | --- |
| Foreground playback service | `com.ryanheise.audioservice.AudioService` with `foregroundServiceType="mediaPlayback"` and `AudioServiceActivity` launcher, plus a duplicate `com.ryanheise.just_audio_background.JustAudioBackgroundService` declaration | `just_audio_background: 0.0.1-beta.17` ships no `android/` directory; `JustAudioBackgroundService` is a phantom class that does not exist | Remove the phantom service declaration while preserving `AudioService`, `MediaButtonReceiver`, and `AudioServiceActivity` | `android/app/src/main/AndroidManifest.xml` |
| Android 13+ notification permission | Declared `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_MEDIA_PLAYBACK`, `INTERNET`, and `WAKE_LOCK` | Missing `android.permission.POST_NOTIFICATIONS` required for visible media notifications on Android 13+ (`targetSdk = 36`) | Add `<uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>` | `android/app/src/main/AndroidManifest.xml` |
| Backup & Keystore hygiene | `<application>` had no `android:allowBackup` attribute | Android Auto Backup could restore encrypted `flutter_secure_storage` preferences without the original Android Keystore master key and expose cached Hive boxes | Set `android:allowBackup="false"` on `<application>` | `android/app/src/main/AndroidManifest.xml` |
| Network cleartext policy | `usesCleartextTraffic="false"` in main manifest; debug manifest overrides to `"true"` with `tools:replace` | No issue; production and staging `AppConfig` also enforce `https://` and reject loopback URLs | Keep unchanged and lock down with manifest contract test | `android/app/src/main/AndroidManifest.xml`, `android/app/src/debug/AndroidManifest.xml`, `lib/core/config/app_config.dart` |
| Media notification channel & bootstrap idempotency | `JustAudioBackground.init(...)` called unconditionally with demo ID `com.ryanheise.bg_demo.channel.audio` and no description/icon/explicit stop-on-pause flag | Sample/demo channel ID leaked into production builds; missing explicit notification icon and `androidStopForegroundOnPause: true` (required alongside `androidNotificationOngoing: true`); repeated startup calls could re-initialize plugins | Export app-owned channel constants (`com.example.boycott_subscription.channel.audio`), pass `androidNotificationIcon: 'mipmap/ic_launcher'`, `androidNotificationOngoing: true`, and `androidStopForegroundOnPause: true`, and guard `MediaStore` and `JustAudioBackground` init with boolean idempotency flags | `lib/app/platform_bootstrap_io.dart` |
| External pause/stop handling (headset unplug, call focus loss, notification Pause/Stop) | `PlayerBloc._onDriverSnapshotReceived` called `_telemetryService.onPaused(state.position)` only when `snap.processingState == DriverProcessingState.ready` | External stop events producing `DriverProcessingState.idle` (e.g., notification Stop or permanent focus loss) skipped pause telemetry, and neither external pause nor stop persisted the queue snapshot | Handle both `ready` and `idle` transitions from playing to not-playing and call `unawaited(_persistQueueSnapshot())` alongside `_telemetryService.onPaused(state.position)` | `lib/features/playback/bloc/player_bloc.dart` |
| Audio session & interruption handling | `JustAudioPlaybackDriver` wraps a single `just_audio: 0.10.5` `AudioPlayer` (defaults: `handleInterruptions: true`, `androidApplyAudioAttributes: true`, `handleAudioSessionActivation: true`) | `audio_session` is transitive via `just_audio`, not a direct dependency | Keep existing `just_audio` defaults without introducing an extra direct dependency; document explicit `AudioSessionConfiguration.music()` tuning as a physical-device follow-up if needed | `lib/features/playback/services/audio_playback_driver.dart` |
| Notification/lock-screen queue skip controls | `BoycottAudioHandler.loadTrack` passes a single `AudioSource.uri(...)` into `just_audio` while queue state lives in `PlayerBloc` | `just_audio_background`'s internal `_PlayerAudioHandler` sees `hasNext`/`hasPrevious` as `false`; Play/Pause/Stop/Seek work, while Skip Next/Previous require a queue-aware `BaseAudioHandler` | Documented as an architectural limitation rather than rewriting the playback stack inside Phase 3.12 | `lib/features/playback/services/boycott_audio_handler.dart` |
| Offline storage & Downloads export | App-private `<app_support>/offline_media/` with atomic `.part` staging, orphan cleanup on startup, read-only legacy `/storage/emulated/0/Download/Boycott Music` probe, TagLib 2.3 tagging, and `MediaStore` (`DirType.download`) export | No broad legacy storage permissions required or declared on Android 10–16 (API 29–36) | Keep unchanged; add manifest regression checks ensuring `READ_EXTERNAL_STORAGE`, `WRITE_EXTERNAL_STORAGE`, and `MANAGE_EXTERNAL_STORAGE` remain absent | `lib/core/storage/offline_media_storage_io.dart`, `lib/Downloads/song_pipeline_service_io.dart` |
| Auth credential persistence | `SecureNativeAuthCredentialStorage` uses `flutter_secure_storage: ^11.2.0` with `AndroidOptions()` defaults (`RSA_ECB_OAEPwithSHA_256andMGF1Padding` + `AES_GCM_NoPadding`, API 23+, compatible with `minSdk = 24`) | Combined with `android:allowBackup="false"`, Keystore-backed refresh credentials stay local to the device | No code change needed beyond `allowBackup="false"` | `lib/core/storage/auth_credential_storage_io.dart` |
| Build & signing configuration | `android/app/build.gradle.kts` uses `extensions.configure<ApplicationExtension>`, explicit `java.util.Properties`, fail-fast validation when `android/key.properties` is incomplete/missing `storeFile`, and debug signing fallback when absent | No secrets committed; `android/.gitignore` ignores `key.properties`, `*.keystore`, `*.jks` | Keep unchanged | `android/app/build.gradle.kts`, `android/.gitignore` |
| Redacted logging | `RedactingLogInterceptor` and `JustAudioPlaybackDriver` sanitize URIs, headers, payloads, and signed `?st=` tickets | None identified | Keep unchanged | `lib/core/network/redacting_log_interceptor.dart`, `lib/features/playback/services/audio_playback_driver.dart` |

---

## 2. Exact Changes and Files Modified

### Modified files
1. **`android/app/src/main/AndroidManifest.xml`**
   - Added `<uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>`.
   - Added `android:allowBackup="false"` on `<application>`.
   - Removed the non-existent `<service android:name="com.ryanheise.just_audio_background.JustAudioBackgroundService" .../>`.
2. **`lib/app/platform_bootstrap_io.dart`**
   - Exported `kAndroidNotificationChannelId` (`'com.example.boycott_subscription.channel.audio'`), `kAndroidNotificationChannelName` (`'Boycott Sub Playback'`), and `kAndroidNotificationChannelDescription` (`'Media playback controls for Boycott Sub'`).
   - Added `_mediaStoreInitialized` and `_backgroundAudioInitialized` idempotency guards.
   - Passed `androidNotificationIcon: 'mipmap/ic_launcher'`, `androidNotificationOngoing: true`, and `androidStopForegroundOnPause: true` to `JustAudioBackground.init(...)`.
3. **`lib/features/playback/bloc/player_bloc.dart`** (lines 1038–1044)
   - Expanded external playing → not-playing handling in `_onDriverSnapshotReceived` from `ready`-only to `(DriverProcessingState.ready || DriverProcessingState.idle)`.
   - Added `unawaited(_persistQueueSnapshot());` on external pause/stop so the resume position is saved even when playback is halted outside the UI.

### Added files
4. **`test/core/platform/android_runtime_hardening_test.dart`**
   - Added 6 focused unit tests verifying Android manifest contracts, notification channel constants, `MediaItem` sanitization, and external pause/stop telemetry + queue persistence.
5. **`PHASE_3_12_ANDROID_RUNTIME_IMPLEMENTATION.md`**
   - This report.

---

## 3. Android Permissions and Service Configuration

- **Declared permissions (`android/app/src/main/AndroidManifest.xml`):**
  - `android.permission.INTERNET`
  - `android.permission.WAKE_LOCK`
  - `android.permission.FOREGROUND_SERVICE`
  - `android.permission.FOREGROUND_SERVICE_MEDIA_PLAYBACK`
  - `android.permission.POST_NOTIFICATIONS`
- **Intentionally absent permissions:** `READ_EXTERNAL_STORAGE`, `WRITE_EXTERNAL_STORAGE`, and `MANAGE_EXTERNAL_STORAGE` (scoped storage and `MediaStore` cover Android 10–16 without broad file access).
- **Foreground service & media button wiring:**
  - `com.ryanheise.audioservice.AudioService` with `android:foregroundServiceType="mediaPlayback"` and `android.media.browse.MediaBrowserService` intent filter.
  - `com.ryanheise.audioservice.MediaButtonReceiver` with `android.intent.action.MEDIA_BUTTON` intent filter.
  - `com.ryanheise.audioservice.AudioServiceActivity` as the launcher activity (`launchMode="singleTop"`, `flutterEmbedding=2`).
  - Phantom `JustAudioBackgroundService` removed.
- **Security flags:**
  - `android:allowBackup="false"` on `<application>` in main manifest.
  - `android:usesCleartextTraffic="false"` in main manifest.
  - `android:usesCleartextTraffic="true"` with `tools:replace="android:usesCleartextTraffic"` scoped strictly to `android/app/src/debug/AndroidManifest.xml`.

---

## 4. Playback and Notification Behavior

- **Notification channel:** Configured via `kAndroidNotificationChannelId = 'com.example.boycott_subscription.channel.audio'` with user-facing name `'Boycott Sub Playback'`, description `'Media playback controls for Boycott Sub'`, icon `'mipmap/ic_launcher'`, `androidNotificationOngoing: true`, and `androidStopForegroundOnPause: true` (matching `audio_service` guidance).
- **Startup idempotency:** `_mediaStoreInitialized` and `_backgroundAudioInitialized` prevent duplicate native initialization if `initializeNativePlatformServices` is called more than once.
- **Metadata & privacy:** `BoycottAudioHandler.buildMediaItem` keeps `id`, `title`, `artist`, `album`, `duration`, and `http`/`https` `artUri`. Local `file://` artwork URIs are excluded (`null`) to prevent broken/stale notification artwork, and signed `?st=` stream URLs are never placed in `MediaItem` fields or `extras`.
- **External pause/stop resilience:** When the driver transitions from playing to not-playing in either `DriverProcessingState.ready` (pause) or `DriverProcessingState.idle` (stop/permanent focus loss), `PlayerBloc` transitions cleanly to `PlaybackStatus.paused` (keeping the queue intact), calls `_telemetryService.onPaused(state.position)`, and persists the queue snapshot via `_persistQueueSnapshot()`.
- **Known limitation (single-source queue controls):** Because `BoycottAudioHandler.loadTrack` loads a single `AudioSource.uri(...)` into `just_audio` while queue navigation lives in `PlayerBloc`, `just_audio_background`'s internal `hasNext`/`hasPrevious` values remain `false`. Notification/lock-screen **Play, Pause, Stop, and Seek** are supported, whereas **Skip Next / Previous** notification and Bluetooth buttons require a custom `BaseAudioHandler` (or `ConcatenatingAudioSource`) in a follow-up task.

---

## 5. Authentication and Storage Findings

- **Refresh credential security:** `SecureNativeAuthCredentialStorage` uses `flutter_secure_storage: ^11.2.0` with `AndroidOptions()` (Android Keystore defaults compatible with `minSdk = 24`). Adding `android:allowBackup="false"` prevents Auto Backup from restoring orphaned encrypted blobs onto a device without the matching Keystore key.
- **Offline media storage:** Stored under app-private `<app_support>/offline_media/` using atomic `.part` staging and startup orphan cleanup (`cleanupOrphanedStagingFiles()`). Legacy `/storage/emulated/0/Download/Boycott Music` lookups are read-only and wrapped in `try/catch`. Exports write via `MediaStore` (`DirType.download`, app folder `'Boycott Music'`).
- **Queue persistence:** `HivePlaybackQueueStorage` persists queue metadata, index, resume position, repeat/shuffle mode, and preferred quality without storing signed `?st=` URLs, access tokens, or refresh cookies.
- **Transport & logging:** Production and staging `AppConfig` require `https://` and disallow loopback URLs; `RedactingLogInterceptor` and `JustAudioPlaybackDriver` sanitize sensitive headers, payloads, and signed stream tickets.
- **Signing safety:** `android/app/build.gradle.kts` validates `storeFile`, `storePassword`, `keyAlias`, and `keyPassword` when `android/key.properties` is present, falls back to debug keys when absent, and commits no keystore or secrets.

---

## 6. Tests Added

File: `test/core/platform/android_runtime_hardening_test.dart` (6 tests, all passing):

1. `main manifest declares required services, permissions, and hardening` — verifies required permissions, `allowBackup="false"`, `usesCleartextTraffic="false"`, `AudioService`, `MediaButtonReceiver`, `AudioServiceActivity`, and absence of `JustAudioBackgroundService` and broad legacy storage permissions.
2. `debug manifest enables cleartext traffic with explicit tools override` — verifies debug-only `usesCleartextTraffic="true"` and `tools:replace="android:usesCleartextTraffic"`.
3. `notification channel uses app-owned identifiers` — verifies `kAndroidNotificationChannelId` matches the app namespace and does not contain `bg_demo`, plus non-empty name and description.
4. `buildMediaItem keeps HTTPS artwork and excludes local paths and signed URLs` — verifies metadata mapping, `https://` artwork retention, `file://` artwork rejection, and absence of signed `?st=` tokens.
5. `external pause (ready, playing=false) flushes telemetry and persists snapshot` — verifies pause telemetry event with exact position (`42s`), queue snapshot persistence, and `PlaybackStatus.paused`.
6. `external stop (idle, playing=false) flushes telemetry and persists snapshot` — verifies pause telemetry event with exact position (`67s`), queue snapshot persistence, retained queue, and `PlaybackStatus.paused`.

---

## 7. Verification Commands and Actual Results

| Command | Exit Code | Actual Result |
| --- | --- | --- |
| `timeout 180 /tmp/flutter/bin/flutter pub get --enforce-lockfile --no-example` | `0` | `Got dependencies!` (`pubspec.lock` respected, 0 changes) |
| `timeout 120 /tmp/flutter/bin/dart format --output=none --set-exit-if-changed lib test` (initial) | `1` | `Changed test/core/platform/android_runtime_hardening_test.dart` (`197 files, 1 changed`) |
| `/tmp/flutter/bin/dart format test/core/platform/android_runtime_hardening_test.dart` | `0` | `Formatted 1 file (1 changed) in 0.02 seconds.` |
| `timeout 120 /tmp/flutter/bin/dart format --output=none --set-exit-if-changed lib test` (re-check) | `0` | `Formatted 197 files (0 changed) in 2.32 seconds.` |
| `timeout 180 /tmp/flutter/bin/flutter analyze --no-pub` | `0` | `No issues found! (ran in 2.6s)` |
| `timeout 360 /tmp/flutter/bin/flutter test --no-pub --concurrency=1` | `0` | `01:35 +245: All tests passed!` (239 existing + 6 new Phase 3.12 tests) |
| `timeout 120 /tmp/flutter/bin/flutter build apk --debug --no-pub` | `1` | `[!] No Android SDK found. Try setting the ANDROID_HOME environment variable.` |

Release APK/AAB build checks were **not** run locally because neither the Android SDK nor JDK 17 is installed in this container.

---

## 8. Remaining Limitations

- **Local build environment:** No Android SDK (`ANDROID_HOME`) or JDK 17 is available in this container; container memory is capped at 4.0 GiB without swap, whereas `android/gradle.properties` configures `org.gradle.jvmargs=-Xmx8G`. Full APK/AAB compilation must be verified in GitHub Actions CI or a local Android dev machine.
- **Git metadata unavailable:** `.git` is not present in `/app/applet`, so branch/diff verification, commits, and pushes could not be executed here.
- **Notification skip controls:** Single-source `AudioSource.uri(...)` loading inside `BoycottAudioHandler` leaves `hasNext`/`hasPrevious` as `false` in `just_audio_background`. Adding lock-screen/Bluetooth Next & Previous requires migrating to a custom `BaseAudioHandler` (or `ConcatenatingAudioSource`).
- **Transitive `audio_session`:** `just_audio`'s default audio-session handling is active, without a direct `audio_session` import or custom `AudioSessionConfiguration.music()` call.
- **Offline notification artwork:** Offline tracks without network display title/artist/album/duration without embedded cover art in the notification shade because `buildMediaItem` intentionally filters out `file://` URIs.
- **Release signing:** Signed release builds require providing `android/key.properties` and the corresponding keystore outside version control; CI/local builds without `key.properties` fall back to debug signing.

---

## 9. Verification Requiring a Physical Android Device

The following behaviors **cannot** be confirmed by automated unit/widget tests or headless CI builds and require testing on a physical Android device (ideally Android 13–16 / API 33–36):

1. **Background & screen-off playback:** Sustained audio playback after home-button minimization, task switching, and screen lock (including under battery optimization / Doze).
2. **Android 13+ `POST_NOTIFICATIONS` prompt & shade behavior:** Notification permission behavior, channel `'Boycott Sub Playback'` creation, `mipmap/ic_launcher` small icon rendering, ongoing notification display during playback, and foreground demotion when paused.
3. **Lock-screen & notification media controls:** Play, Pause, Stop, and Seek bar interaction from the notification shade and lock screen (and confirming Stop flushes telemetry and saves resume position).
4. **Audio focus interruptions:** Incoming/outgoing phone calls, navigation voice prompts, alarms, and other media apps (transient ducking, pause/resume, permanent focus loss).
5. **Headset & Bluetooth events:** Wired headset unplug (`ACTION_AUDIO_BECOMING_NOISY`), Bluetooth disconnect/reconnect, and hardware Play/Pause button handling via `MediaButtonReceiver`.
6. **Android 12+ foreground service lifecycle:** Ensuring no `ForegroundServiceStartNotAllowedException` occurs when resuming playback from background or notification controls after process pause/kill.
7. **Scoped storage & `MediaStore` export:** Downloading a track offline, verifying TagLib metadata tagging, exporting to `Downloads/Boycott Music` via `MediaStore`, and confirming offline playback survives app restart and device reboot.
8. **Hardware audio effects:** Real device behavior of `AndroidEqualizer` presets and `skipSilence`.
9. **Keystore auth session restore:** Signing in, force-stopping/restarting the app, and verifying refresh-credential persistence and non-duplicated session restore.
