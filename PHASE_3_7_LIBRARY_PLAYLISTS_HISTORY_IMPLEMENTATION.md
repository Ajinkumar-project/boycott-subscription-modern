# Phase 3.7 — Personal Library, User Playlists & Listening History Implementation

## 1. Phase Scope & Deliverables

Phase 3.7 integrates **Personal Library**, **User Playlists**, and **Listening History** cleanly atop the verified Phase 3.1–3.6 foundation (`AuthCubit`, `ApiClient`, Phase 3.4 typed repositories, `PlayerBloc`, Hive local persistence, and existing Material UI screens) without altering Phase 3.4 repository wire contracts, auth flows, `?st=` stream resolution, or the legacy UI visual aesthetic.

### Files Added
- **Personal Library**
  - `lib/features/library/services/library_cache_storage.dart` (`LibraryCacheSnapshot`, `LibraryCacheStorage`, `HiveLibraryCacheStorage`, `InMemoryLibraryCacheStorage`)
  - `lib/features/library/cubit/library_state.dart` (`LibraryStatus`, `LibraryState`)
  - `lib/features/library/cubit/library_cubit.dart` (`LibraryCubit`)
- **User Playlists**
  - `lib/features/playlists/services/playlists_cache_storage.dart` (`PlaylistsCacheSnapshot`, `PlaylistsCacheStorage`, `HivePlaylistsCacheStorage`, `InMemoryPlaylistsCacheStorage`)
  - `lib/features/playlists/cubit/playlists_state.dart` (`PlaylistsStatus`, `PlaylistDetailStatus`, `PlaylistsState`)
  - `lib/features/playlists/cubit/playlists_cubit.dart` (`PlaylistsCubit`)
- **Listening History**
  - `lib/features/history/services/history_cache_storage.dart` (`HistoryCacheSnapshot`, `HistoryCacheStorage`, `HiveHistoryCacheStorage`, `InMemoryHistoryCacheStorage`)
  - `lib/features/history/cubit/history_state.dart` (`HistoryStatus`, `HistoryState`)
  - `lib/features/history/cubit/history_cubit.dart` (`HistoryCubit`)
- **UI Pages & Dialogs (`lib/Ui/`)**
  - `lib/Ui/library_page.dart` (`LibraryPage`)
  - `lib/Ui/playlists_page.dart` (`PlaylistsPage`)
  - `lib/Ui/user_playlist_detail_page.dart` (`UserPlaylistDetailPage`)
  - `lib/Ui/history_page.dart` (`HistoryPage`)
  - `lib/Ui/playlist_picker_dialog.dart` (`showCreateOrEditPlaylistDialog`, `showAddToUserPlaylistDialog`)
  - `lib/Ui/catalog_detail_pages.dart` (`AlbumDetailPage`, `ArtistDetailPage`)
- **Tests**
  - `test/features/library/library_cubit_test.dart`
  - `test/features/playlists/playlists_cubit_test.dart`
  - `test/features/history/history_cubit_test.dart`
  - `test/features/library_playlists_history_widgets_test.dart`

### Files Modified
- `lib/app/di/injection.dart` — Registered `LibraryCacheStorage`, `PlaylistsCacheStorage`, `HistoryCacheStorage`, `LibraryCubit`, `PlaylistsCubit`, and `HistoryCubit` with clean disposal on `sl.reset()`.
- `lib/app/bootstrap.dart` — Added Hive box initialization for `library_cache`, `playlists_cache`, and `history_cache` alongside existing `favorite`/`settings` boxes.
- `lib/app/app.dart` — Exposed `LibraryCubit`, `PlaylistsCubit`, and `HistoryCubit` in `BoycottAppScope`.
- `lib/Ui/home.dart` — Added Drawer navigation entries for **Personal Library**, **My Playlists**, and **Listening History**, bounded the Drawer Active Color `DropdownButton` width (`SizedBox(width: 150)`) to avoid `ListTile` trailing layout assertions, connected `"Your Playlists"` shelf to `UserPlaylistDetailPage`, and wired authenticated Favorites count to `LibraryCubit`.
- `lib/Ui/song_list.dart` — Wired authenticated `FAV` screen to `LibraryCubit` (with Queue / Add to Playlist / Remove Favorite actions), added Queue & Add-to-Playlist menus to Search and Provider Playlist rows, and added Save/Unsave bookmark action for provider playlists.
- `lib/Ui/player_page.dart` — Added AppBar Add-to-Playlist button when authenticated, connected favorite heart toggle to `LibraryCubit` when authenticated (preserving legacy Hive favorites for unauthenticated sessions), and aligned `_normalizedSongFromLegacy` with `SongArtistRef`/`SongAlbumRef`.
- `test/app/di/injection_test.dart` & `test/widget_test.dart` — Updated DI and smoke assertions to cover the Phase 3.7 Cubits and storages.

---

## 2. Personal Library Architecture (`LibraryCubit`)

