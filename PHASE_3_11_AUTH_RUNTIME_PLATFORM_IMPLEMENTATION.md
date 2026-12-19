# Boycott Sub — Phase 3.11: Auth UI, Runtime Settings Enforcement, Legacy Retirement & Platform Hardening Implementation Report

**Workspace Root:** `/app/applet`  
**Git Branch / Commit:** Unavailable (`.git` directory is not present in the recovered workspace)  
**Flutter SDK:** `3.50.2` (revision `7ba05ddf9b`, channel `[user-branch]`, shallow-cloned to `/tmp/flutter`)  
**Engine Revision:** `243fd89367` (`30b324ad2b91dcbebcffcb12b29235730e06170e`)  
**Dart SDK:** `3.14.2` (stable, `linux_x64`)  
**DevTools:** `2.61.0`  
**Verification Status:** **Partial — NOT fully green** (2 of 239 tests fail; Git history unavailable; Android/Linux/iOS/macOS/Windows native toolchains not present in this container)

---

## 1. Objective & Scope

Phase 3.11 closes the deferred items listed in `PHASE_3_10_SETTINGS_PREFERENCES_ACCOUNT_IMPLEMENTATION.md` without modifying backend API contracts, redesigning the existing UI, or starting Phase 4:

1. Dedicated signed-out authentication UI (`LoginPage`, `RegisterPage`) and `AuthCubit` entry points from `Home` and `AccountPage`.
2. Runtime dispatch of `SettingsCubit` preferences into playback, telemetry, history privacy filtering, explicit search filtering, Home language syncing, Smart Queue preferences, and Player lyrics/visualizer gating.
3. Addition of `Default Volume`, `Preload Next Track`, `Discovery & Content` (`Preferred Languages`, `Explicit Content`), and non-blocking `Backend Connection Status` (`HealthRepository`) controls in `SettingsPage`.
4. Legacy direct provider/decryption API and unused dependency retirement.
5. Capability-gated platform hardening across Web, Android, iOS, Windows, macOS, and Linux.
6. Preservation of local-first offline playback and downloaded media without destructive deletion.

---

## 2. Authentication UI & `AuthCubit` Integration

- **Implemented files:**
  - `lib/Ui/login_page.dart` (`LoginPage`): Sign-in screen integrated with `AuthCubit` and `AuthInputValidator`, consuming `BlocConsumer<AuthCubit, AuthState>`.
  - `lib/Ui/register_page.dart` (`RegisterPage`): Registration screen integrated with `AuthCubit`, linking to `LoginPage`.
  - `lib/Ui/auth_form_helpers.dart`: Shared authentication form helpers and dependency lookup (`maybeReadAuthDependency`).
  - `lib/Ui/account_page.dart`: Links signed-out users directly to `LoginPage` and `RegisterPage`, preserving `AuthCubit` reference.
  - `lib/Ui/home.dart`: Adds signed-out CTAs in the drawer and home body (`home_sign_in_button`, `home_create_account_button`, and an `Offline Library` `TextButton.icon` linking to `DownloadsPage`).
  - `lib/features/auth/cubit/auth_cubit.dart`: Handles startup session restoration, login, register, logout, profile refresh/update, password change, and password-confirmed account deletion (`DELETE /api/auth/me/`), keeping credentials out of state.
- **Verification:**
  - **Verified (Unit & Widget):** `test/features/auth/auth_cubit_test.dart` (20/20 passed), `test/features/auth/auth_ui_widgets_test.dart` (6/6 passed), `test/features/account/account_widgets_test.dart` (3/3 passed).

---

## 3. Runtime Settings Enforcement & Health Diagnostics

- **Implemented (`lib/features/settings/cubit/settings_cubit.dart`):**
  - `_syncRuntimePreferences(...)` dispatches preference changes live to:
    - `PlayerBloc`: `QualityChanged`, `VolumeChanged` (clamped `0.0–1.0`), `PreloadNextTrackChanged`, Android-gated `SkipSilenceChanged`, and Android-gated `EqualizerChanged` (preset + bands).
    - `PlaybackTelemetryService`: `setLocalPrivacySuppression(privateMode || !recordHistory)`.
    - `HistoryCubit`: `applyLocalPrivacyPreferences(...)`.
    - `SearchCubit`: `setExplicitContentEnabled(...)`.
    - `HomeCubit`: `selectLanguage(primaryLang)` when `propagateHomeLanguage` is true and Home is `loaded` or `empty`.
    - `SmartQueueCubit`: syncs `preferredLanguages`, `explicitEnabled`, and `SettingsData`.
  - `_resetToDefaultsLocal()` clears cached sync trackers and resets telemetry suppression, explicit filter, preload, skip silence (Android), and equalizer (Android).
