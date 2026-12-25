# Phase 4A Implementation Report — CI & Release Metadata Hardening

**Repository:** `Ajinkumar-project/boycott-subscription-modern` (`main` — local workspace has no `.git` directory, so remote diff/commit/push could not be performed in this container)  
**Target Toolchain:** Flutter `3.50.2` / Dart `3.14.2` (pinned in `.github/workflows/flutter-ci.yml`; local container has Flutter `3.50.4` / Dart `3.14.4`)  
**Confirmed Backend:** `https://boycottsub-api.onrender.com` (prefix `/api/`)  
**Scope:** Stage 4A only. Stage 4B and Stage 4C were **not** started.

---

## 1. Summary of Changes

Stage 4A hardened production CI configuration, basic app metadata, Web zoom accessibility, and baseline Web security headers without modifying application source code, dependencies, identifiers, or Android download UX behavior.

### Exact Files Modified
1. `.github/workflows/flutter-ci.yml`
2. `pubspec.yaml`
3. `ios/Runner/Info.plist`
4. `web/index.html`
5. `vercel.json`

### New Documentation File
- `PHASE_4A_IMPLEMENTATION_REPORT.md` (this report)

### Dependency Changes
- **None.** `dependencies`, `dev_dependencies`, and `pubspec.lock` are unchanged.

---

## 2. Production API Configuration Across CI

All 6 platform build jobs in `.github/workflows/flutter-ci.yml` now pass the exact production defines with **no `/api/` suffix**:
- `--dart-define=APP_ENV=production`
- `--dart-define=API_BASE_URL=https://boycottsub-api.onrender.com`

