# Boycott Sub — Phase 3.6: Home, Discovery, Search & Catalog Integration

> **Implementation Baseline:** Built directly on verified Phases 3.1 (Architecture Foundation), 3.2 (Networking Foundation & API Client), 3.3 (Authentication & Session Management), 3.4 (Backend Integration Contracts & Repository Layer), and 3.5 (Playback Engine & Offline-First Player Integration). Existing backend DTO/repository contracts, Auth flows, `PlayerBloc`, and `pubspec.yaml` dependencies were preserved unchanged.

---

## 1. Pre-Implementation Audit & Discrepancy Notes

1. **Verified Repository & Model Contracts:**
   - `HomeRepository`: `getHomeFeed({String? language})`, `getBrowseModules({String? language})`, `getTrending({String? language})`, `getCharts({String? language})`.
   - `SearchRepository`: `getSuggestions({String query = ''})`, `searchSongs(...)`, `searchAlbums(...)`, `searchArtists(...)`, `searchPlaylists(...)`, `searchByType(...)` — all search list endpoints are 1-indexed (`page = 1`, `pageSize = 20`) returning `PaginatedResponse<T>` where `hasMore` is computed from `page`, `pageSize`, and `total`.
   - `CatalogRepository`: `getSongDetail(id)`, `getAlbumDetail(id)`, `getArtistDetail(id)`, `getArtistSongs(id, {int page = 0})` (0-indexed), and `getProviderPlaylistDetail(token, {int page = 1, int pageSize = 50, bool full = false})`.
   - `AccountRepository` / `UserPreferences`: `recommendationNotes.recentSearches` stores synced recent search terms via `GET/PATCH /api/auth/preferences/` while preserving `preferredGenres`, `preferredMoods`, `lastSearchQuery`, and `extra`.
2. **Phase 3.4 Contract Discrepancy Identified & Mitigated:**
   - `ArtistSongsPage.hasMore` in `lib/features/catalog/models/catalog_models.dart` uses `(page + 1) * songs.length < totalCount`. When a final partial page contains fewer items than the earlier page size, that formula can misreport `true`.
   - Without altering Phase 3.4 models, `ArtistDetailCubit` computes `hasMoreSongs` using `pageResult.songs.isNotEmpty && totalCount != null && mergedSongs.length < totalCount`.
3. **Legacy Screen Migration Constraints Preserved:**
   - Added `toJson()` serialization helpers in `lib/features/home/models/home_models.dart` to support clean snapshot persistence in `HomeCacheStorage`.
   - Added `clearItems: true` on `SearchCategoryState.copyWith` in `lib/features/search/cubit/search_state.dart` so validation-error clearing preserves exact runtime `List<T>` types across `NormalizedSong`, `NormalizedAlbum`, `NormalizedArtist`, and `NormalizedPlaylist`.
   - Updated `lib/Ui/home.dart`, `lib/Ui/search.dart`, and `lib/Ui/song_list.dart` strictly for backend state/data wiring without redesigning the UI; replaced `Container(decoration: ...)` around `ListTile` in `lib/Ui/song_list.dart` with `Material(color: ..., borderRadius: ...)` so Flutter's `ListTile` Material assertion is satisfied across all list modes.

---

## 2. Architecture & Component Summary

### 2.1 Home & Discovery (`lib/features/home/`)
- **`HomeCacheStorage` (`services/home_cache_storage.dart`):**
  - `HiveHomeCacheStorage` (box `boycott_home_cache`) and `InMemoryHomeCacheStorage` persist and restore `HomeCacheSnapshot` (`homeFeed`, `discoverBrowse`, `trending`, `charts`, `language`, `cachedAt`) across app restarts without any fabricated sample items.
  - Cache is cleared automatically when `AuthCubit` transitions to `AuthUnauthenticated`.
- **`HomeCubit` & `HomeState` (`cubit/home_cubit.dart`, `cubit/home_state.dart`):**
  - Loads `GET /api/home/` (`HomeRepository.getHomeFeed`), guards duplicate initial/refresh loads (`_inFlightHomeLoad`), and supports language switching (`selectLanguage`) plus editorial discovery loading (`GET /api/discover/browse/`, `GET /api/discover/trending/`, `GET /api/discover/charts/`).
  - Preserves cached or previously loaded shelves during refreshes and offline fallbacks (`HomeStatus.offline` with `isFromCache = true`), and transitions cleanly to `HomeStatus.empty`, `HomeStatus.unauthenticated`, or `HomeStatus.error`.
  - Dispatches playback directly through the single shared `PlayerBloc` (`playRecommendedTrack`, `playRecentlyPlayed`, `playSong`, `addSongToQueue`).

