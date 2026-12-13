# Phase 3.8 — Recommendations, Smart Queue & Listening Analytics Implementation

## 1. Pre-Implementation Audit & Contract Reconciliation

Before implementation, all existing Phase 3.4–3.7 contracts, DTOs, DI wiring, and UI screens were audited against `PHASE_2_API_ENDPOINT_MAPPING.md` and `PHASE_3_4_BACKEND_INTEGRATION_IMPLEMENTATION.md`:

- **Verified Phase 3.4 Contracts Preserved Unchanged:**
  - `RecommendationsRepository`:
    - `getRecommendations({String? language, CancelToken? cancelToken})` → `RecommendationsResponse` (`language`, `label`, `results` of `RecommendedTrack`)
    - `getMixes({CancelToken? cancelToken})` → `RecommendationMixesResponse` (`mixes` of `CuratedMix` with `id`, `title`, `subtitle`, `songs`)
    - `getFeedback({CancelToken? cancelToken})` → `RecommendationFeedbackSummary` (`dismissedIds`, `moreLikeIds`, `lessLikeIds`, `items`, `deleted`)
    - `submitFeedback(RecommendationFeedbackRequest request, {CancelToken? cancelToken})` → `RecommendationFeedbackSummary`
    - `deleteFeedback(String providerId, {CancelToken? cancelToken})` → `RecommendationFeedbackSummary`
    - `getSimilarTracks(String providerSongId, {SimilarTracksQuery query, CancelToken? cancelToken})` → `SimilarTracksResponse` (`seedSong`, `items`, `results`, `reasons`, `similarContext`)
  - `AccountRepository` / `UserPreferences`: `SettingsData` (`smartQueueEnabled`, `autoplaySimilar`, `discoveryBalance`, `excludeRecentInSmartQueue`) and `RecommendationNotes` (`recentSearches`, `preferredGenres`, `preferredMoods`), plus `preferredLanguages` and `explicitContentEnabled`.
  - `AnalyticsRepository`: `getSummary({CancelToken? cancelToken})` → `AnalyticsSummary` (`qualifiedPlays`, `listeningMinutes`, `favoritesCount`, `savedAlbumsCount`, `followedArtistsCount`, `topLanguages`, `topArtists`).
- **Discrepancy Notes Handled Safely:**
  - `SimilarTracksResponse` may carry tracks in `items` (`List<RecommendedTrack>`) OR `results` + `reasons` (`List<NormalizedSong>` + `Map<String, String>`); `resolveSimilarRecommendedTracks()` normalizes both and deduplicates by `effectiveProviderId`.
  - `RecommendationsRepository.deleteFeedback` returns a summary whose `deleted: true` flag does not always re-list remaining IDs cleanly unless followed up; `RecommendationsCubit.removeFeedback` calls `deleteFeedback` and also adopts a refreshed `getFeedback()` summary (falling back to local summary pruning if a follow-up fetch fails).
  - `HomeFeedResponse.supportedLanguages` uses typed `List<SupportedLanguage>` (`code`, `label`), while `HomeCubit` already loads `personalized.recommendedForYou` from `/api/home/`. `Home` integrates `RecommendationsCubit`'s dismissed filtering, feedback actions, and curated mixes shelf without duplicating `/api/home/` fetches.
  - Because Phase 3.4 DTO containers (`RecommendationsResponse`, `CuratedMix`, `RecommendationFeedbackSummary`, `AnalyticsSummary`) intentionally omit `toJson()`, the Phase 3.8 offline cache storages serialize those models cleanly without altering any Phase 3.4 model files.

---

## 2. Phase Scope & Deliverables

### Files Added
- **Recommendations & Feedback**
  - `lib/features/recommendations/services/recommendations_cache_storage.dart` (`RecommendationsCacheSnapshot`, `RecommendationsCacheStorage`, `HiveRecommendationsCacheStorage`, `InMemoryRecommendationsCacheStorage`)
  - `lib/features/recommendations/cubit/recommendations_state.dart` (`RecommendationsStatus`, `resolveSimilarRecommendedTracks()`, `RecommendationsState`)
  - `lib/features/recommendations/cubit/recommendations_cubit.dart` (`RecommendationsCubit`)