- **Overview & Endpoints:** Synchronizes favorites, saved albums, followed artists, and saved provider playlists via `LibraryRepository` (`getLibraryOverview`, `saveFavorite`/`removeFavorite`, `saveAlbum`/`removeAlbum`, `followArtist`/`unfollowArtist`, `saveProviderPlaylist`/`removeProviderPlaylist`), keeping saved provider playlists strictly distinct from user-created playlists.
- **Deduplication & Concurrency:**
  - `loadLibrary()` deduplicates concurrent calls via `_inFlightOverview`.
  - Per-entity mutation lock sets (`pendingFavoriteIds`, `pendingAlbumIds`, `pendingArtistIds`, `pendingProviderPlaylistIds`) prevent duplicate concurrent toggle submissions.
- **Optimistic Updates & Rollback:** Favorite, album, artist, and provider playlist toggles update state optimistically and restore the exact previous snapshot plus `mutationError` on repository failure.
- **User-Scoped Cache & Auth Isolation:** `LibraryCacheStorage` persists snapshots keyed with `userId` (`expectedUserId` checked on load). Sign-out or account switches in `AuthCubit` cancel pending requests, purge the cache, and reset/reload state cleanly.
- **Playback Integration:** `playFavorites`, `playFavoriteSong`, and `addFavoriteToQueue` dispatch `SetQueueRequested` and `AddToQueueRequested` directly to `PlayerBloc`.

---

## 3. User Playlists Architecture (`PlaylistsCubit`)

- **Full CRUD & Validation:** Supports listing (`loadPlaylists`), creation (`createPlaylist`), detail loading (`loadPlaylistDetail`), metadata updates (`updatePlaylist` preserving loaded tracks when omitted in update responses), deletion (`deletePlaylist`), adding tracks (`addTrack`), removing tracks by `UserPlaylistTrack.trackId` (`removeTrack`), and track reordering via `track_ids` (`reorderTracks`, `reorderTrackIds`). Empty titles are rejected locally with `ValidationFailure` prior to hitting the network.
- **Contract Alignment Note:** Consistent with the Phase 3.4 `CreatePlaylistRequest` and `UpdatePlaylistRequest` repository contracts, create/edit dialogs collect `title`, `description`, and `visibility` (`public`/`private`), without inventing unsupported `cover_image` upload fields.
- **Concurrency & Rollback:**
  - Duplicate concurrent `addTrack` submissions for the same `(playlistId, providerId)` pair are suppressed via `inFlightTrackAdds`.
  - Reordering (`reorderTrackIds` / `reorderTracks`) and track removal (`removeTrack`) apply optimistic updates and restore the exact prior order/list with `mutationError` if the backend request fails.
- **User-Scoped Cache & Auth Isolation:** `PlaylistsCacheStorage` enforces `expectedUserId`; auth sign-out or user switch clears cached playlists and cancels active list/detail requests.
- **UI Reordering:** `UserPlaylistDetailPage` uses `ReorderableListView.builder(onReorderItem: ...)` to avoid deprecated `onReorder` usage in Flutter 3.50 while mapping post-removal indices cleanly into `PlaylistsCubit.reorderTrackIds`.

---

## 4. Listening History Architecture (`HistoryCubit`)

- **Recently Played & Clear History:** Loads entries from `GET /api/history/recently-played/` and clears history via `DELETE /api/history/` (`clearHistory`). Entries are never fabricated locally on the client and remain isolated from offline download records and raw telemetry retry queues.
- **Privacy Awareness:** Reads `privateListeningMode` and `recordListeningHistory` via `AccountRepository.getPreferences()` and mirrors `PlaybackTelemetryService.isPrivacySuppressedForSession` (`applyTelemetryPrivacyStatus`) so `HistoryPage` displays an accurate privacy notice banner when history recording is paused.
- **User-Scoped Cache & Playback:** `HistoryCacheStorage` stores user-scoped snapshots cleared on sign-out, account switch, or `clearHistory()`. `playEntry`, `playAllFrom`, and `addToQueue` dispatch typed events to `PlayerBloc`.

---

## 5. Verification Summary

All checks were executed sequentially in `/app/applet` using Flutter 3.50.2 / Dart 3.14.2:

- **Formatting:** `dart format --output=none --set-exit-if-changed lib test` — passed (0 formatting differences).
- **Static Analysis:** `flutter analyze` — passed (`No issues found!`).
- **Focused Phase 3.7 Suite:** `flutter test test/features/library test/features/playlists test/features/history test/features/library_playlists_history_widgets_test.dart` — passed (`20/20` tests passed).
- **Full Test Suite:** `flutter test` — passed (`158/158` test assertions passed).
- **Web Build:** `flutter build web` — passed (`Built build/web`; Wasm dry run succeeded).
- **Architecture Boundary Check:** `grep -rnIE 'jiosaavn\.com|lrclib|itunes\.apple|AudioPlayer\(' lib` confirmed only a single `AudioPlayer()` instantiation (`lib/app/app.dart`) and zero third-party catalog/lyrics calls in any Phase 3.7 modules or UI screens.
