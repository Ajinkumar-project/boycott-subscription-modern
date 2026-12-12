# Boycott Sub — Phase 3.4: Backend Integration Contracts & Repository Layer

> **Implementation Baseline:** Built on verified Phases 3.1 (Architecture Foundation), 3.2 (Networking Foundation & API Client), and 3.3 (Authentication & Session Management) without modifying approved UI, navigation/routing, or Phase 3.3 auth logic.

---

## 1. Pre-Implementation Audit Findings

Before adding models and repositories, the existing workspace was audited against `docs/boycott-sub-backend-api-documentation.pdf`, `PHASE_2_API_ENDPOINT_MAPPING.md`, and the Phase 3.1–3.3 codebases:

1. **All 13 Backend Modules Mapped Without Invention:** Every HTTP path, trailing-slash rule, query parameter, request body, response envelope, and error code was cross-checked directly against the 17-page PDF and `PHASE_2_API_ENDPOINT_MAPPING.md`.
2. **`ApiClient.requestRaw` Query-Parameter Bug Fixed:** `ApiClient.requestRaw` previously called `_dio.requestUri(config.buildApiUri(path), ...)` and dropped caller-supplied `queryParameters`. Switched to `_dio.request<T>(uri.toString(), queryParameters: queryParameters, onReceiveProgress: onReceiveProgress, ...)` and added `ApiClient.requestRawUri<T>` so pre-resolved signed stream URLs (`?quality=320&st=...`) execute without altering query parameters or adding trailing slashes.
3. **`NetworkLogSanitizer` Binary Payload Guard Added:** Guarded `NetworkLogSanitizer.sanitizePayload` for `Uint8List` / `List<int>` so downloaded M4A buffers log as `'[BINARY N bytes]'` instead of element-by-element integer expansion.
4. **Raw Error Envelope Decoding Fixed in `AppFailureMapper`:** `AppFailureMapper._extractBackendEnvelope` now decodes JSON `String` and UTF-8 `List<int>` response bodies when `ResponseType.plain` or `ResponseType.bytes` receives a Django error envelope (such as `404 LYRICS_NOT_FOUND`, `403 DOWNLOAD_NOT_PERMITTED`, or `502 DOWNLOAD_TRANSFER_FAILED`).
5. **Web Dependency Constraint Preserved:** `pubspec.yaml` already provides `hive`, `hive_flutter`, `dio`, `path_provider`, `flutter_taglib`, and `media_store_plus`. No new packages were added; Web offline storage uses Hive (IndexedDB) + pure-Dart `Uri.dataFromBytes(...)` with zero `dart:io` imports and zero transitive `package:web` lint violations.

---

## 2. Complete Endpoint-to-Model-to-Repository Mapping (13 Modules)