### 2.2 Search & Recent Searches (`lib/features/search/`)
- **`SearchCubit` & `SearchState` (`cubit/search_cubit.dart`, `cubit/search_state.dart`):**
  - Debounces live autocomplete (`GET /api/search/suggestions/?q=...`) at ~350ms (`defaultDebounceDuration = Duration(milliseconds: 350)`).
  - Cancels superseded suggestion and category requests with `CancelToken` and checks monotonic epoch guards (`_suggestionsEpoch`, `_categoryEpochs`) so stale out-of-order responses never overwrite newer queries.
  - Maintains independent 1-indexed `SearchCategoryState<T>` pagination across `SearchEntityType.songs`, `albums`, `artists`, and `playlists`, preventing duplicate `loadNextPage` calls while in-flight and deduplicating items by canonical ID.
  - Syncs recent searches (`maxRecentSearches = 10`) locally in `PreferencesStorage` (`boycott_recent_searches`) and remotely via `AccountRepository.getPreferences()` / `updatePreferences()` (`recommendation_notes.recent_searches`), clearing remote-backed state on sign-out.
  - Validates empty queries (`ValidationFailure` -> `SearchResultsStatus.validationError`) and surfaces HTTP `429` (`RateLimitFailure` -> `rateLimited`), offline (`NetworkFailure` -> `offline`), and auth errors cleanly with category-level retry.

### 2.3 Catalog Detail & Library Sync (`lib/features/catalog/`)
- **`CatalogItemHelpers` (`utils/catalog_item_helpers.dart`):**
  - Safely extracts canonical provider song/album/artist IDs and playlist `urlToken` values from normalized DTOs/browse items, converts `NormalizedSong` to legacy `JioSaavnSong` strictly as an adapter for existing widgets, and dispatches `SetQueueRequested`, `PlayTrackRequested`, and `AddToQueueRequested` to `PlayerBloc`.
- **Detail Cubits (`cubit/`):**
  - `SongDetailCubit`: `GET /api/songs/<id>/`, favorite lookup/toggle (`LibraryRepository.getFavoriteSongs`, `addFavoriteSong`, `removeFavoriteSong` with optimistic rollback on failure), `404` -> `CatalogDetailStatus.unavailable`, duplicate request dedup, and `PlayerBloc` playback.
  - `AlbumDetailCubit`: `GET /api/albums/<id>/`, saved album sync/toggle (`getSavedAlbums`, `saveAlbum`, `removeSavedAlbum`), empty-album handling, and full-album queue playback starting from any track index.
  - `ArtistDetailCubit`: `GET /api/artists/<id>/` + 0-indexed `GET /api/artists/<id>/songs/?page=...` with safe partial-page `hasMoreSongs` calculation, top-song + catalog-song deduplication, followed artist sync/toggle (`getFollowedArtists`, `followArtist`, `unfollowArtist`), and playback dispatch.
  - `ProviderPlaylistDetailCubit`: `GET /api/playlists/provider/<token>/` supporting 1-indexed pagination (`p`, `n`), `full=true` single-request loading, saved playlist sync/toggle (`getSavedProviderPlaylists`, `saveProviderPlaylist`, `removeSavedProviderPlaylist`), and playlist playback dispatch.

### 2.4 DI, Bootstrap, App Scope & Legacy Screen Wiring
- **`lib/app/di/injection.dart` & `lib/app/bootstrap.dart` & `lib/app/app.dart`:**
  - Registered `HomeCacheStorage`, `HomeCubit`, `SearchCubit` (lazy singletons closed in `sl.reset()`), and factory registrations for `SongDetailCubit`, `AlbumDetailCubit`, `ArtistDetailCubit`, and `ProviderPlaylistDetailCubit`.
  - Opened Hive box `boycott_home_cache` during `bootstrap()` and exposed `HomeCubit` + `SearchCubit` via `BoycottAppScope`.
- **Legacy Screen Migration:**
  - `lib/Ui/home.dart`: Converted to `StatefulWidget`; listens for `AuthAuthenticated` to trigger `HomeCubit.loadInitial()`, renders backend shelves (`Recently Played`, `Recommended For You`, `Discover Playlists`, `Charts`, `New Albums`), gates out legacy JioSaavn `FutureBuilder` calls when backend Home is active (`useBackendHome`), and falls back safely to an icon inside the Favorite card `Image.network` `errorBuilder`.
  - `lib/Ui/search.dart`: Migrated `SearchDelegate` (`Search`) completely off direct `jiosaavn.com` `http.get` calls onto `SearchCubit`, `CatalogRepository`, and `PlayerBloc`, supporting debounced suggestions, synced recent searches (tap/remove/clear), retry states, and normalized result playback.
  - `lib/Ui/song_list.dart`: Migrated provider playlist view to `ProviderPlaylistDetailCubit` (`full: true`) when `CatalogRepository` / DI is available, added `normalizedSongs` rendering for Search/Album tracks routed through `PlayerBloc`, and wrapped `ListTile` rows in `Material` rather than colored `Container`s.

