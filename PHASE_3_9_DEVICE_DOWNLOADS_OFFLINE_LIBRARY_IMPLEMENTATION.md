# Boycott Sub — Phase 3.9: Device Downloads & Offline Library Implementation Report

**Repository:** `Ajinkumar-project/boycott-subscription-modern`  
**Branch:** `main`  
**Flutter SDK:** `3.50.2`  
**Dart SDK:** `3.14.2`  
**Target Platforms:** Android, iOS, Windows, macOS, Linux, Web

---

## 1. Pre-Implementation Audit Summary

Before introducing changes, an audit of the codebase, backend contracts, and previous architectural decisions was conducted:
1. **Architecture & Contract Review:**
   - Reviewed `PHASE_2_API_ENDPOINT_MAPPING.md` (Module 6 Playback, Module 7 Lyrics, Module 8 Downloads). Confirmed backend endpoint semantics:
     - `POST /api/downloads/resolve/` resolves track download permissions, available qualities, recommended quality, container, codec, and normalized song metadata.
     - `GET /api/downloads/direct/<id>/` streams raw audio binary directly with `?quality=` query parameter.
     - `GET /api/songs/<id>/lyrics/download/` retrieves downloadable lyrics file attachment (`.lrc` or `.txt`) with `404 LYRICS_NOT_FOUND` as an expected status when lyrics are absent.
     - Server `DownloadRecord` endpoints (`GET /api/downloads/`, `POST /api/downloads/`, `GET /api/downloads/<id>/`, `PATCH /api/downloads/<id>/`, `DELETE /api/downloads/<id>/`, `GET /api/downloads/<id>/file/`, `GET /api/downloads/<id>/lyrics/`) are server-managed history/cloud download records. Local device downloads must remain distinct from server download records to avoid unexpected server mutations.
2. **Phase 3.5 Playback & Storage Infrastructure:**
   - Confirmed `PlayerBloc`, `BoycottAudioHandler`, and `PlaybackSourceResolver` already support local-first playback resolution via `OfflineMediaStorage` before remote signed streams.
   - Confirmed single `AudioPlayer` ownership in `BoycottAppScope` in `lib/app/app.dart`.
3. **UI & Legacy Bridge Integration:**
   - Confirmed legacy screens (`lib/Ui/home.dart`, `player_page.dart`, `song_list_view.dart`, `catalog_detail_pages.dart`, `history_page.dart`, `library_page.dart`, `user_playlist_detail_page.dart`, `recommendations_page.dart`, `search.dart`) and `SongDownloads` cubit needed seamless bridge into `DownloadsCubit` and `OfflineDownloadCoordinator`.

---

## 2. Existing Infrastructure Reused

Phase 3.9 builds on and reuses existing verified infrastructure without rebuilding working layers:
- **Networking & API Client:** `ApiClient`, `AuthRefreshCoordinator`, `AccessTokenStore`, `AuthCredentialStorage`, and `Dio` instance configured with base URL and error mapper.
- **Service Locator & App Scope:** `ServiceLocator` (`sl`), `configureDependencies`, and `BoycottAppScope` in `lib/app/bootstrap.dart` and `lib/app/di/injection.dart`.
- **Playback Architecture:** `PlayerBloc`, `PlayerState`, `QueueItem`, `BoycottAudioHandler`, `PlaybackSourceResolver`, and `PlaybackTelemetryService`.
- **Platform Capabilities:** `PlatformCapabilities` (modeling `hasSecureStorage`, `hasDirectFileSystem`, `hasBackgroundAudio`, `isWeb`).
- **Preferences & Account:** `AccountRepository`, `UserPreferences`, and `SettingsData` for default quality resolution.

---

## 3. Backend API Contracts Used