| Module | Endpoints | Request / Response Models | Repository Interface & Implementation |
|---|---|---|---|
| **1. Health** | `GET /api/health/` | `HealthStatus` | `HealthRepository` / `BackendHealthRepository` (`requiresAuth: false`) |
| **2. Account & Preferences** | `GET /api/auth/me/`, `PATCH /api/auth/me/`, `DELETE /api/auth/me/`, `POST /api/auth/change-password/`, `GET /api/auth/preferences/`, `PATCH /api/auth/preferences/`, `POST /api/auth/preferences/reset/`, `POST /api/auth/support/report/` | `UserProfile` (reused from Phase 3.3), `DeleteAccountResponse`, `UserPreferences`, `SettingsData`, `RecommendationNotes`, `UpdatePreferencesRequest`, `SupportReportRequest`, `SupportReportResponse`, `PlaybackQuality`, `ThemePreference`, `SupportReportCategory` | `AccountRepository` / `BackendAccountRepository` (reuses `AuthApiService` + `ApiClient`) |
| **3. Home & Discovery** | `GET /api/home/`, `GET /api/discover/browse/`, `GET /api/discover/trending/`, `GET /api/discover/charts/` | `HomeFeedResponse`, `SupportedLanguage`, `BrowseModules`, `HomePersonalizedShelves`, `DiscoverBrowseResponse`, `DiscoverListResponse`, `NormalizedBrowseItem` | `HomeRepository` / `BackendHomeRepository` |
| **4. Search** | `GET /api/search/suggestions/`, `GET /api/search/songs/`, `GET /api/search/albums/`, `GET /api/search/artists/`, `GET /api/search/playlists/`, `GET /api/search/<type>/` | `SearchEntityType`, `SearchSuggestions`, `PaginatedResponse<NormalizedSong|NormalizedAlbum|NormalizedArtist|NormalizedPlaylist|NormalizedBrowseItem>` | `SearchRepository` / `BackendSearchRepository` |
| **5. Catalog** | `GET /api/songs/<id>/`, `GET /api/albums/<id>/`, `GET /api/artists/<id>/`, `GET /api/artists/<id>/songs/?page=0`, `GET /api/provider-playlists/<token>/?p=&n=&full=` | `NormalizedSong`, `NormalizedAlbum`, `NormalizedArtist`, `NormalizedPlaylist`, `SongArtistRef`, `SongAlbumRef`, `ArtistSongsPage` | `CatalogRepository` / `BackendCatalogRepository` |
| **6. Lyrics** | `GET /api/songs/<id>/lyrics/`, `GET /api/songs/<id>/lyrics/download/` | `TrackLyrics`, `LyricsLine`, `DownloadedLyricsFile` | `LyricsRepository` / `BackendLyricsRepository` |
| **7. Playback & Telemetry** | `POST /api/playback/resolve/`, `GET /api/playback/stream/<id>/`, `POST /api/playback/events/`, `POST /api/playback/progress/` | `PlaybackResolveMode`, `PlaybackResolveRequest`, `PlaybackResolution`, `StreamAudioChunk`, `PlaybackTelemetryRequest`, `PlaybackEventRecord`, `PlaybackTelemetryResponse` | `PlaybackRepository` / `BackendPlaybackRepository` |
| **8. Downloads** | `POST /api/downloads/resolve/`, `GET /api/downloads/direct/<id>/`, `GET /api/downloads/`, `POST /api/downloads/`, `GET /api/downloads/<id>/`, `GET /api/downloads/<id>/status/`, `PATCH /api/downloads/<id>/`, `DELETE /api/downloads/<id>/`, `GET /api/downloads/<id>/file/`, `GET /api/downloads/<id>/lyrics/` | `DownloadStatus`, `DownloadResolveRequest`, `DownloadResolveResponse`, `ServerDownloadRecord`, `ServerDownloadsListResponse`, `RenameDownloadResponse`, `DeleteResourceResponse`, `DownloadedBinaryFile` | `DownloadsRepository` / `BackendDownloadsRepository` (+ `OfflineDownloadCoordinator`) |
| **9. Personal Library** | `GET /api/library/`, `GET/POST/DELETE /api/library/favorites/*`, `GET/POST/DELETE /api/library/albums/*`, `GET/POST/DELETE /api/library/artists/*`, `GET/POST/DELETE /api/library/provider-playlists/*` | `LibraryOverviewResponse`, `LibraryFavoriteItem`, `LibraryAlbumItem`, `LibraryArtistItem`, `LibraryProviderPlaylistItem`, `SaveLibraryItemResult<T>`, `SaveFavoriteRequest`, `SaveAlbumRequest`, `SaveArtistRequest`, `SaveProviderPlaylistRequest` | `LibraryRepository` / `BackendLibraryRepository` |
| **10. User Playlists** | `GET/POST /api/playlists/`, `GET/PATCH/DELETE /api/playlists/<id>/`, `POST /api/playlists/<id>/tracks/`, `PATCH /api/playlists/<id>/tracks/reorder/`, `DELETE /api/playlists/<id>/tracks/<track_id>/` | `PlaylistVisibility`, `UserPlaylist`, `UserPlaylistTrack`, `CreatePlaylistRequest`, `UpdatePlaylistRequest`, `AddPlaylistTracksRequest`, `AddPlaylistTracksResult`, `ReorderPlaylistTracksRequest` | `PlaylistsRepository` / `BackendPlaylistsRepository` |
| **11. History** | `GET /api/history/recently-played/`, `DELETE /api/history/` | `HistoryTrackEntry`, `RecentlyPlayedResponse`, `ClearHistoryResponse` | `HistoryRepository` / `BackendHistoryRepository` |
| **12. Smart Queue & Recommendations** | `GET /api/recommendations/`, `GET /api/recommendations/mixes/`, `GET/POST/DELETE /api/recommendations/feedback/`, `GET /api/recommendations/similar/<id>/` | `RecommendedTrack`, `RecommendationsResponse`, `CuratedMix`, `RecommendationMixesResponse`, `RecommendationFeedbackType`, `RecommendationFeedbackItem`, `RecommendationFeedbackRequest`, `RecommendationFeedbackSummary`, `SimilarTracksQuery`, `SimilarTracksResponse` | `RecommendationsRepository` / `BackendRecommendationsRepository` |
| **13. Analytics** | `GET /api/analytics/summary/` | `AnalyticsSummary`, `LanguagePlayStat`, `ArtistPlayStat` | `AnalyticsRepository` / `BackendAnalyticsRepository` |

---

## 3. Architecture & Networking Guarantees