---

## 3. Endpoints & Repository Methods Used

| Feature | Endpoints | Repository Methods |
|---|---|---|
| Home & Discovery | `GET /api/home/`, `GET /api/discover/browse/`, `GET /api/discover/trending/`, `GET /api/discover/charts/` | `HomeRepository.getHomeFeed`, `getBrowseModules`, `getTrending`, `getCharts` |
| Search & Autocomplete | `GET /api/search/suggestions/`, `GET /api/search/songs/`, `GET /api/search/albums/`, `GET /api/search/artists/`, `GET /api/search/playlists/` | `SearchRepository.getSuggestions`, `searchSongs`, `searchAlbums`, `searchArtists`, `searchPlaylists` |
| Recent Searches Sync | `GET /api/auth/preferences/`, `PATCH /api/auth/preferences/` | `AccountRepository.getPreferences`, `updatePreferences` |
| Catalog Details | `GET /api/songs/<id>/`, `GET /api/albums/<id>/`, `GET /api/artists/<id>/`, `GET /api/artists/<id>/songs/?page=`, `GET /api/playlists/provider/<token>/` | `CatalogRepository.getSongDetail`, `getAlbumDetail`, `getArtistDetail`, `getArtistSongs`, `getProviderPlaylistDetail` |
| Library Sync & Toggles | `/api/library/favorites/`, `/api/library/albums/`, `/api/library/artists/`, `/api/library/provider-playlists/` | `LibraryRepository.getFavoriteSongs`, `addFavoriteSong`, `removeFavoriteSong`, `getSavedAlbums`, `saveAlbum`, `removeSavedAlbum`, `getFollowedArtists`, `followArtist`, `unfollowArtist`, `getSavedProviderPlaylists`, `saveProviderPlaylist`, `removeSavedProviderPlaylist` |

---

## 4. File Inventory

### Added Files (`lib/`)
- `lib/features/home/services/home_cache_storage.dart`
- `lib/features/home/cubit/home_state.dart`
- `lib/features/home/cubit/home_cubit.dart`
- `lib/features/search/cubit/search_state.dart`
- `lib/features/search/cubit/search_cubit.dart`
- `lib/features/catalog/utils/catalog_item_helpers.dart`
- `lib/features/catalog/cubit/catalog_detail_status.dart`
- `lib/features/catalog/cubit/song_detail_state.dart`
- `lib/features/catalog/cubit/song_detail_cubit.dart`
- `lib/features/catalog/cubit/album_detail_state.dart`
- `lib/features/catalog/cubit/album_detail_cubit.dart`
- `lib/features/catalog/cubit/artist_detail_state.dart`
- `lib/features/catalog/cubit/artist_detail_cubit.dart`
- `lib/features/catalog/cubit/provider_playlist_detail_state.dart`
- `lib/features/catalog/cubit/provider_playlist_detail_cubit.dart`

### Modified Files (`lib/`)
- `lib/features/home/models/home_models.dart`
- `lib/app/di/injection.dart`
- `lib/app/bootstrap.dart`
- `lib/app/app.dart`
- `lib/Ui/home.dart`
- `lib/Ui/search.dart`
- `lib/Ui/song_list.dart`

### Added / Updated Tests (`test/`)
- `test/features/home/home_cubit_test.dart` (new)
- `test/features/search/search_cubit_test.dart` (new)
- `test/features/catalog/catalog_detail_cubits_test.dart` (new)
- `test/features/discovery_catalog_widgets_test.dart` (new)
- `test/app/di/injection_test.dart` (updated)
- `test/widget_test.dart` (updated)

---

## 5. Verification Results (Actual Observed Outputs)

1. **Formatting (`dart format --output=none --set-exit-if-changed lib test`):**
   - `Formatted 146 files (0 changed)` — **passed (exit 0)**.
2. **Static Analysis (`flutter analyze`):**
   - `No issues found!` — **passed (exit 0)**.
3. **Focused Discovery, Search, Catalog, DI & Widget Tests:**
   - `flutter test test/features/home test/features/search test/features/catalog test/features/discovery_catalog_widgets_test.dart test/app test/widget_test.dart`
   - `26/26 passed` (`All tests passed!`).
4. **Full Test Suite (`flutter test`):**
   - `138/138 passed` (`All tests passed!`).
5. **Web Release Build (`flutter build web`):**
   - `✓ Built build/web` (`Wasm dry run succeeded`) — **passed (exit 0)**.
6. **Boundary & Direct-Provider Audit:**
   - Searched `lib/features/home`, `lib/features/search`, `lib/features/catalog`, `lib/Ui/search.dart`, `lib/Ui/song_list.dart`, and `lib/Ui/home.dart` for `jiosaavn.com`, `lrclib`, `itunes.apple`, and extra `AudioPlayer(` instantiations: `CLEAN` (zero matches).