| CI Job | Before | After | Notes |
| --- | --- | --- | --- |
| `build_android` | `flutter build apk --debug --dart-define=APP_ENV=production --dart-define=API_BASE_URL=https://boycottsub-api.onrender.com` | **Unchanged** | Retry logic, logging, SHA-256 checksum, and `boycott-sub-android-debug-apk` upload preserved identically. |
| `build_web` | `flutter build web` | `flutter build web --dart-define=APP_ENV=production --dart-define=API_BASE_URL=https://boycottsub-api.onrender.com` | Direct HTTPS requests to Render backend (no `/api/` proxy). |
| `build_windows` | `flutter build windows` | `flutter build windows --dart-define=APP_ENV=production --dart-define=API_BASE_URL=https://boycottsub-api.onrender.com` | Kept on a **single line** because `windows-latest` defaults to PowerShell (where `\` is not a line continuation). |
| `build_linux` | `flutter build linux` | `flutter build linux --dart-define=APP_ENV=production --dart-define=API_BASE_URL=https://boycottsub-api.onrender.com` | Linux GTK/dependencies and Flutter pin preserved. |
| `build_macos` | `flutter build macos` | `flutter build macos --dart-define=APP_ENV=production --dart-define=API_BASE_URL=https://boycottsub-api.onrender.com` | Existing runner and steps preserved. |
| `build_ios` | `flutter build ios --no-codesign` | `flutter build ios --no-codesign --dart-define=APP_ENV=production --dart-define=API_BASE_URL=https://boycottsub-api.onrender.com` | `--no-codesign` preserved. |

`quality_checks` and all job dependencies remain unchanged.

---

## 3. Metadata Changes

- **`pubspec.yaml`**: Replaced `"A new Flutter project."` with:
  `"Boycott Sub — cross-platform music streaming, synced lyrics, playlists, and offline library player."`  
  Package `name` (`boycott_subscription`), `version` (`1.0.0+1`), SDK constraint, dependencies, assets, icon config, and splash config were preserved unchanged.
- **`ios/Runner/Info.plist`**: Updated `CFBundleDisplayName` from `Boycott Subscription` to `Boycott Sub` to match Android and Web branding. All other keys (including `UIBackgroundModes: audio` and `$(PRODUCT_BUNDLE_IDENTIFIER)`) were preserved unchanged.

---

## 4. Web Accessibility Changes

- **`web/index.html`**: Updated the viewport meta tag:
  - Before: `<meta content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no" name="viewport">`
  - After: `<meta content="width=device-width, initial-scale=1.0" name="viewport">`
- Restores normal browser pinch-to-zoom accessibility without changing Flutter Web initialization or responsive layout behavior. Verified propagated verbatim into `build/web/index.html`.

---

## 5. Web Security Headers

- **`vercel.json`**: Added a global `/(.*)` header rule with:
  - `X-Content-Type-Options: nosniff`
  - `Referrer-Policy: strict-origin-when-cross-origin`
  - `X-Frame-Options: DENY`
- **Preserved unchanged:**
  - `outputDirectory: "build/web"`
  - SPA rewrite `/(.*)` → `/index.html`
  - `Cache-Control: no-cache` on `/index.html` and `/flutter_service_worker.js`
- **Intentionally omitted:**
  - No `/api/` proxy rewrite (production Web continues direct HTTPS requests to `https://boycottsub-api.onrender.com`).
  - No overly restrictive `Content-Security-Policy` that could break Flutter Web CanvasKit/WASM, audio streaming, or auth flows.
- **Production verification note:** Live CORS (`CORS_ALLOWED_ORIGINS`), `HttpOnly` cookie attributes (`SameSite`, `Secure`), CSRF handling, and end-to-end production browser authentication have **not** been tested against live Render from this stage.

---

## 6. Intentionally Preserved (Out of Scope / Exclusions Honored)

- Android `applicationId`/`namespace` (`com.example.boycott_subscription`) and notification channel ID (`com.example.boycott_subscription.channel.audio`).
- iOS and macOS `PRODUCT_BUNDLE_IDENTIFIER` (`com.example.boycottSubscription`).
- Linux `APPLICATION_ID` (`com.example.boycott_subscription`) and Windows metadata (`com.example` / `boycott_subscription`).
- Audio driver, `audio_session`, interruption/headphone-disconnect handling, and desktop audio backend (`just_audio_media_kit`).
- Existing dependencies (`just_audio_background`, `flutter_cache_manager`, and all other packages).
- Playback, downloads, SAF/Kotlin MethodChannel, authentication, repositories, storage, Stitch UI, and all existing tests.

---

## 7. Verification Results

| Check | Command | Result |
| --- | --- | --- |
| GitHub Actions YAML & Defines | Dart `package:yaml` validator on `.github/workflows/flutter-ci.yml` | **Passed** — valid YAML; all 6 build jobs pass `APP_ENV=production` & `API_BASE_URL=https://boycottsub-api.onrender.com` with no `/api/` suffix |
| `pubspec.yaml` syntax | Dart `package:yaml` validator | **Passed** — valid YAML; name/version preserved |
| `ios/Runner/Info.plist` syntax | Python `plistlib` | **Passed** — valid plist; `CFBundleDisplayName='Boycott Sub'` |
| `vercel.json` syntax | Node `JSON.parse` | **Passed** — valid JSON |
| Formatting | `dart format --output=none --set-exit-if-changed lib test` | **Passed** — 208 files checked, 0 changed |
| Static analysis | `flutter analyze --no-pub` | **Passed** — `No issues found!` (19.3s) |
| Full test suite | `flutter test --no-pub --concurrency=1 --timeout=30s -r compact` | **Passed** — **292/292** (`TEST_EXIT=0`, 1m55s) |
| Web production release build | `DART_VM_OPTIONS='--old_gen_heap_size=1536' flutter build web --release --no-pub --no-wasm-dry-run --no-source-maps -O1 --dart-define=APP_ENV=production --dart-define=API_BASE_URL=https://boycottsub-api.onrender.com` | **Passed** — `WEB_EXIT=0` (63.5s); built `build/web/index.html` (3.1K, zoom enabled) and `build/web/main.dart.js` (4.2M) |
| Native platform builds (Android, Windows, Linux, macOS, iOS) | GitHub Actions CI required | **Pending CI** — no native SDKs/toolchains in this container; none claimed as passed |
| Git diff / commit / push | `git status` | **Blocked** — `.git` directory is absent in this workspace (`fatal: not a git repository`); changes remain uncommitted on disk |

---

## 8. Owner-Provided Release Requirements (Blockers Before Store Release)

No credentials, identifiers, or URLs were invented. Before production store distribution, the repository owner must provide:

1. **Final production reverse-DNS application identifier** (e.g., `com.<your-domain>.boycottsub`) for Android (`applicationId`, `namespace`, notification channel ID), iOS/macOS (`PRODUCT_BUNDLE_IDENTIFIER`), Linux (`APPLICATION_ID`), and Windows company/product metadata.
2. **Android release signing credentials:** Production release keystore file and `android/key.properties` containing `storeFile`, `storePassword`, `keyAlias`, and `keyPassword` (note: CI currently uses debug APK / debug signing fallback when `key.properties` is absent).
3. **Apple Developer Team ID & iOS signing/provisioning:** Distribution certificate, App ID, provisioning profile, and App Store Connect metadata.
4. **macOS signing & notarization:** Developer ID Application certificate, Team ID, and notarization credentials.
5. **Windows signing (if distributing signed installers):** Authenticode code-signing certificate and installer/MSIX publisher identity.
6. **Legal URLs:** Live Privacy Policy URL and Terms of Service URL.
7. **Final store metadata:** App subtitle/long description, copyright holder string (replacing `Copyright © 2025 com.example.`), screenshots, content rating declarations, and support contact email.

---

## 9. Confirmation

- **Stage 4A is complete.**
- **Stage 4B and Stage 4C were NOT started.**
- **No commit or push was performed** (no `.git` directory in container).