- **Single Shared `ApiClient`:** `configureDependencies` registers one `ApiClient`, one `AuthRefreshCoordinator`, one `AuthApiService`, and injects them across all 13 module repositories.
- **Auth Reuse & Session Cleanup:** `BackendAccountRepository` delegates `getMe`, `updateMe`, and `changePassword` to `AuthApiService`, and calls `clearLocalSession()` upon successful `DELETE /api/auth/me/`.
- **Signed `?st=` Stream URL Preservation:** `BackendPlaybackRepository.resolveStream` attaches `resolvedStreamUri = apiClient.resolveUrl(streamUrl)` without mutating or re-signing query parameters. `fetchResolvedStream` routes through `ApiClient.requestRawUri` with `requiresAuth: !uri.queryParameters.containsKey('st')` and supports HTTP `Range` (`206 Partial Content`) seeking.
- **Credential-Safe Logging:** `NetworkLogSanitizer` redacts `Authorization`, `Cookie`, `Set-Cookie`, JSON secret fields, `?st=` query parameters, and binary audio payloads.
- **Backend Boundary Maintained:** Flutter never communicates directly with JioSaavn or LRCLIB inside the Phase 3.4 repository layer; all requests target `/api/...` on the configured Django REST backend.

---

## 4. Offline Download Storage Migration & Platform Differences

### Storage Architecture
- **Contract (`lib/core/storage/offline_media_storage.dart`):** Extended `OfflineMediaStorage` and `OfflineTrackRecord` with atomic `.part` staging (`beginStagedAudio`, `writeStagedAudioBytes`, `commitStagedAudio`, `abortStagedAudio`), metadata persistence, `.lrc`/`.txt` sidecars (`saveLyricsSidecar`, `readLyrics`), title/ID lookups, `renameTrack`, `deleteTrackMedia`, `computeTotalSizeBytes`, `cleanupOrphanedStagingFiles`, and `OfflinePathSanitizer` (preventing path traversal and illegal filename characters).
- **Native Implementation (`lib/core/storage/offline_media_storage_io.dart`):** `NativeOfflineMediaStorage` stores files under `<getApplicationSupportDirectory()>/offline_media/`:
  - `audio/<safeId>.<ext>`
  - `lyrics/<safeId>.<lrc|txt>`
  - `metadata/<safeId>.metadata.json`
  - `staging/<safeId>_<micros>.part`
  - Reports `hasNativeFilesystemGuarantees == true`.
  - Discovers legacy `/storage/emulated/0/Download/Boycott Music/<title>.m4a` tracks **read-only and non-destructively** (`hasTrackByTitle`, `resolveAudioLocationByTitle`) without deleting user files.
- **Web Implementation (`lib/core/storage/offline_media_storage_web.dart`):** `WebOfflineMediaStorage` persists metadata, audio bytes, and lyrics in Hive IndexedDB boxes (`boycott_offline_meta`, `boycott_offline_audio`, `boycott_offline_lyrics`) with zero `dart:io` usage, explicit `hasNativeFilesystemGuarantees == false`, and `Uri.dataFromBytes(..., mimeType: 'audio/mp4')` playback resolution.
- **Coordinator & Pipeline Migration:**
  - `OfflineDownloadCoordinator` (`lib/features/downloads/services/offline_download_service.dart`) enforces permission checks (`POST /api/downloads/resolve/`), duplicate avoidance (stored + in-flight deduplication), direct audio transfer with progress + `CancelToken`, non-fatal `404 LYRICS_NOT_FOUND` lyrics handling, atomic commit, and `.part` cleanup on error or cancellation.
  - `SongPipelineService` (`_io` / `_stub`), `download_lookup` (`_io` / `_stub`), and `SongDownloads` (`lib/Bloc/bloc_model.dart`) now delegate storage/lookup/staging/cancellation/duplicate prevention to `OfflineMediaStorage` while preserving native `flutter_taglib` tagging and existing UI contracts (`Ui/player_page.dart`).

---

## 5. File Inventory

### Added Files (`lib/`)
- `lib/core/network/http_header_utils.dart`
- `lib/core/network/models/catalog_models.dart`
- `lib/core/storage/offline_media_storage_io.dart`
- `lib/core/storage/offline_media_storage_web.dart`
- `lib/core/storage/offline_media_storage_factory.dart`
- `lib/features/health/models/health_status.dart`
- `lib/features/health/repositories/health_repository.dart`
- `lib/features/account/models/user_preferences.dart`
- `lib/features/account/repositories/account_repository.dart`
- `lib/features/home/models/home_models.dart`
- `lib/features/home/repositories/home_repository.dart`
- `lib/features/search/models/search_models.dart`
- `lib/features/search/repositories/search_repository.dart`
- `lib/features/catalog/models/catalog_models.dart`
- `lib/features/catalog/repositories/catalog_repository.dart`
- `lib/features/lyrics/models/lyrics_models.dart`
- `lib/features/lyrics/repositories/lyrics_repository.dart`
- `lib/features/playback/models/playback_models.dart`
- `lib/features/playback/repositories/playback_repository.dart`
- `lib/features/downloads/models/download_models.dart`
- `lib/features/downloads/repositories/downloads_repository.dart`
- `lib/features/downloads/services/offline_download_service.dart`
- `lib/features/library/models/library_models.dart`
- `lib/features/library/repositories/library_repository.dart`
- `lib/features/playlists/models/playlist_models.dart`
- `lib/features/playlists/repositories/playlists_repository.dart`
- `lib/features/history/models/history_models.dart`
- `lib/features/history/repositories/history_repository.dart`
- `lib/features/recommendations/models/recommendation_models.dart`
- `lib/features/recommendations/repositories/recommendations_repository.dart`
- `lib/features/analytics/models/analytics_models.dart`
- `lib/features/analytics/repositories/analytics_repository.dart`

