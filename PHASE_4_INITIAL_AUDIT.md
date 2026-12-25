# Phase 4 Initial Audit — Cross-Platform Integration & Release Readiness

**Repository:** `Ajinkumar-project/boycott-subscription-modern` (local workspace snapshot; no `.git` directory present in container, so remote `main` HEAD SHA could not be fetched directly)  
**Target Toolchain:** Flutter `3.50.2` / Dart `3.14.2` (pinned in `.github/workflows/flutter-ci.yml`; local container has Flutter `3.50.4` / Dart `3.14.4`)  
**Confirmed Backend:** `https://boycottsub-api.onrender.com` (prefix `/api/`)  
**Scope:** Step 1 read-only repository audit. **No application source code, platform configs, or tests were modified.**

---

## 1. Executive Classification Summary

| Area | Classification | Key Finding |
| --- | --- | --- |
| Phase 3 modular architecture & DI | **Verified working** | Clean `lib/core/` + `lib/features/` separation wired via `ServiceLocator` (`lib/app/di/injection.dart`); 208 files across `lib/` and `test/`; 43 test files; 292/292 tests passing in prior run. |
| External provider removal (JioSaavn / LRCLIB) | **Verified working** | Zero matches in `lib/` for `jiosaavn.com`, `saavn.me`, `saavncdn`, `lrclib`, `musixmatch`, or `genius.com`. Lyrics and streams route strictly through Django `/api/`. |
| API client, errors & logging redaction | **Verified working** | `ApiClient` enforces trailing slashes, HTTPS in production, timeouts (15s/30s/30s), `AppFailureMapper`, and `RedactingLogInterceptor` (disabled in production by default) using `NetworkLogSanitizer` to mask `Authorization`, `Cookie`, `Set-Cookie`, CSRF headers, JWTs, passwords, and `?st=` tickets. Zero raw `print(`/`debugPrint(` calls in `lib/`. |
| Auth & token refresh (native & Web) | **Verified working / Requires production validation** | Single-flight `AuthRefreshCoordinator` + `AuthInterceptor` replay eligible 401s once; native stores refresh tokens via `flutter_secure_storage`; Web delegates strictly to `HttpOnly` `boycott_refresh` cookie (`withCredentials: true`, zero `localStorage` tokens). Cross-origin CORS/CSRF, `SameSite` cookie attributes, and `FORBIDDEN_ORIGIN` require live production verification. |
| Stream ticket (`?st=`) recovery | **Verified working / Requires production validation** | `PlayerBloc` proactively refreshes remote `?st=` tickets after long pauses (900s TTL reference) and retries on HTTP 401 while preserving position. Live Render streaming range requests (`206`) and exact backend ticket TTL require production verification. |
| Background audio & media controls | **Verified working (mobile) / Needs improvement (interruptions) / Missing (desktop)** | Android & iOS initialize `AudioService.init` with `BoycottMediaAudioHandler`, `FOREGROUND_SERVICE_MEDIA_PLAYBACK`, `POST_NOTIFICATIONS`, and `UIBackgroundModes: audio`. Explicit `audio_session` interruption/`becomingNoisy` handling is not yet wired in Dart. Desktop (Windows/Linux) lacks a `just_audio` desktop backend plugin. |
| Offline downloads, SAF destination & `.lrc` sidecars | **Verified working / Requires device validation** | Private storage (`<app_support>/offline_media/` on native; IndexedDB/Hive on Web), configurable Download Song Path (`Music/Boycott Sub` default + Android SAF custom folder), auto-save with paired `.lrc`, `DownloadFilenameSanitizer`, and collision-safe `(2)` naming are implemented. Physical Android validation of SAF & Kotlin changes is still pending. |
| Settings & preference persistence | **Verified working** | `PreferencesStorage` (Hive `settings` box) persists non-sensitive preferences including `download_destination_*`; dropdown guards (`AccentColorMapper.resolveSafeArgb`, `_safeDropdownValue`) prevent assertion crashes. |
| CI build consistency | **Needs improvement** | In `.github/workflows/flutter-ci.yml`, only `build_android` passes `--dart-define=APP_ENV=production --dart-define=API_BASE_URL=https://boycottsub-api.onrender.com`. `build_web`, `build_windows`, `build_linux`, `build_macos`, and `build_ios` run bare `flutter build ...` and default to `development` (`http://localhost:8000`). |
| Release identifiers, metadata & signing | **Needs improvement** | All 5 native platforms still use placeholder `com.example.*` identifiers (and `com.example.boycott_subscription.channel.audio` notification channel ID). `ios/Runner/Info.plist` display name is `"Boycott Subscription"` vs `"Boycott Sub"`. `pubspec.yaml` description is `"A new Flutter project."`. Owner-provided production signing keystore/provisioning profiles are required for store releases. |
| Dependencies & unused packages | **Needs improvement** | `flutter_cache_manager` (`^3.4.1`) is unused in `lib/`. `just_audio_background` (`^0.0.1-beta.17`) is a beta package only imported for `MediaItem` (already provided by `audio_service`). Several direct packages (`dio`, `audio_service`, `flutter_bloc`, `just_audio`, `material_ui`, `path_provider`) have minor/patch updates available; `hive`/`hive_flutter` are older v2 packages. |
| Web accessibility & responsive UI | **Needs improvement** | `web/index.html` sets `maximum-scale=1.0, user-scalable=no` (blocks pinch-to-zoom). `lib/Ui/` has `0` explicit `Semantics(` widgets (relies on 40+ `tooltip:` properties). Full multi-breakpoint sweep needed in Step 5. |
| Desktop platform permissions & entitlements | **Needs improvement / Missing** | `macos/Runner/Release.entitlements` enables `app-sandbox` and `network.client` (no `network.server`, good), but `flutter_secure_storage` macOS Keychain access/entitlements and desktop playback/media controls need verification. Windows/Linux require a desktop audio backend (`PlatformCapabilities.requiresDesktopAudioBackend == true`). |
| Local platform build toolchains | **Requires production or CI validation** | Container has no JDK, Gradle, `kotlinc`, Android SDK, Windows, Linux GTK, macOS, or iOS toolchains. Only Web release build (`build/web`) and Dart/Flutter tests run locally; native builds require GitHub Actions CI. |

