# Phase 3.13 — Stage 1: Flutter Web Completion & Full Verification

**Repository:** `Ajinkumar-project/boycott-subscription-modern`  
**Branch:** `main`  
**Toolchain:** Flutter `3.50.2` / Dart `3.14.2`  
**Production Backend Origin:** `https://boycottsub-api.onrender.com` (prefix `/api/` appended by client)  
**Stage Status:** Stage 1 Web completion & automated verification complete. Android finalization and Phase 4 have **not** been started.

---

## 1. Environment & Git Status

- **Workspace:** Restarted clean container (4.0 GiB RAM / 0 swap); Flutter `3.50.2` and Dart `3.14.2` installed in `/tmp/flutter` with Web pre-cached.
- **Git / CI status:** No `.git` directory and no GitHub/Vercel CLI tokens (`GITHUB_TOKEN`, `GH_TOKEN`, `VERCEL_TOKEN`) exist in this workspace. All edits remain local in `/app/applet` and were **not** committed or pushed to GitHub. No remote CI run was triggered from this environment.
- **Browser automation:** No Chromium/Chrome/Playwright runtime is available in this container; responsive layout and interaction verification ran via `flutter test` widget tests across all four required viewports, and live serving/proxying was verified via `curl`.
- **Preserved files (untouched):**
  - `PHASE_3_13_ANDROID_DEVICE_VALIDATION.md`
  - `PHASE_3_13_ANDROID_BUGFIX_IMPLEMENTATION.md`
  - `FLUTTER_WEB_PREVIEW_IMPLEMENTATION.md`
  - `.github/workflows/flutter-ci.yml`
  - Android runtime fixes (`haltForTrackChange`, `boycott_sub/public_media_export`, `AudioServiceActivity`)
  - Web preview proxy/build config (`.aistudio/dev-server.mjs`, `.aistudio/build.mjs`, `vercel.json`, `lib/app/bootstrap.dart`)

---

## 2. Audit Findings

- **Platform isolation:** Strict `dart:io` isolation across `lib/` (5 IO-only files gated behind `if (dart.library.io)`).
- **Backend integration:** Production origin `https://boycottsub-api.onrender.com` preserved with client-side `/api/` prefix, `withCredentials: true` cookie auth on Web, and `NetworkLogSanitizer` active. No hardcoded legacy JioSaavn/LRCLIB API URLs in `lib/`.
- **Systemic latent hazard (reported, not mass-refactored):** `29` remaining occurrences of `late final Future` exist across 15 files outside `DownloadsCubit`:
  - `lib/features/auth/cubit/auth_cubit.dart` (7)
  - `lib/features/recommendations/cubit/recommendations_cubit.dart` (4)
  - `lib/features/playlists/cubit/playlists_cubit.dart` (2)
  - `lib/features/playback/cubit/smart_queue_cubit.dart` (2)
  - `lib/features/home/cubit/home_cubit.dart` (2)
  - `lib/features/catalog/cubit/provider_playlist_detail_cubit.dart` (2)
  - `lib/features/catalog/cubit/artist_detail_cubit.dart` (2)
  - `lib/features/settings/cubit/settings_cubit.dart` (1)
  - `lib/features/search/cubit/search_cubit.dart` (1)
  - `lib/features/library/cubit/library_cubit.dart` (1)
  - `lib/features/history/cubit/history_cubit.dart` (1)
  - `lib/features/catalog/cubit/song_detail_cubit.dart` (1)
  - `lib/features/catalog/cubit/album_detail_cubit.dart` (1)
  - `lib/features/analytics/cubit/analytics_cubit.dart` (1)
  - `lib/core/network/auth_refresh_coordinator.dart` (1)
  
  If a collaborator throws synchronously before the first `await`, these follow the same `LateInitializationError` pattern fixed in `DownloadsCubit.loadOfflineLibrary()`.
