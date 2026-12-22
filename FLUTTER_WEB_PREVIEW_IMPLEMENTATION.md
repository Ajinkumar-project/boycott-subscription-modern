# Flutter Web Preview — Implementation & Deployment Status

**Status:** **Built & served locally on port 3000** (`build/web` ready for AI Studio preview); external Vercel deployment still pending (`VERCEL_TOKEN` unset)  
**Scope:** Existing Flutter app compiled for Web (NO React rewrite). **Phase 4 has NOT been started.**  
**Production Backend:** `https://boycottsub-api.onrender.com` (no trailing `/api/`)

---

## 1. Web Architecture & `dart:io` Isolation

Static repository audit verified zero unguarded `dart:io` imports in Web-reachable code:

- Every `import 'dart:io';` exists strictly inside `*_io.dart` files or `boycott_media_audio_handler.dart`:
  - `lib/core/errors/network_error_classifier_io.dart`
  - `lib/core/storage/offline_media_storage_io.dart`
  - `lib/core/storage/public_media_exporter_io.dart`
  - `lib/features/playback/services/local_media_validator_io.dart`
  - `lib/features/playback/services/boycott_media_audio_handler.dart`
- Every IO implementation is gated behind conditional `if (dart.library.io)` exports/imports:
  - `lib/app/platform_bootstrap.dart` → `platform_bootstrap_io.dart` (the only importer of `boycott_media_audio_handler.dart`) / `platform_bootstrap_stub.dart` (`NoOpPlaybackMediaBridge`)
  - `lib/core/storage/public_media_exporter_factory.dart` → `public_media_exporter_io.dart` / `public_media_exporter_stub.dart`
  - `lib/core/storage/offline_media_storage_factory.dart` → `offline_media_storage_io.dart` / web stub
  - `lib/Downloads/download_lookup.dart` → `download_lookup_io.dart`
  - `lib/Downloads/song_pipeline_service.dart` → `song_pipeline_service_io.dart`

On Web:
- `BoycottMediaAudioHandler` and `AndroidPublicMediaExporter` are never compiled or instantiated.
- `activeMediaBridge` returns `NoOpPlaybackMediaBridge`.
- `PublicMediaExporter` uses the Web stub (`isSupported == false`), cleanly hiding/reporting Android-only `Music/Boycott Sub/` export.

---

## 2. Browser Authentication, Backend Config & Responsive UI