---

## 2. Detailed Findings by Audit Domain

### A. Phase 3 Modules, API Integration & Auth (`Steps 1–2`)

- **Verified working**
  - All API paths live in `lib/core/constants/api_constants.dart` matching the documented `/api/` Django REST contract (trailing slashes enforced by `AppConfig.buildApiUri`).
  - `AppConfig.validated` strictly requires HTTPS and forbids loopback hosts and embedded credentials in `production` builds.
  - `ApiClient` maintains separate primary and refresh `Dio` instances (`connectTimeout: 15s`, `receiveTimeout: 30s`, `sendTimeout: 30s`), avoiding recursive refresh loops.
  - `AuthRefreshCoordinator` uses a single-flight lock (`_inFlightRefresh`) so concurrent 401s share one `/api/auth/token/refresh/` request, extracts `boycott_refresh` from `Set-Cookie` headers on native, and clears local session state on `AuthenticationFailure`.
  - `AuthCredentialStorage` stores refresh credentials in OS secure storage (`flutter_secure_storage`: Android Keystore, iOS/macOS Keychain with `first_unlock_this_device`, Windows DPAPI, Linux libsecret) on native, and delegates strictly to browser-managed `HttpOnly` cookies on Web (`WebAuthCredentialStorage`, `BrowserHttpClientAdapter(withCredentials: true)`).
  - `AuthCubit` prevents stale race conditions with `_authEpoch` and `CancelToken`s, preserves native refresh credentials on transient network failures (`AuthSessionUnavailable`), and clears local session state on explicit logout even when offline.
  - `PlaybackSourceResolver` resolves local offline media first (non-destructively validating readability without deleting corrupt files) and refreshes remote `?st=` tickets via `refreshRemoteTicket()`.
  - `PlayerBloc` tracks `_consecutive401RecoveryCount` (`maxTicketRefreshAttempts`), proactively refreshes remote tickets after long pauses (`900s` TTL reference), and resets counters once playback advances.
  - `LyricsCubit` checks offline sidecars before calling `GET /api/songs/<id>/lyrics/` and never contacts external lyrics APIs.
  - Zero `TODO`, `FIXME`, `HACK`, or `UnimplementedError` occurrences in `lib/`, `android/app/src/`, or `ios/Runner/`.