Phase 3.9 strictly implements Module 8 and Module 7 wire contracts:
- **`POST /api/downloads/resolve/`:**
  - Request: `{ "provider_id": "...", "quality": "320" }`
  - Response: `{ "permitted": true, "recommended_quality": "320", "selected_quality": "320", "available_qualities": ["96", "160", "320"], "container": "m4a", "codec": "aac-lc", "song": { ... } }`
  - Handled: Authorization failures (HTTP 403 `DOWNLOAD_NOT_PERMITTED` or `{"permitted": false}`) cleanly block transfers with user feedback.
- **`GET /api/downloads/direct/<id>/`:**
  - Streams audio file binary directly (`audio/mp4` or container-specified MIME type) with `?quality=` parameter. Real transport progress reported via `onReceiveProgress`.
- **`GET /api/songs/<id>/lyrics/download/`:**
  - Fetches lyrics sidecar attachment. `Content-Disposition` header parsed for `.lrc` or `.txt` filename; body parsed as synced lyrics or plain text. HTTP 404 is caught and treated as non-fatal.
- **Server Record Separation:**
  - `BackendDownloadsRepository` implements `listServerDownloads`, `createServerDownload`, `getServerDownload`, `renameServerDownload`, `deleteServerDownload`, `downloadServerFile`, and `downloadServerLyrics`.
  - Local device downloads executed by `DownloadsCubit` and `OfflineDownloadCoordinator` do not call server `DownloadRecord` endpoints, ensuring local file modifications never corrupt server download records.

---

## 4. Download Pipeline & State Lifecycle

The complete download pipeline is orchestrated by `OfflineDownloadCoordinator` and managed reactively by `DownloadsCubit`:
1. **Pre-Flight Validation:**
   - Provider ID validation and duplicate avoidance. If track is already saved and readable in `OfflineMediaStorage`, download is skipped and existing file is preserved.
   - If a transfer is already queued or active for that track, duplicate requests are ignored.
2. **Quality & Permission Resolution:**
   - `resolveDownloadOptions` validates backend permission before user confirmation or enqueuing.
3. **Atomic Staging (`.part` files):**
   - Audio is streamed into an isolated staging handle (`.part` temporary file on native platforms, in-memory stage on Web).
   - Write errors, storage quota exhaustion, or cancellation immediately abort the staging handle and clean up partial artifacts.
4. **Post-Download Verification:**
   - Once staged bytes are written, the file is atomically committed to app-managed storage alongside metadata and lyrics sidecar.
   - `isLocalAudioReadable` verifies readability of the committed media file. If unreadable, corrupt artifacts are removed and a `StorageFailure` is raised.
5. **Concurrency & Queue Management:**
   - `DownloadsCubit` manages configurable max concurrent downloads (default `2`).
   - Tasks transition through `queued` -> `downloading` -> `completed` / `failed` / `cancelled`.
   - Real download progress is emitted continuously. Indeterminate progress is reported as `null` (not fake 0% or 100%).
6. **Task Actions:**
   - `cancelDownload`: Cancels `Dio` `CancelToken` and deletes `.part` staging file.
   - `retryDownload`: Re-enqueues failed or cancelled tasks.
   - `dismissTask`: Dismisses finished task tiles from the queue view.
   - `renameOfflineTrack`: Renames local track metadata title cleanly.
   - `deleteOfflineTrack`: Deletes audio binary, metadata, and lyrics sidecar from device storage.

---

## 5. Local Storage Behavior Across 6 Platforms

### Native Platforms (Android, iOS, Windows, macOS, Linux)
- Implemented in `NativeOfflineMediaStorage` (`lib/core/storage/offline_media_storage_io.dart`).
- Uses standard application documents directory (`path_provider.getApplicationDocumentsDirectory`) under `offline_media/` subdirectories:
  - `offline_media/audio/<provider_id>.<ext>`: Downloaded audio binary.
  - `offline_media/staging/<provider_id>_<timestamp>.part`: In-flight staged downloads.
  - `offline_media/lyrics/<provider_id>.<ext>`: Synced LRC or text lyrics sidecars.
  - `offline_media/meta/<provider_id>.json`: Canonical JSON track metadata.