- **Implemented (`lib/Ui/settings_page.dart` & `lib/features/health/repositories/health_repository.dart`):**
  - Adds `Default Volume` slider with local draft state (`_volumeDraft`), `Preload Next Track` toggle, `Preferred Languages`, `Explicit Content`, and non-blocking `BackendHealthRepository` (`GET /api/health/`, `requiresAuth: false`) status check.
- **Implemented (`lib/Ui/player_page.dart`):**
  - Gates visualizer and lyrics rendering via `BlocBuilder<SettingsCubit, SettingsState>` checking `showVisualizers` and `showLyrics`.
- **Verification:**
  - **Verified (Unit & Widget):** `test/features/settings/settings_cubit_test.dart` (16/16 passed), `test/features/settings/settings_widgets_test.dart` (4/4 passed), `test/features/support/support_report_test.dart` (3/3 passed), `test/features/playback/player_bloc_test.dart` (12/12 passed), `test/features/playback/player_widgets_test.dart` (5/5 passed), `test/features/playback/playback_telemetry_service_test.dart` (6/6 passed), `test/features/playback/smart_queue_cubit_test.dart` (6/6 passed), `test/features/search/search_cubit_test.dart` (5/5 passed), `test/features/home/home_cubit_test.dart` (8/8 passed).
  - **Unverified / Failing:** `test/features/library_playlists_history_widgets_test.dart` failed 1 of 4 widget tests (`SongListView FAV and PlayerPage use authenticated LibraryCubit`) because `PlayerPage`'s favorite icon renders below the 800×600 viewport (`Offset(113.3, 617.0)`).

---

## 4. Legacy API & Dependency Retirement

- **Static audit of `lib/` and `pubspec.yaml`:**
  - Zero matches for legacy direct API/crypto/unused packages: `saavn.dev`, `paxsenix`, `des_decrypt`, `dart_des`, `package:encrypt`, `shared_preferences`, `permission_handler`, `device_info_plus`, `connectivity_plus`.
  - Remaining `'jiosaavn'` references in `lib/` are strictly **canonical catalog identifier namespaces/prefixes** (no direct HTTP calls or decryption):
    - `lib/core/network/models/catalog_models.dart:261` (doc comment parsing `jiosaavn:song:<id>`)
    - `lib/features/catalog/utils/catalog_item_helpers.dart:11,187` (default origin/provider identifier)
    - `lib/features/playback/models/queue_item.dart:87,88,131,133,134` (namespaced track ID/provider string)
    - `lib/Ui/player_page.dart:191` (default origin string)
  - Active runtime dependencies in `pubspec.yaml`: `material_ui`, `cupertino_icons`, `flutter_bloc`, `just_audio`, `dio`, `html_unescape`, `just_audio_background`, `hive`, `hive_flutter`, `flutter_taglib`, `flutter_secure_storage`, `media_store_plus`, `path_provider`, `flutter_cache_manager`, `flutter_launcher_icons`, `flutter_native_splash`.
  - `flutter pub get --enforce-lockfile --no-example` confirmed `pubspec.lock` matches `pubspec.yaml` without modifying dependencies.
- **Verification:**
  - **Verified:** Static grep audit, lockfile enforcement, `flutter analyze --no-pub` (0 issues), and `flutter build web --no-pub --no-wasm-dry-run` (success).
  - **Not verified:** Git diff of legacy file deletions could not be inspected because `.git` is absent in the recovered workspace.

---

## 5. Platform-Specific Hardening