- **Smart Queue**
  - `lib/features/playback/cubit/smart_queue_state.dart` (`SmartQueueStatus`, `SmartQueueState`)
  - `lib/features/playback/cubit/smart_queue_cubit.dart` (`SmartQueueCubit`)
- **Listening Analytics**
  - `lib/features/analytics/services/analytics_cache_storage.dart` (`AnalyticsCacheSnapshot`, `AnalyticsCacheStorage`, `HiveAnalyticsCacheStorage`, `InMemoryAnalyticsCacheStorage`)
  - `lib/features/analytics/cubit/analytics_state.dart` (`AnalyticsStatus`, `isAnalyticsSummaryEmpty()`, `AnalyticsState`)
  - `lib/features/analytics/cubit/analytics_cubit.dart` (`AnalyticsCubit`)
- **UI Pages & Sheets (`lib/Ui/`)**
  - `lib/Ui/recommendations_page.dart` (`RecommendationsPage`)
  - `lib/Ui/analytics_page.dart` (`AnalyticsPage`)
  - `lib/Ui/smart_queue_sheet.dart` (`showSmartQueueSheet`, `SmartQueueSheet`, `showSimilarTracksSheet`, `SimilarTracksSheet`)
- **Tests**
  - `test/features/recommendations/recommendations_cubit_test.dart`
  - `test/features/playback/smart_queue_cubit_test.dart`
  - `test/features/analytics/analytics_cubit_test.dart`
  - `test/features/recommendations_smart_queue_analytics_widgets_test.dart`
- **Documentation**
  - `PHASE_3_8_RECOMMENDATIONS_SMART_QUEUE_ANALYTICS_IMPLEMENTATION.md`

### Files Modified
- `lib/features/playback/bloc/player_event.dart` — Added `AppendSmartQueueTracksRequested(this.items)`.
- `lib/features/playback/bloc/player_bloc.dart` — Registered and implemented `_onAppendSmartQueueTracksRequested` to append deduplicated smart-queued tracks (`sourceContext: 'smart_queue'`) while preserving `currentIndex`, active playback, and manually queued items, and persisting queue state.
- `lib/app/di/injection.dart` — Registered `RecommendationsCacheStorage`, `AnalyticsCacheStorage`, `RecommendationsCubit`, `SmartQueueCubit`, and `AnalyticsCubit` (including test overrides and `close()` disposal in `onDispose`).
- `lib/app/bootstrap.dart` — Initialized Hive cache boxes `boycott_recommendations_cache` and `boycott_analytics_cache` and passed Phase 3.8 cubits into `BoycottAppScope`.
- `lib/app/app.dart` — Exposed `RecommendationsCubit`, `SmartQueueCubit`, and `AnalyticsCubit` via `BoycottAppScope`.
- `lib/Ui/home.dart` — Added Drawer navigation items for **Recommendations & Mixes** and **Listening Stats**, wired `RecommendationsCubit` to filter dismissed items and expose feedback actions on `Recommended For You`, and added the **Curated Mixes** shelf.
- `lib/Ui/player_page.dart` — Added the **Queue & Smart Queue** AppBar icon button (`showSmartQueueSheet`) and authenticated recommendation feedback / Find Similar menu options.
- `lib/Ui/song_list.dart` — Added `Find Similar` (`showSimilarTracksSheet`) to song context menus across normalized list views.
- `test/app/di/injection_test.dart` & `test/widget_test.dart` — Added DI registration/disposal and `BoycottAppScope` provider assertions for all Phase 3.8 cubits and caches.

---

## 3. Architecture Highlights