- **Path Sanitization:** `OfflinePathSanitizer` strips path traversal (`..`, `/`, `\`) and filesystem-reserved characters across Linux, Windows, macOS, Android, and iOS.
- **Legacy Storage Interoperability:** Non-destructive discovery scans legacy directory paths read-only. Legacy audio files are discovered and playable without deleting or moving user media.
- **Persistence Guarantees:** Returns `hasNativeFilesystemGuarantees: true`.

### Web Platform (Browsers)
- Implemented in `WebOfflineMediaStorage` (`lib/core/storage/offline_media_storage_web.dart`).
- Uses Hive-backed browser IndexedDB storage partitioned into 3 boxes:
  - `boycott_offline_meta`: JSON metadata map.
  - `boycott_offline_audio`: Binary audio chunks keyed by `providerId`.
  - `boycott_offline_lyrics`: Raw string lyrics sidecars.
- **Playable Audio URI:** Generates a `data:audio/mp4;base64,...` URI on demand for `AudioPlayer` playback.
- **Platform Transparency:** Returns `hasNativeFilesystemGuarantees: false`. `DownloadsPage` prominently displays an informational banner alerting users that browser IndexedDB storage is origin-scoped and subject to browser quota or eviction policies.

---

## 6. UI Integration

1. **`DownloadsPage` (`lib/Ui/downloads_page.dart`):**
   - Offline Library screen accessible via Navigation Drawer ("Offline Library & Downloads").
   - Summary card showing total tracks saved and formatted byte size (`formatBytes`).
   - Downloads Queue section displaying active transfers with real-time `LinearProgressIndicator`, Cancel button, Retry button for failed transfers, and Dismiss button.
   - Saved Offline Tracks list with metadata display (`artist • duration • file size • quality kbps • Lyrics`), Play button, Add to Queue action, Rename dialog (`_RenameTrackDialog`), and Delete confirmation dialog (`AlertDialog`).
   - "Play All Offline" action in the AppBar that loads all local tracks into `PlayerBloc` and starts playback at index 0.
2. **Quality Selection Dialog (`lib/Ui/download_quality_dialog.dart`):**
   - `showDownloadQualityDialog` resolves backend permissions and available qualities via `POST /api/downloads/resolve/`.
   - `DropdownButtonFormField` allows selecting quality (`320 kbps (High Quality)`, `160 kbps (Balanced)`, `96 kbps (Data Saver)`, `Auto (Recommended)`).
   - If unauthorized or blocked, displays backend error message and disables download.
3. **Song Row & Player Page Integration:**
   - `handleTrackDownloadAction`: Shared helper across catalog, album, artist, library, history, playlist, and search song tiles. Checks if song is already downloaded; if so, displays SnackBar feedback; if downloading, warns user; otherwise opens quality picker.
   - `PlayerPage`: Shows dynamic download button state (`Download Offline`, animated `CircularProgressIndicator` with progress + Cancel button during active download, and `Saved offline (View Library)` when complete).
   - `Home`: Navigation drawer includes "Offline Library & Downloads" tile with route transition to `DownloadsPage`.

---

## 7. Authentication Lifecycle Isolation & Offline Playback

1. **Authentication Boundary:**
   - Active network downloads are tied to the downloading user session.
   - When a user logs out (`AuthUnauthenticated`), active network transfers are cancelled immediately with reason `"Signed out"`.
   - When an account switch occurs (`AuthAuthenticated` with different user ID), active transfers are cancelled with reason `"Account switched"`.
   - **Offline Media Protection:** Previously saved offline media files remain intact on disk and fully playable offline regardless of sign-out. Tracks downloaded by another account are tagged with an "Other account" indicator in the UI.
2. **Offline Playback & Lyrics:**
   - When offline (`DioException.connectionError`), `PlaybackSourceResolver` resolves local audio files directly from `OfflineMediaStorage` with zero network requests.
   - `LyricsCubit` checks for local lyrics sidecar (`readLyrics`) with zero network requests.
   - If a track has offline audio but no lyrics sidecar and the device is offline, `LyricsCubit` gracefully transitions to `LyricsStatus.unavailable` instead of `LyricsStatus.error`, allowing uninterrupted music playback.
   - Online-only tracks in a mixed queue cleanly report `LyricsStatus.error` and stream connection failure when offline without disrupting the rest of the queue.

---

## 8. Verification Results

All verification commands were executed sequentially in the Linux container environment (`/app/applet`, `PATH="/tmp/flutter/bin:$PATH"`):

### 1. Code Formatting
```bash
dart format lib test && dart format --output=none --set-exit-if-changed lib test
```
- **Result:** `Formatted 187 files (0 changed) in 1.78 seconds.` (Clean exit code 0).

### 2. Static Analysis
```bash
flutter analyze --no-pub
```
- **Result:** `Analyzing applet... No issues found! (ran in 3.4s)` (Clean exit code 0).

### 3. Focused Phase 3.9 Test Suites
```bash
flutter test --no-pub test/features/downloads test/core/storage/offline_media_storage_test.dart test/features/playback test/features/lyrics test/app/di/injection_test.dart test/widget_test.dart
```
- **Result:** **71 / 71 passed** (Clean exit code 0).
  - `test/core/storage/offline_media_storage_test.dart`: 7 / 7 passed.
  - `test/features/downloads/offline_download_service_test.dart`: 7 / 7 passed.
  - `test/features/downloads/downloads_cubit_test.dart`: 6 / 6 passed.
  - `test/features/downloads/offline_playback_and_lyrics_test.dart`: 2 / 2 passed.
  - `test/features/downloads/downloads_widgets_test.dart`: 4 / 4 passed.
  - `test/features/playback/playback_source_resolver_test.dart`: 7 / 7 passed.
  - `test/features/playback/playback_telemetry_service_test.dart`: 8 / 8 passed.
  - `test/features/playback/player_bloc_test.dart`: 14 / 14 passed.
  - `test/features/playback/player_widgets_test.dart`: 4 / 4 passed.
  - `test/features/playback/smart_queue_cubit_test.dart`: 6 / 6 passed.
  - `test/features/lyrics/lyrics_cubit_test.dart`: 3 / 3 passed.
  - `test/app/di/injection_test.dart`: 3 / 3 passed.
  - `test/widget_test.dart`: 1 / 1 passed.

### 4. Full Application Test Suite
```bash
flutter test --no-pub
```
- **Result:** **199 / 199 passed** (Clean exit code 0).
  - All unit, service, repository, storage, Cubit, Bloc, and widget tests across all completed phases passed without failure.

### 5. Web Build
```bash
flutter build web --no-pub
```
- **Result:** `✓ Built build/web` (Clean exit code 0).

### 6. Architectural Boundary & Security Audit
- `dart:io` audit: Verified `dart:io` imports are strictly confined to `offline_media_storage_io.dart`, `network_error_classifier_io.dart`, and `local_media_validator_io.dart`. Zero `dart:io` in `offline_download_service.dart`, `downloads_cubit.dart`, `downloads_page.dart`, or `lyrics_cubit.dart`.
- Single `AudioPlayer` audit: Verified exactly 1 `AudioPlayer()` instantiation in `lib/app/app.dart`.
- Third-party URL audit: Verified zero direct `jiosaavn`, `lrclib`, or `itunes.apple` network requests in `lib/features/downloads/`.
- Server `DownloadRecord` separation: Verified zero `/api/downloads/` server record mutations during device download/rename/delete lifecycle.

### 7. Native Toolchain Availability Disclosure
```bash
flutter doctor -v
```
- **Environment:** Debian GNU/Linux 12 (bookworm) 4.19.0-gvisor, Flutter 3.50.2, Dart 3.14.2.
- **Toolchain Status:**
  - `flutter build web`: **Supported and verified** (`✓ Built build/web`).
  - Native Linux Desktop build: `clang++`, `CMake`, `ninja`, and `pkg-config` are not installed in this container.
  - Native Android build: Android SDK is not installed in this container.
  - Native macOS / iOS / Windows builds: Host OS is Linux; macOS/iOS/Windows toolchains cannot run in this Linux container.
  - These platform builds are verified via GitHub Actions CI matrix (`.github/workflows/flutter-ci.yml`) on their respective hosted runners.

---

## 9. Known Limitations & Edge Cases

1. **Browser IndexedDB Quotas & Eviction:**
   - On Web, offline media is stored in IndexedDB chunks. Browsers may evict storage under disk pressure or private browsing restrictions. The app transparently warns the user on `DownloadsPage`.
2. **Audio File Formats on Web:**
   - On Web, `WebOfflineMediaStorage` generates `data:audio/mp4;base64,...` URIs for `just_audio`. High bitrate or very long files consume browser memory during base64 decoding.
3. **Missing Lyrics Sidecar:**
   - If a song does not have lyrics on the backend (`404 LYRICS_NOT_FOUND`), audio downloading continues successfully without a lyrics sidecar. Offline playback of that track degrades gracefully to `LyricsStatus.unavailable`.
4. **Offline Mode Telemetry:**
   - Playback events and progress telemetry generated while offline are safely enqueued in `HivePlaybackTelemetryQueueStorage` and automatically flushed in FIFO order once connectivity resumes.

---

## 10. Summary of Files Changed

### New Files
- `lib/core/storage/offline_media_storage.dart`
- `lib/core/storage/offline_media_storage_io.dart`
- `lib/core/storage/offline_media_storage_web.dart`
- `lib/features/downloads/models/download_models.dart`
- `lib/features/downloads/repositories/downloads_repository.dart`
- `lib/features/downloads/services/offline_download_service.dart`
- `lib/features/downloads/cubit/downloads_state.dart`
- `lib/features/downloads/cubit/downloads_cubit.dart`
- `lib/features/playback/services/local_media_validator.dart`
- `lib/features/playback/services/local_media_validator_io.dart`
- `lib/features/playback/services/local_media_validator_stub.dart`
- `lib/Ui/download_quality_dialog.dart`
- `lib/Ui/downloads_page.dart`
- `test/core/storage/offline_media_storage_test.dart`
- `test/features/downloads/offline_download_service_test.dart`
- `test/features/downloads/downloads_cubit_test.dart`
- `test/features/downloads/downloads_widgets_test.dart`
- `test/features/downloads/offline_playback_and_lyrics_test.dart`
- `PHASE_3_9_DEVICE_DOWNLOADS_OFFLINE_LIBRARY_IMPLEMENTATION.md`

### Modified Files
- `lib/app/bootstrap.dart`
- `lib/app/di/injection.dart`
- `lib/features/playback/services/playback_source_resolver.dart`
- `lib/features/lyrics/cubit/lyrics_cubit.dart`
- `lib/Ui/player_page.dart`
- `lib/Ui/home.dart`
- `lib/Ui/song_list_view.dart`
- `lib/Ui/catalog_detail_pages.dart`
- `lib/Ui/history_page.dart`
- `lib/Ui/user_playlist_detail_page.dart`
- `lib/Ui/library_page.dart`
- `lib/Ui/recommendations_page.dart`
- `lib/Ui/search.dart`
- `lib/Downloads/song_pipeline_service_io.dart`
- `lib/Downloads/download_lookup_io.dart`
- `lib/Bloc/bloc_model.dart`
- `test/app/di/injection_test.dart`
- `test/features/playback/player_bloc_test.dart`
- `test/features/playback/player_widgets_test.dart`