- **Implemented (`lib/core/platform/platform_capabilities.dart`):**
  - Capability-based abstraction without `dart:io` covering Android, iOS, Web, Windows, macOS, Linux, and Fuchsia.
  - Web uses browser-managed `HttpOnly` refresh cookies (`usesHttpOnlyBrowserRefreshCookie`) and disables native secure storage, direct filesystem storage, `flutter_taglib` tagging, and native DSP.
  - Android enables `supportsMediaStoreExport`, `supportsHardwareEqualizer` / `supportsEqualizer`, and `supportsSkipSilence`.
  - Mobile (`android`/`ios`) enables `supportsMobileBackgroundAudioPlugin` (`just_audio_background`).
  - `supportsCrossfade` is `false` (single-player `just_audio` 0.10.5).
  - `requiresDesktopAudioBackend` flags `windows` and `linux`.
- **Verification:**
  - **Verified:** `test/core/platform/platform_capabilities_test.dart` (3/3 passed), `test/core/storage/storage_boundaries_test.dart` (6/6 passed), `test/core/storage/offline_media_storage_test.dart` (7/7 passed), and `flutter build web --no-pub --no-wasm-dry-run`.
  - **Not verified in this container:** Native compilation for Android, iOS, Linux, macOS, and Windows (toolchains unavailable; see `flutter doctor -v` below).

---

## 6. Offline Playback & Downloaded-Media Preservation

- **Implemented (`lib/features/playback/services/playback_source_resolver.dart`):**
  - `resolve(...)` checks `OfflineMediaStorage` **local-first** (by `providerId`, then title) and validates readability before returning a local source with zero network calls.
  - If an offline file fails readability validation, `resolve(...)` falls back gracefully to remote `POST /api/playback/resolve/` (`fellBackFromUnreadableOffline: true`) **without deleting user files**.
  - `preload(...)` also checks offline storage first so downloaded tracks trigger zero network requests.
- **Verification:**
  - **Verified (Unit & Widget):**
    - `test/features/playback/playback_source_resolver_test.dart` (7/7 passed)
    - `test/features/downloads/downloads_cubit_test.dart` (6/6 passed)
    - `test/features/downloads/offline_download_service_test.dart` (9/9 passed)
    - `test/features/downloads/offline_playback_and_lyrics_test.dart` (2/2 passed)
    - `test/downloads/song_pipeline_service_test.dart` (2/2 passed)
  - **Failing widget assertion:** `test/features/downloads/downloads_widgets_test.dart` (3 passed, 1 failed — see Section 8).

---

## 7. SDK Restoration & Environment Diagnostics

- Initial container check found:
  - `/tmp/flutter`, `/opt/flutter`, and `.dart_tool` were absent.
  - `.git` was absent in `/app/applet`.
  - Container cgroup memory limit is `4294967296` bytes (4.0 GiB) with no swap.
- Attempted `curl` download + `tar -I 'xz -T0' -xf` of the 1.5 GB `flutter_linux_3.50.2-stable.tar.xz` archive in `/opt` exceeded the 4.0 GiB container memory ceiling and caused a container restart.
- Restored Flutter `3.50.2` cleanly via shallow Git clone (195 MB clone, ~1.1 GB after Dart SDK + test/web engine artifacts):
  ```bash
  git clone --depth 1 --branch 3.50.2 --single-branch https://github.com/flutter/flutter.git /tmp/flutter
  git config --global --add safe.directory /tmp/flutter
  /tmp/flutter/bin/flutter --version --no-version-check
  /tmp/flutter/bin/dart --version
  /tmp/flutter/bin/flutter config --no-analytics
  /tmp/flutter/bin/flutter doctor -v --no-version-check
  ```
- **`flutter doctor -v` summary:**
  - `[!]` Flutter `3.50.2` at `/tmp/flutter` (channel `[user-branch]`, Dart `3.14.2`, not on `PATH`).
  - `[✗]` Android toolchain (Android SDK not installed).
  - `[✗]` Chrome (`google-chrome` not installed).
  - `[✗]` Linux desktop toolchain (`clang++`, `cmake`, `ninja`, `pkg-config` not installed).
  - `[✓]` Connected device: `Linux (desktop) • linux • linux-x64 • Debian GNU/Linux 12 (bookworm) 4.19.0-gvisor`.
  - `[✓]` Network resources available.

---

## 8. Commands Executed & Exact Results

### 8.1 Dependencies & Focused Analytics Test