### Recommendations & Feedback (`RecommendationsCubit`)
- **Deduplication & Concurrency:** Deduplicates concurrent `loadRecommendations`, `loadMixes`, `loadFeedback`, and `loadSimilarTracks` requests; prevents duplicate concurrent feedback mutations per `providerId` via `pendingFeedbackIds`.
- **Optimistic Feedback & Rollback:** `submitFeedback` (`dismiss`, `more_like`, `less_like`) updates UI state immediately and restores the exact prior feedback summary and `mutationError` on failure; `removeFeedback` executes `DELETE /api/recommendations/feedback/<provider_id>/` and reconciles with refreshed backend state.
- **User-Scoped Offline Cache & Auth Isolation:** `RecommendationsCacheStorage` verifies `expectedUserId`; signing out or switching users cancels in-flight requests, clears cached snapshots, and resets state.
- **Playback Dispatch:** `playRecommendedTrack`, `playMix`, `playSimilarTrack`, and `addToQueue` dispatch typed `SetQueueRequested` / `AddToQueueRequested` events to `PlayerBloc`.

### Smart Queue (`SmartQueueCubit` & `PlayerBloc`)
- **Preference & Signal Integration:** Syncs `SettingsData`, `UserPreferences`, and `RecommendationNotes` via `AccountRepository.getPreferences()`, combines them with `RecommendationsCubit`'s dismissed/`more_like`/`less_like` feedback sets, active queue exclusion IDs, and locally tracked early-skip IDs (`skippedIds`).
- **Queue Integrity & Concurrency:** Prevents duplicate concurrent similarity fetches; `AppendSmartQueueTracksRequested` appends non-duplicate tracks without interrupting active playback or altering manually queued items. Supports both manual generation (`generateForCurrentTrack()`) and tail auto-triggering when `smartQueueEnabled` is active.
- **Settings Persistence:** `setSmartQueueEnabled`, `setAutoplaySimilar`, `setDiscoveryBalance`, and `setExcludeRecentInSmartQueue` persist updates via `AccountRepository.updatePreferences()`.

### Listening Analytics (`AnalyticsCubit`)
- **Strict Non-Fabrication:** Loads summary stats from `GET /api/analytics/summary/` and emits `AnalyticsStatus.empty` whenever metrics are zero and top-language / top-artist lists are empty.
- **Offline Fallback & Auth Isolation:** Falls back to user-scoped `AnalyticsCacheStorage` when offline, deduplicates concurrent `loadSummary()` requests, and wipes cached analytics on sign-out or user change.

---

## 4. Verification Summary

All checks were executed sequentially in `/app/applet` using Flutter 3.50.2 / Dart 3.14.2:

- **Formatting:** `dart format --output=none --set-exit-if-changed lib test` — passed (`Formatted 180 files (0 changed)`).
- **Static Analysis:** `flutter analyze --no-pub` — passed (`No issues found!`).
- **Focused Phase 3.8 & Wiring Suite:**
  `flutter test --no-pub test/features/recommendations test/features/analytics test/features/playback/smart_queue_cubit_test.dart test/features/recommendations_smart_queue_analytics_widgets_test.dart test/app/di/injection_test.dart test/widget_test.dart`
  — passed (`28/28` tests passed).
- **Full Test Suite:** `flutter test --no-pub` — passed (`180/180` tests passed).
- **Web Build:** `flutter build web --no-pub` — passed (`✓ Built build/web`; Wasm dry run succeeded).
- **Boundary Check:** `grep -rnE "jiosaavn\.com|lrclib|itunes\.apple|AudioPlayer" lib/features/recommendations lib/features/analytics lib/features/playback/cubit lib/Ui/recommendations_page.dart lib/Ui/analytics_page.dart` — confirmed zero third-party catalog/lyrics URLs and zero direct `AudioPlayer` usage inside Phase 3.8 cubits/services (only `AudioPlayer` dependency pass-through for UI navigation in `RecommendationsPage` and `AnalyticsPage`).