- **Backend CORS / Origin behavior:** Direct cross-origin browser calls from AI Studio preview origins to `https://boycottsub-api.onrender.com` are blocked by missing `Access-Control-Allow-Origin` and `403 FORBIDDEN_ORIGIN` on `POST /api/auth/token/refresh/`. The AI Studio preview server (`.aistudio/dev-server.mjs`) resolves this via a same-origin `/api/*` proxy when built with `--dart-define=WEB_SAME_ORIGIN_PROXY=true`. Direct non-proxied deployments (e.g., Vercel) require adding the deployed origin to the Django backend's CORS and trusted-origin allowlist.
- **Routing limitation:** Navigation uses imperative `MaterialPageRoute` / `Navigator.push` without named URL routes or `go_router`, so browser refresh returns to `/` and sub-screen URLs do not update in the address bar.

---

## 3. Fixes Implemented & Confirmed

### Previously implemented Web fixes (verified intact on disk)
1. `lib/Ui/account_page.dart`: Safe avatar rendering (`ClipOval` + `Image.network` `errorBuilder` + `fallbackAvatar`) and empty display name/email guard.
2. `lib/app/app.dart`: Application title `'Boycott Sub'` with explicit light and dark themes.
3. `lib/core/storage/offline_media_storage_web.dart`: Full audio container MIME mapping (`mp3`, `flac`, `ogg`/`opus`, `wav`, `webm`, `m4a`/`mp4`/`aac`).
4. `lib/features/playback/services/audio_playback_driver.dart`: User-friendly mapping for browser autoplay `NotAllowedError`.
5. `lib/Ui/player_page.dart`: Shuffle, Repeat, and Volume controls (with mute toggle and `Slider`) wired to existing `PlayerBloc` events (`ShuffleToggled`, `RepeatModeCycled`, `VolumeChanged`).
6. `test/app/web_completion_and_responsive_test.dart`: 22-case Web runtime + responsive viewport audit.

### Fixes completed in this resumed session
1. **`lib/features/downloads/cubit/downloads_cubit.dart` (`loadOfflineLibrary`)**
   - **Root cause:** Dart executes an `async` function body synchronously until the first `await`. If `cleanupOrphanedStagingFiles()`, `listOfflineTracks()`, or `computeTotalSizeBytes()` threw synchronously, the `finally` block ran before `late final Future<void> future` was assigned, triggering `LateInitializationError: Local 'future' has not been initialized.`.
   - **Fix:** Replaced `late final Future<void> future` with an explicit `Object? _inFlightLoadToken` identity token and local `Future<void> runLoad() async { ... }` function so `finally` safely clears `_inFlightLoad` even on synchronous throws before the first `await`.
2. **`test/features/downloads/downloads_cubit_test.dart`**
   - Added regression test: `loadOfflineLibrary handles synchronous throws before first await without LateInitializationError and retries cleanly` (`_SyncThrowingCoordinator` + `_StubOfflineStorage`).
3. **`test/app/web_completion_and_responsive_test.dart`**
   - Completed test stubs for `_FakeDownloadCoordinator` (`cleanupOrphanedStagingFiles`, `listOfflineTracks`, `computeTotalSizeBytes`), `_NoOpTelemetry` (privacy and telemetry callbacks), `_FakePipeline.offlineStorage`, and `_NoopOfflineStorage.hasTrackByTitle`.
   - Moved `playerBloc.close()` and `handler.dispose()` into `addTearDown(...)` so cleanup runs in the real async zone instead of hanging inside `FakeAsync`.
4. **`test/features/playback/player_widgets_test.dart`**
   - Updated `PlayerPage` slider expectation from `findsOneWidget` to `findsNWidgets(2)` (seek slider + new volume slider) and verified the seek slider remains disabled (`onChanged == null`) when duration is `Duration.zero`.

---

## 4. Verification Results

All commands were executed separately against `/app/applet` (without piping `flutter test` to `head`):