| Command | Exit Code | Result |
| :--- | :---: | :--- |
| `timeout 180 /tmp/flutter/bin/flutter pub get --enforce-lockfile --no-example` | `0` | `Got dependencies!` (`pubspec.lock` preserved; 50 packages have newer incompatible versions) |
| `timeout 90 /tmp/flutter/bin/flutter test --no-pub --reporter expanded test/features/analytics/analytics_cubit_test.dart` | `0` | **4/4 passed** — no hang, no timeout, no code defect found |

### 8.2 Isolated Per-File Test Runs (39 files)

Each test file ran in its own `timeout 90 /tmp/flutter/bin/flutter test --no-pub --reporter compact <file>` process:

| Test File | Exit Code | Result |
| :--- | :---: | :--- |
| `test/app/di/injection_test.dart` | `0` | +5 passed |
| `test/core/config/app_config_test.dart` | `0` | +7 passed |
| `test/core/errors/app_failure_mapper_test.dart` | `0` | +5 passed |
| `test/core/network/api_client_test.dart` | `0` | +11 passed |
| `test/core/network/auth_api_service_test.dart` | `0` | +4 passed |
| `test/core/platform/platform_capabilities_test.dart` | `0` | +3 passed |
| `test/core/storage/offline_media_storage_test.dart` | `0` | +7 passed |
| `test/core/storage/storage_boundaries_test.dart` | `0` | +6 passed |
| `test/downloads/song_pipeline_service_test.dart` | `0` | +2 passed |
| `test/features/account/account_widgets_test.dart` | `0` | +3 passed |
| `test/features/analytics/analytics_cubit_test.dart` | `0` | +4 passed |
| `test/features/auth/auth_cubit_test.dart` | `0` | +20 passed |
| `test/features/auth/auth_ui_widgets_test.dart` | `0` | +6 passed |
| `test/features/catalog/catalog_detail_cubits_test.dart` | `0` | +6 passed |
| `test/features/discovery_catalog_widgets_test.dart` | `0` | +2 passed |
| `test/features/downloads/downloads_cubit_test.dart` | `0` | +6 passed |
| `test/features/downloads/downloads_widgets_test.dart` | `1` | **+3 passed, -1 failed** |
| `test/features/downloads/offline_download_service_test.dart` | `0` | +9 passed |
| `test/features/downloads/offline_playback_and_lyrics_test.dart` | `0` | +2 passed |
| `test/features/history/history_cubit_test.dart` | `0` | +4 passed |
| `test/features/home/home_cubit_test.dart` | `0` | +8 passed |
| `test/features/library/library_cubit_test.dart` | `0` | +6 passed |
| `test/features/library_playlists_history_widgets_test.dart` | `1` | **+3 passed, -1 failed** |
| `test/features/lyrics/lyrics_cubit_and_parser_test.dart` | `0` | +6 passed |
| `test/features/models/api_models_test.dart` | `0` | +9 passed |
| `test/features/playback/playback_source_resolver_test.dart` | `0` | +7 passed |
| `test/features/playback/playback_telemetry_service_test.dart` | `0` | +6 passed |
| `test/features/playback/player_bloc_test.dart` | `0` | +12 passed |
| `test/features/playback/player_widgets_test.dart` | `0` | +5 passed |
| `test/features/playback/smart_queue_cubit_test.dart` | `0` | +6 passed |
| `test/features/playlists/playlists_cubit_test.dart` | `0` | +6 passed |
| `test/features/recommendations/recommendations_cubit_test.dart` | `0` | +8 passed |
| `test/features/recommendations_smart_queue_analytics_widgets_test.dart` | `0` | +4 passed |
| `test/features/repositories/repositories_test.dart` | `0` | +7 passed |
| `test/features/search/search_cubit_test.dart` | `0` | +5 passed |
| `test/features/settings/settings_cubit_test.dart` | `0` | +16 passed |
| `test/features/settings/settings_widgets_test.dart` | `0` | +4 passed |
| `test/features/support/support_report_test.dart` | `0` | +3 passed |
| `test/widget_test.dart` | `0` | +1 passed |

### 8.3 Full Suite & Static / Build Checks