### Modified Files (`lib/`)
- `lib/core/constants/api_constants.dart`
- `lib/core/errors/app_failure_mapper.dart`
- `lib/core/network/api_client.dart`
- `lib/core/network/network_log_sanitizer.dart`
- `lib/core/storage/offline_media_storage.dart`
- `lib/Downloads/song_pipeline_service_io.dart`
- `lib/Downloads/song_pipeline_service_stub.dart`
- `lib/Downloads/download_lookup_io.dart`
- `lib/Downloads/download_lookup_stub.dart`
- `lib/Bloc/bloc_model.dart`
- `lib/app/di/injection.dart`
- `lib/app/app.dart`
- `lib/app/bootstrap.dart`

### Test Files Added / Updated (`test/`)
- `test/features/models/api_models_test.dart` (new)
- `test/features/repositories/repositories_test.dart` (new)
- `test/core/storage/offline_media_storage_test.dart` (new)
- `test/features/downloads/offline_download_service_test.dart` (new)
- `test/app/di/injection_test.dart` (updated)

---

## 6. Verification Results

Executed sequentially in `/app/applet` with Flutter `3.50.2` / Dart `3.14.2`:

| Check | Outcome | Details |
|---|---|---|
| `flutter pub get` | **Passed** | Exit `0` (`pubspec.yaml` dependencies unchanged) |
| `dart format --output=none --set-exit-if-changed lib test` | **Passed** | `107 files (0 changed)` |
| `flutter analyze` | **Passed** | `No issues found!` |
| `flutter test test/core test/app test/downloads test/features` | **Passed** | `85/85` passed |
| `flutter test` | **Passed** | `86/86` passed (mocked HTTP / temp storage, zero live network calls) |
| `flutter build web` | **Passed** | Exit `0`, built `build/web`, `Wasm dry run succeeded.` |
| `dart:io` boundary audit (`grep -rn "dart:io" lib/`) | **Passed** | Only `network_error_classifier_io.dart` and `offline_media_storage_io.dart` import `dart:io` |
| Native platform builds (Android/iOS/macOS/Windows/Linux) | **Not run in container** | Not compiled locally in this Linux Web container; delegated to GitHub Actions CI |

---

## 7. Known Limitations & Unresolved Backend Questions

1. **Web Offline Persistence Guarantees:** Browser storage (`WebOfflineMediaStorage` via Hive/IndexedDB) does not offer native OS filesystem durability and remains subject to browser origin storage quotas/eviction (`hasNativeFilesystemGuarantees == false`).
2. **Legacy `SongDownloads.downloadSong` Lyrics Path:** While backend downloads (`OfflineDownloadCoordinator` / `downloadBackendTrack`) use Django `/api/songs/<id>/lyrics/download/` exclusively, the legacy UI hook `SongDownloads.downloadSong` retains compatibility with existing `PlayerPage` arguments until Phase 3.5 screen/Bloc wiring replaces legacy JioSaavn/Paxsenix calls.
3. **Unverified Private Backend Source (`Ajinkumar-project/music-`):** As documented in `PHASE_2_API_ENDPOINT_MAPPING.md`, direct inspection of Django serializers remains pending for:
   - Exact extra fields (if any) on `NormalizedBrowseItem` in `/api/discover/trending/` and `/api/discover/charts/`.
   - Exact wrapper keys on `POST /api/library/{albums|artists|provider-playlists}/` (`SaveLibraryItemResult.fromEnvelope` handles `'album'`, `'artist'`, `'provider_playlist'`, and `'playlist'` defensively).
   - Whether `POST /api/auth/preferences/reset/` vs `/api/preferences/reset/` is mounted in Django `urls.py` (currently mapped to PDF-documented `/api/auth/preferences/reset/`).
   - Presence of `created_at` / `completed_at` / `song` on `POST /api/downloads/` and `GET /api/downloads/<id>/status/`.