| Check | Command / Scope | Result |
| --- | --- | --- |
| Formatting | `dart format --output=none --set-exit-if-changed lib test` | **PASS** — 205 files formatted (0 changed); edited test files re-checked (0 changed) |
| Static Analysis | `flutter analyze --no-pub` | **PASS** — `No issues found!` (34.2s) |
| Focused DownloadsCubit Tests | `test/features/downloads/downloads_cubit_test.dart` | **PASS** — 7/7 passed (incl. new regression test) |
| Focused Web & Responsive Tests | `test/app/web_completion_and_responsive_test.dart` | **PASS** — 22/22 passed (`1440x900`, `1280x800`, `768x1024`, `390x844`) |
| Focused Player Widgets Tests | `test/features/playback/player_widgets_test.dart` | **PASS** — 5/5 passed |
| Full Test Suite | `flutter test --no-pub --concurrency=1 --timeout=30s -r compact` | **PASS** — **276/276 passed** (03:15) |
| Release Web Build | `DART_VM_OPTIONS="--old_gen_heap_size=1536" flutter build web --release --no-pub --no-wasm-dry-run --no-source-maps -O1 --dart-define=APP_ENV=production --dart-define=API_BASE_URL=https://boycottsub-api.onrender.com --dart-define=WEB_SAME_ORIGIN_PROXY=true` | **PASS** — built `build/web` in 125.8s (`main.dart.js` 4.2M, `flutter_bootstrap.js` 14K, `index.html` 3.1K, `manifest.json` 996 B) |

### Responsive Viewport Matrix (`test/app/web_completion_and_responsive_test.dart`)
- **Viewports tested:** `1440x900`, `1280x800`, `768x1024`, `390x844`
- **Screens & controls verified with zero layout/runtime exceptions:**
  - `AccountPage` (empty name/email fallback avatar `?`)
  - `LoginPage` & `RegisterPage`
  - `PlayerPage` (Shuffle, Repeat, Mute/Volume controls & state updates)
  - `Miniplayer` & `DownloadsPage` (Browser IndexedDB banner shown, Android public export button hidden)
  - `SettingsPage` (Web platform capabilities)

---

## 5. Live Preview & Proxy Verification

After restarting the dev server serving `build/web`:

- **Development Preview URL:** `https://ais-dev-too4adtv2ajhqsy5ktrbfp-768570797567.asia-east1.run.app`
- **Shared Preview URL:** `https://ais-pre-too4adtv2ajhqsy5ktrbfp-768570797567.asia-east1.run.app`
- **Vercel:** Not deployed (no `VERCEL_TOKEN` or Vercel CLI configured).

Local endpoint checks against `http://127.0.0.1:3000`:
- `GET /` → `HTTP 200`
- `GET /main.dart.js` → `HTTP 200`
- `GET /flutter_bootstrap.js` → `HTTP 200`
- `GET /manifest.json` → `HTTP 200`
- `GET /some-client-route` → `HTTP 200` (SPA fallback)
- `GET /api/health/` → Initial wake-up returned `HTTP 502` (Render cold start); immediate retry returned `HTTP 200 {"status":"ok","database":"connected"}`
- `POST /api/auth/token/refresh/` with `Origin: http://127.0.0.1:3000` → `HTTP 401 {"error":{"code":"NO_REFRESH_TOKEN",...}}` (same-origin accepted by proxy)
- `POST /api/auth/token/refresh/` with `Origin: https://evil.example` → `HTTP 403 {"error":{"code":"FORBIDDEN_ORIGIN",...}}` (cross-origin rejected)

---

## 6. Remaining Issues & Limitations

1. **Cold starts on Render:** First request after idle can briefly return `502` before the backend wakes up.
2. **Direct Web hosting CORS/origin allowlist:** Non-proxied hosts (such as Vercel) require adding their origins to the Django backend's CORS and trusted-origin settings.
3. **Browser URL routing:** Imperative `Navigator.push` means browser reload returns to `/` and sub-pages do not have bookmarkable URLs.
4. **Latent `late final Future` pattern:** 29 other occurrences remain in other cubits/coordinators (listed in Section 2); deferred until scoped for refactor.
5. **No real browser E2E run here:** Real audio playback, cookie persistence, and IndexedDB storage across reloads could not be driven headlessly inside this container due to lack of Chromium/Playwright.
6. **Git push pending:** Changes are verified locally only; no `.git` repo or GitHub credentials are present to commit/push.