| Command | Exit Code | Result |
| :--- | :---: | :--- |
| `timeout 360 /tmp/flutter/bin/flutter test --no-pub --concurrency=1 --reporter compact` | `1` | **237 passed, 2 failed, 0 timed out, 0 skipped** (runtime: `01:44`) |
| `timeout 120 /tmp/flutter/bin/dart format --output=none --set-exit-if-changed lib test` | `0` | `Formatted 196 files (0 changed) in 2.16 seconds.` |
| `timeout 180 /tmp/flutter/bin/flutter analyze --no-pub` | `0` | `No issues found! (ran in 22.2s)` |
| `timeout 300 /tmp/flutter/bin/flutter build web --no-pub --no-wasm-dry-run` | `0` | `✓ Built build/web` (`69.0s`; `index.html` 3.1 KB, `main.dart.js` 4.0 MB) |

### 8.4 Exact Failing Tests (Unmodified Per Preservation Rules)

1. **`test/features/downloads/downloads_widgets_test.dart:1054`** — `Home Drawer opens Offline Library & Downloads screen`
   - Failure: `Expected: exactly one matching candidate`, `Actual: Found 2 widgets with text "Offline Library"`.
   - Root cause: `Home` now renders a signed-out CTA `TextButton.icon` labeled `'Offline Library'` (`lib/Ui/home.dart:1390`) in addition to the `DownloadsPage` header `Text('Offline Library')` (`lib/Ui/downloads_page.dart:214`). The test assertion is not scoped to `DownloadsPage`.
2. **`test/features/library_playlists_history_widgets_test.dart:665–667`** — `SongListView FAV and PlayerPage use authenticated LibraryCubit`
   - Failure: `Expected: false`, `Actual: <true>` for `sl<LibraryCubit>().state.isFavoriteSong('fav1')`.
   - Root cause: `tester.tap(find.byIcon(Icons.favorite))` targeted `Offset(113.3, 617.0)`, which lies outside the default `Size(800.0, 600.0)` test root viewport, so the tap missed and never toggled the favorite state. (The test log also showed a non-fatal `ERROR 400 http://localhost:8000/api/recommendations/similar/fav1/...` mock response during `PlayerPage` mount.)

---

## 9. Implemented vs. Verified Summary & Remaining Blockers

| Area | Implemented | Verified |
| :--- | :---: | :---: |
| Auth UI (`LoginPage`, `RegisterPage`, `Home` & `AccountPage` CTAs) & `AuthCubit` | Yes | Yes (unit + widget tests pass) |
| Analytics cubit & user-scoped cache (`analytics_cubit_test.dart`) | Yes | Yes (4/4 pass; previous stall did not reproduce) |
| Runtime settings dispatch & `HealthRepository` status UI | Yes | Partial (unit/settings tests pass; 1 `PlayerPage` widget test fails on 800×600 viewport) |
| Legacy direct API & dependency retirement | Yes | Partial (static audit + `analyze` + `pub get --enforce-lockfile` pass; `.git` diff unavailable) |
| Offline local-first playback & non-destructive fallback | Yes | Partial (resolver/service/cubit tests pass; 1 drawer widget test assertion fails on duplicate `'Offline Library'` text) |
| Formatting, static analysis, and Web release build | Yes | Yes (`dart format`, `flutter analyze`, `flutter build web` all exit `0`) |
| Native platform builds (Android, iOS, Linux, macOS, Windows) | Configured | **No** (native toolchains not installed in this container; iOS CI was previously cancelled in Phase 3.10) |
| Git branch/diff inspection | N/A | **No** (`.git` missing in recovered workspace) |

### Remaining Blockers Before Declaring Phase 3.11 Fully Verified

1. Fix the two widget test failures (`downloads_widgets_test.dart:1054` scoping `'Offline Library'` to `DownloadsPage`, and `library_playlists_history_widgets_test.dart:665` scrolling/sizing the test viewport so `Icons.favorite` is hit-testable).
2. Re-run `flutter test --no-pub --concurrency=1` and confirm 239/239 passing.
3. Verify native platform builds (Android APK, iOS no-codesign, Linux, macOS, Windows) in an environment/CI runner with the required SDK toolchains.
4. Restore or inspect the repository in a Git-tracked checkout to verify branch, diff, and legacy-deletion history before committing.