- **Needs improvement**
  - `bootstrap.dart` enables `WEB_SAME_ORIGIN_PROXY` via `--dart-define=WEB_SAME_ORIGIN_PROXY=true` to resolve `apiBaseUrl` from `Uri.base.origin`. Confirm whether production Web deployment (`vercel.json` currently has only SPA rewrites to `/index.html`, no `/api/` proxy rewrite) uses direct HTTPS CORS calls to `https://boycottsub-api.onrender.com` or a same-origin proxy.
- **Requires production or device validation**
  - Live Render backend behavior for:
    - `boycott_refresh` `Set-Cookie` flags (`HttpOnly`, `Secure`, `SameSite`, `Path=/api/auth/`).
    - `CORS_ALLOWED_ORIGINS` and `is_trusted_origin` enforcement (`403 FORBIDDEN_ORIGIN`) for production Web origin(s).
    - Exact signed `?st=` stream ticket TTL (currently owner-supplied `900s` reference, PDF states "short-lived").
    - Cold-start latency on Render free/sleep tiers against `connectTimeout: 15s` / `receiveTimeout: 30s`.
    - End-to-end CSRF assumptions if backend enables `CSRF_TRUSTED_ORIGINS` on cookie endpoints (`NetworkLogSanitizer` already redacts `x-csrftoken`/`x-csrf-token`).

---

### B. Cross-Platform Audio, Background Controls & Storage (`Step 3`)

| Platform | Background Audio & Controls | Offline Audio & `.lrc` Storage | Export / Custom Folder | Capability Gating | Status |
| --- | --- | --- | --- | --- | --- |
| **Android** | `AudioService.init` + `BoycottMediaAudioHandler` + `FOREGROUND_SERVICE_MEDIA_PLAYBACK` + `MediaButtonReceiver` + `POST_NOTIFICATIONS` | `<app_support>/offline_media/` (real files + `.lrc` + `.metadata.json` + read-only legacy scan) | `Music/Boycott Sub` default (MediaStore) + SAF custom folder (`ACTION_OPEN_DOCUMENT_TREE`) with auto-save & filename sanitization | `supportsHardwareEqualizer`, `supportsSkipSilence`, `supportsMediaStoreExport` = `true` | **Verified in code/tests; Kotlin/APK build & device retest pending** |
| **iOS** | `UIBackgroundModes: audio` + `AudioService.init` | `<app_support>/offline_media/` (app-private files + `.lrc`) | Private library only (`supportsMediaStoreExport = false`) | EQ/skipSilence/crossfade gated `false` | **Needs CI build (`--no-codesign`) & runtime validation** |
| **Web** | Browser `<audio>` via `just_audio`; no native background service | Hive/IndexedDB (`hasNativeFilesystemGuarantees = false`; `data:` URI playback) | Unsupported stub (`UnsupportedPublicMediaExporter`, zero `dart:io`) | EQ/skipSilence/crossfade/MediaStore gated `false` | **Web release build verified locally (`build/web`)** |
| **macOS** | No `audio_service` desktop media bridge (`NoOpPlaybackMediaBridge`) | `<app_support>/offline_media/` | Private library only | EQ/skipSilence/crossfade gated `false` | **Needs CI build & sandbox/Keychain validation** |
| **Windows** | No `audio_service` desktop bridge; **missing `just_audio_media_kit` desktop audio backend** | `<app_support>/offline_media/` | Private library only | `requiresDesktopAudioBackend = true`; EQ/skipSilence/crossfade `false` | **Missing desktop audio backend; needs CI build** |
| **Linux** | No `audio_service` desktop bridge; **missing `just_audio_media_kit` desktop audio backend** | `<app_support>/offline_media/` | Private library only | `requiresDesktopAudioBackend = true`; EQ/skipSilence/crossfade `false` | **Missing desktop audio backend; needs CI build** |