- **API configuration (`lib/core/config/app_config.dart`):** Reads `APP_ENV` and `API_BASE_URL` via `--dart-define`. In `production`, `API_BASE_URL` is strictly required, must use `https://`, must not point to localhost/loopback, and must not include trailing `/api/`, credentials, query strings, or fragments.
- **Browser session & cookies:**
  - `lib/core/storage/auth_credential_storage_factory.dart` & `auth_credential_storage_web.dart` select `WebAuthCredentialStorage` (delegating refresh token persistence to the backend's `HttpOnly` `boycott_refresh` cookie).
  - `lib/core/network/dio_adapter_factory_web.dart` configures `BrowserHttpClientAdapter(withCredentials: true)`.
  - `lib/core/network/auth_refresh_coordinator.dart` & `api_client.dart` pass `withCredentials: true` for Web requests.
- **Responsive playback UI:**
  - `lib/Ui/miniPlayer.dart` uses responsive `Padding`, `ConstrainedBox(maxWidth: 480)`, `Expanded`, buffering spinner, and `'Loading...'` text so it scales cleanly on desktop and mobile browser viewports.
  - `lib/Ui/player_page.dart` displays a buffering `CircularProgressIndicator` inside the play/pause button during `loading`/`buffering`.
- **Web branding & PWA metadata:**
  - `web/index.html`: Title `Boycott Sub`, updated description, `apple-mobile-web-app-title` set to `Boycott Sub`.
  - `web/manifest.json`: `name` / `short_name` `Boycott Sub`, `background_color: "#121212"`, `theme_color: "#a657f0"`, `display: "standalone"`.
- **SPA hosting config (`vercel.json`):**
  - `outputDirectory: "build/web"`
  - Rewrites `/(.*)` to `/index.html` for Flutter client-side routing.
  - Sets `Cache-Control: no-cache` on `/index.html` and `/flutter_service_worker.js`.

---

## 3. Build & Deployment Status (Honest Report)

| Step | Status | Details |
| --- | --- | --- |
| `dart:io` conditional import isolation | Verified statically | All IO files behind `if (dart.library.io)` |
| Web branding & `vercel.json` | Complete | Present in `/web/` and `/vercel.json` |
| Local `flutter build web --release` | **Succeeded (72.6s)** | Built `build/web` (`main.dart.js` 4.2 MB, `boycottsub-api.onrender.com` verified inside bundle) using `--release --no-pub --no-wasm-dry-run --no-source-maps -O1` with `DART_VM_OPTIONS="--old_gen_heap_size=1536"`. Disabling the default Wasm dry-run avoided the earlier 4.0 GiB container OOM. `.aistudio/build.mjs` updated with the same safe flags. |
| AI Studio preview server (port 3000) | **Verified HTTP 200** | `.aistudio/dev-server.mjs` serves `/`, `/main.dart.js`, `/flutter_bootstrap.js`, `/manifest.json`, and client-side SPA fallback routes with HTTP 200. |
| Automated headless browser smoke test | **Not run** | No `chromium`/`google-chrome` installed in container; please test in your browser via the AI Studio preview URL. |
| Git push to GitHub | **Not run** | No `GITHUB_TOKEN` / `GH_TOKEN` in environment and no `.git` directory in `/app/applet`. |
| Vercel deployment / preview URL | **Not deployed** | No `VERCEL_TOKEN` and no `vercel` CLI installed. **No live preview URL exists yet.** |
| Existing GitHub Actions `Build Web` job | Needs dart-defines | `.github/workflows/flutter-ci.yml` lines 183–184 currently run `flutter build web` without `--release` or production `--dart-define` flags (preserved unchanged per scope). |

---

## 4. Exact Commands to Build & Deploy Elsewhere / in CI

Once pushed to `main` (and after running `flutter pub get` so `pubspec.lock` updates `audio_service` to `direct main`):

```bash
# Build release Flutter Web bundle against production backend
flutter build web --release \
  --dart-define=APP_ENV=production \
  --dart-define=API_BASE_URL=https://boycottsub-api.onrender.com

# Deploy built SPA with Vercel CLI (uses vercel.json at repo root)
npx vercel deploy --prebuilt --prod
```

*(Optionally, update the `Build Web (Ubuntu)` job in `.github/workflows/flutter-ci.yml` to pass `--release --dart-define=APP_ENV=production --dart-define=API_BASE_URL=https://boycottsub-api.onrender.com` and upload `build/web` as an artifact, after verifying Android CI stays green.)*

---

## 5. Browser Validation Required After Deployment

1. **CORS & Cookie Auth:** Confirm `https://boycottsub-api.onrender.com` allows the deployed preview origin with `Access-Control-Allow-Credentials: true` and issues `boycott_refresh` with `SameSite=None; Secure` (required for cross-origin preview domains).
2. **Login / Refresh / Logout:** Test sign-in, page reload session persistence, and sign-out in Chrome/Safari/Firefox.
3. **Streaming Playback & Skip:** Verify audio streams start reliably (respecting browser autoplay policy), play/pause stays synchronized, and skipping stops the previous track immediately.
4. **Responsive Layout:** Verify `Miniplayer`, `PlayerPage`, library, and downloads screens at desktop (`1280px+`) and mobile (`390px`) widths.
5. **Android-Only Features:** Verify public `Music/Boycott Sub/` export is gracefully unavailable on Web with no crashes or broken UI.