- **Needs improvement**
  - **Audio interruptions & `becomingNoisy`:** `audio_session` (`0.2.2` transitive) is not explicitly configured in `lib/features/playback/` for phone calls, transient audio ducking, or headphone disconnect (`becomingNoisy`). Relying solely on `just_audio` defaults should be audited and tightened in Phase 4 implementation.
  - **Queue persistence:** `HivePlaybackQueueStorage` persists queue state and restores via `RestoreSavedQueueRequested` at startup (`lib/app/bootstrap.dart`), which is solid.
  - **Crossfade:** Explicitly disabled across all platforms (`supportsCrossfade => false`, single-player `just_audio` 0.10.5).
  - **Legacy code cleanup opportunity:** `lib/Downloads/song_pipeline_service_io.dart` still imports `flutter_taglib` and `media_store_plus`, and `platform_bootstrap_io.dart` initializes `MediaStore` even though the active Android export path runs through `MainActivity.kt` MethodChannel. Confirm whether legacy callers remain before touching.

---

### C. Security & Release Readiness (`Step 4`)

- **Verified working**
  - **Zero hardcoded secrets or API keys** in `lib/`, `android/`, `ios/`, `web/`, `macos/`, `linux/`, or `windows/`.
  - **Android manifest hardening:** `android:allowBackup="false"`, `android:usesCleartextTraffic="false"`, zero broad storage permissions (`READ_EXTERNAL_STORAGE`, `WRITE_EXTERNAL_STORAGE`, `MANAGE_EXTERNAL_STORAGE`).
  - **Android signing safety:** `android/app/build.gradle.kts` validates `android/key.properties` if present (throwing clear errors if keys/file are missing) and never commits keystore files.
  - **Token & stream-ticket redaction:** `NetworkLogSanitizer` masks `authorization`, `cookie`, `set-cookie`, `x-csrftoken`, `x-csrf-token`, `password`, `access`, `refresh`, `token`, `boycott_refresh`, `st`, and `stream_url` query params. `enableHttpLogging` defaults to `false` in `production`.
  - **macOS Release entitlements:** Minimal (`app-sandbox` + `network.client`, without `cs.allow-jit` or `network.server`).
- **Needs improvement**
  - **Placeholder identifiers across all platforms:**
    - Android: `applicationId` / `namespace` = `com.example.boycott_subscription`; notification channel ID = `com.example.boycott_subscription.channel.audio`.
    - iOS: `PRODUCT_BUNDLE_IDENTIFIER` = `com.example.boycottSubscription`; `CFBundleDisplayName` = `Boycott Subscription` (mismatch with `"Boycott Sub"`).
    - macOS: `PRODUCT_BUNDLE_IDENTIFIER` = `com.example.boycottSubscription`; `PRODUCT_COPYRIGHT` = `Copyright © 2025 com.example.`.
    - Linux: `APPLICATION_ID` = `com.example.boycott_subscription`; `BINARY_NAME` = `boycott_subscription`.
    - Windows: `CompanyName` = `com.example`; `ProductName` / `FileDescription` = `boycott_subscription`.
  - **Placeholder package metadata:** `pubspec.yaml` has `description: "A new Flutter project."` and `version: 1.0.0+1`.
  - **Android release signing fallback:** `buildTypes.release` currently falls back to `debug` signing when `android/key.properties` is absent (safe for CI verification builds, must NOT be used for store distribution).
  - **Web CSP / security headers:** `vercel.json` sets `Cache-Control: no-cache` for `/index.html` and `/flutter_service_worker.js`, but does not define security headers (`X-Content-Type-Options`, `Referrer-Policy`, `X-Frame-Options`).
- **Missing / Owner-provided values required for store release**
  - Final production reverse-DNS app/bundle identifier (e.g., `com.<owner>.boycottsub`) for Android, iOS, macOS, and Linux.
  - Android release keystore + `android/key.properties` (`storeFile`, `storePassword`, `keyAlias`, `keyPassword`).
  - Apple Developer Team ID, iOS provisioning profile/signing certificate, and macOS notarization/signing credentials.
  - Windows code-signing certificate / installer metadata (if distributing outside sideloading).
  - Privacy Policy / Terms URLs & App Store / Play Store metadata (`description`, copyright holder name).
- **Dependencies (`flutter pub outdated`)**
  - **Unused direct dependency:** `flutter_cache_manager: ^3.4.1` (0 references in `lib/`).
  - **Beta/redundant direct dependency:** `just_audio_background: ^0.0.1-beta.17` (only imported for `MediaItem` in `boycott_audio_handler.dart` and `audio_playback_driver.dart`; `audio_service` is already directly depended on and initialized via `AudioService.init`).
  - **Upgradable direct deps (minor/patch):** `audio_service` (`0.18.18 → 0.18.19`), `dio` (`5.9.0 → 5.11.1`), `flutter_bloc` (`9.1.1 → 9.1.4`), `just_audio` (`0.10.5 → 0.10.6`), `material_ui` (`1.13.0 → 1.14.0`), `path_provider` (`2.1.5 → 2.1.7`), `flutter_native_splash` (`2.4.7 → 2.4.8`), `cupertino_icons` (`1.0.8 → 1.0.9`; major `2.0.0` available).
  - **Obsolete/legacy ecosystem note:** `hive: ^2.2.3` / `hive_flutter: ^1.1.0` work across all 6 platforms today, but upstream Hive v2 is unmaintained; keep in Phase 4 unless migration is explicitly approved to avoid unnecessary risk.

---

### D. Responsive UI & Accessibility (`Step 5`)

- **Verified working**
  - Existing Stitch-based UI screens (`lib/Ui/`, 23 files) already pass the 22-case Web responsive audit (`test/app/web_completion_and_responsive_test.dart`) and feature widget tests.
  - Dark/light theme switching and accent color mapping (`AccentColorMapper`) are unified across Drawer, `SettingsPage`, and app root.
- **Needs improvement**
  - `web/index.html` line 34 sets `maximum-scale=1.0, user-scalable=no`, blocking pinch-to-zoom accessibility on mobile browsers.
  - Zero explicit `Semantics(` wrappers in `lib/Ui/` (40+ `tooltip:` properties exist on `IconButton`s, which helps, but custom tap targets/sliders/album tiles should be checked for screen-reader labels).
  - Perform focused mobile/tablet/desktop visual/layout check in Step 5 to catch any verified overflow, clipping, spacing, empty/error state, or theme contrast defects without redesigning working screens.

---

### E. Tests & CI Configuration (`Step 6`)

- **Verified working**
  - 43 test files covering config, errors, networking, auth, platform capabilities, offline storage, download UX, lyrics/LRC, playback engine, telemetry, home/search/catalog, library/playlists/history, recommendations/smart queue, analytics, settings, support reports, and Web responsive layout.
  - Prior full suite run: **292/292 passed** (`flutter test --no-pub --concurrency=1 --timeout=30s`).
  - Formatting & static analysis clean (`dart format`: 208 files, 0 changed; `flutter analyze`: `No issues found!`).
  - Local Web release build passed (`build/web/index.html` 3.1K, `build/web/main.dart.js` 4.2M using `.aistudio/build.mjs` memory-bounded flags).
- **Needs improvement**
  - `.github/workflows/flutter-ci.yml` missing production `--dart-define` flags on `build_web`, `build_windows`, `build_linux`, `build_macos`, and `build_ios`.
  - No `build_android` release-compile smoke check (debug APK only).
  - Web CI build does not assert `--no-wasm-dry-run` or check for broken assets/output size if needed.

---

## 3. Proposed Phase 4 Implementation Plan (Awaiting Approval)

After your review and approval, I recommend executing in small, testable stages:

1. **Stage 4A — CI & Release Metadata Hardening (low risk)**
   - Add `--dart-define=APP_ENV=production --dart-define=API_BASE_URL=https://boycottsub-api.onrender.com` to Web, Windows, Linux, macOS, and iOS jobs in `.github/workflows/flutter-ci.yml` (keeping Android's existing retry/checksum/upload logic intact).
   - Update `pubspec.yaml` description, align iOS `CFBundleDisplayName` to `"Boycott Sub"`, fix `web/index.html` viewport accessibility (`user-scalable=no`), and add basic security headers to `vercel.json`.
   - Document owner-required identifiers/signing values without inventing credentials (do **not** change `applicationId`/`bundleId` until you confirm your final reverse-DNS ID).
2. **Stage 4B — Audio Interruption & Dependency Cleanup**
   - Add explicit `audio_session` configuration and interruption/`becomingNoisy` pause/resume handling in the playback driver layer (plus focused unit tests).
   - Replace `just_audio_background` `MediaItem` imports with `audio_service`'s `MediaItem` and remove unused `flutter_cache_manager` (verify no regressions via `flutter analyze` and full tests).
   - Keep Windows/Linux desktop audio backend (`just_audio_media_kit`) clearly scoped: confirm whether you want to add it in this phase (note: requires native C/mpv/libmpv CI deps on Windows/Linux).
3. **Stage 4C — Targeted Accessibility & Responsive Polish**
   - Audit and fix only verified overflow/clipping/contrast/theme/label defects across mobile, tablet, and desktop breakpoints in `lib/Ui/`.
   - Add targeted `Semantics` labels where icons/controls lack clear screen-reader names.
4. **Stage 4D — Verification & Final Phase 4 Reports**
   - Run `dart format`, `flutter analyze`, complete `flutter test`, and Web release build locally.
   - Produce `PHASE_4_IMPLEMENTATION_REPORT.md` and `PHASE_4_PLATFORM_VERIFICATION.md` (with CI matrix commands/status for Android, Windows, Linux, macOS, and iOS).

---

## 4. Questions / Decisions Needed Before Starting Implementation

1. **Final reverse-DNS app/bundle identifier:** Should we keep `com.example.boycott_subscription` for now until you provide your production identifier, or replace it with a specific ID you supply?
2. **Desktop audio backend (Windows & Linux):** Should Phase 4 add `just_audio_media_kit` + Linux/Windows CI dependencies, or keep Windows/Linux capability-gated as build-only targets for now?
3. **Web production API mode:** Should production Web (`vercel.json` / CI) connect directly to `https://boycottsub-api.onrender.com` (CORS + `withCredentials: true`), or use a same-origin `/api/` proxy?
4. **Dependency updates:** Should we remove only unused/beta packages (`flutter_cache_manager`, `just_audio_background`), or also bump minor/patch versions of `dio`, `audio_service`, `just_audio`, `flutter_bloc`, `path_provider`, etc.?

**Approval gate:** No source code changes have been made. Please review `PHASE_4_INITIAL_AUDIT.md` and confirm approval (and your preferences on the 4 items above) before I begin Stage 4A.
