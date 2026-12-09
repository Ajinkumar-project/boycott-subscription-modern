# Phase 3.1 — Boycott Sub: Architecture Foundation & Project Structure

> **Phase 3.1 Scope — Foundation Only (No Backend Calls, Auth Screens, Downloads, or UI Redesign)**
>
> Executed on repository `Ajinkumar-project/Boycott-subscription`, branch `restore/flutter-original` (base commit `c169723b044545f3a37f61c8ad62e215426e0ac0`).  
> Preserves `backup/react-rewrite`, `PROJECT_AUDIT.md`, `PHASE_2_API_ENDPOINT_MAPPING.md`, `PHASE_2_ARCHITECTURE_PLAN.md`, `PHASE_2_2_WORKSPACE_VERIFICATION.md`, and `docs/boycott-sub-backend-api-documentation.pdf`.

---

## 1. Preflight Verification Summary

Before making any code edits, the following were verified directly on disk:
1. **Required Documents Read:** `PROJECT_AUDIT.md`, `PHASE_2_API_ENDPOINT_MAPPING.md`, `PHASE_2_ARCHITECTURE_PLAN.md`, `PHASE_2_2_WORKSPACE_VERIFICATION.md`, and the 17-page `docs/boycott-sub-backend-api-documentation.pdf`.
2. **Git & Workspace Status (`[Command Verified]`):** On branch `restore/flutter-original` at commit `c169723` with zero modified tracked files prior to Phase 3.1 edits.
3. **Repository Inspection (`[Directly Inspected]`):** Inspected `pubspec.yaml`, `lib/` (19 Dart files), `test/widget_test.dart`, and all 6 platform directories (`android/`, `ios/`, `web/`, `windows/`, `macos/`, `linux/`).
4. **SDK Availability (`[Command Verified]`):** `command -v flutter dart` confirmed neither `flutter` nor `dart` is installed in this Linux container (`FLUTTER_DART_UNAVAILABLE`).

---

## 2. Implemented vs. Planned Functionality

| Capability | Phase 3.1 Status | Planned Stage |
|---|---|---|
| Centralized `AppEnvironment` & validated `AppConfig` (`--dart-define`) | **Implemented** | — |
| Backend contract constants & error codes (`ApiConstants`, `ApiErrorCodes`) | **Implemented** | — |
| Typed `AppFailure` hierarchy & `AppFailureMapper` (Dio + Django error JSON) | **Implemented** | — |
| Capability-based `PlatformCapabilities` (all 6 targets, zero `dart:io`) | **Implemented** | — |
| Storage boundaries (`AccessTokenStore`, `AuthCredentialStorage`, `PreferencesStorage`, `OfflineMediaStorage`) | **Implemented** | Concrete native secure/cookie & offline adapters in Phase 3.2–3.4 |
| Pre-`runApp` `ServiceLocator` & `configureDependencies` (`lib/app/di/injection.dart`) | **Implemented** | Optional migration to `get_it` in Phase 3.2 when `flutter pub get` runs |
| `bootstrap()` & `MyApp` lifecycle fix (hoisting `AudioPlayer` out of `build()`) | **Implemented** | — |
| `PlayIndex`, `Position`, `SongDuration` subscription lifecycle cleanup | **Implemented** | Full feature Bloc migration in later stages |
| Focused unit tests for `AppConfig`, `AppFailureMapper`, `PlatformCapabilities`, storage boundaries, and DI | **Written (Execution Blocked — Toolchain Unavailable)** | Execute via `flutter test` in Dart/Flutter environment |
| Dio `ApiClient`, `AuthInterceptor`, login/register screens, playback streaming, offline downloads, Stitch UI | **Not Implemented (Out of Scope)** | Phases 3.2+ |

---

## 3. Original vs. New Project Structure

### Original `lib/` and `test/` Structure (19 Dart files in `lib/`, 1 in `test/`)
```text
lib/
├── main.dart
├── API_Calls/
│   └── playlist&song_fetcher.dart
├── Bloc/
│   └── bloc_model.dart
├── Downloads/
│   └── song_pipeline_service.dart
├── Lyrics/
│   ├── full_lyrics.dart
│   ├── id&lrc_convertor.dart
│   ├── lyric_model.dart
│   └── lyric_provider.dart
├── Models/
│   ├── playlist_model.dart
│   └── song_model.dart
├── Song_Data/
│   ├── playingSong.dart
│   └── playlist_collection.dart
├── Song_Decoder/
│   └── decoder.dart
└── Ui/
    ├── home.dart
    ├── lyric_page.dart
    ├── miniPlayer.dart
    ├── player_page.dart
    ├── search.dart
    └── song_list.dart

test/
└── widget_test.dart
```

### New `lib/` and `test/` Structure (Phase 3.1)
*(Only files with concrete Phase 3.1 responsibilities were created; empty feature folders such as `features/*`, `app/router/`, `app/theme/`, `core/network/`, and `core/utils/` were intentionally omitted until their respective phases.)*

```text
lib/
├── main.dart                                  # Thin entry point -> bootstrap() + re-exports MyApp, bgcolor
├── app/
│   ├── app.dart                               # BoycottAppScope + lifecycle-safe MyApp (initState/dispose)
│   ├── bootstrap.dart                         # Capability-guarded plugin init, Hive open, loadFavoriteSongs(), DI, runApp
│   └── di/
│       └── injection.dart                     # ServiceLocator + configureDependencies()
├── core/
│   ├── config/
│   │   ├── app_config.dart                    # Validated dev/prod config + trailing-slash buildApiUri()
│   │   └── environment.dart                   # AppEnvironment enum & parser
│   ├── constants/
│   │   └── api_constants.dart                 # PDF-verified API paths, TTLs, throttles, error codes
│   ├── errors/
│   │   ├── app_failure.dart                   # Sealed AppFailure categories
│   │   └── app_failure_mapper.dart            # Maps DioException & Django error JSON into AppFailure
│   ├── platform/
│   │   └── platform_capabilities.dart         # 6-platform capability matrix using foundation.dart (no dart:io)
│   └── storage/
│       ├── auth_session_storage.dart          # InMemoryAccessTokenStore + native vs Web HttpOnly cookie boundary
│       ├── offline_media_storage.dart         # OfflineTrackRecord + OfflineMediaStorage boundary
│       └── preferences_storage.dart           # PreferencesStorage + HivePreferencesStorage adapter
├── API_Calls/ ...                             # Preserved untouched
├── Bloc/
│   └── bloc_model.dart                        # Minimal StreamSubscription lifecycle cleanup in 3 Cubits
├── Downloads/ ...                             # Preserved untouched
├── Lyrics/ ...                                # Preserved untouched
├── Models/ ...                                # Preserved untouched
├── Song_Data/ ...                             # Preserved untouched
├── Song_Decoder/ ...                          # Preserved untouched
└── Ui/ ...                                    # Preserved untouched

test/
├── widget_test.dart                           # Preserved untouched
├── app/
│   └── di/
│       └── injection_test.dart
└── core/
    ├── config/
    │   └── app_config_test.dart
    ├── errors/
    │   └── app_failure_mapper_test.dart
    ├── platform/
    │   └── platform_capabilities_test.dart
    └── storage/
        └── storage_boundaries_test.dart
```

---

## 4. File Change Inventory

### Created Files (18)
| File | Responsibility |
|---|---|
| `lib/app/app.dart` | Holds `BoycottAppScope` (`MultiBlocProvider`) and lifecycle-safe `MyApp` (`initState`/`dispose` for `AudioPlayer` and `playerStateStream`), plus `bgcolor` constant. |
| `lib/app/bootstrap.dart` | Performs capability-guarded startup initialization (`MetadataGod`, `MediaStore`, `Hive`, `JustAudioBackground`), loads favorites once, calls `configureDependencies()`, and runs the app. |
| `lib/app/di/injection.dart` | Single DI registration entry point (`ServiceLocator` + `configureDependencies()`) outside widgets. |
| `lib/core/config/environment.dart` | `AppEnvironment` (`development`, `production`) and validated `--dart-define` parser. |
| `lib/core/config/app_config.dart` | Validated `AppConfig` separating dev/prod URLs, enforcing HTTPS/non-loopback in production, and providing `buildApiUri()` with trailing-slash normalization. |
| `lib/core/constants/api_constants.dart` | Backend prefix, `boycott_refresh` cookie name/path, token/ticket TTLs, rate limits, and `ApiErrorCodes` from the backend PDF. |
| `lib/core/errors/app_failure.dart` | `sealed class AppFailure` covering Network, Authentication, Authorization, Validation, NotFound, RateLimit, Server, Configuration, and Unexpected errors. |
| `lib/core/errors/app_failure_mapper.dart` | Maps raw exceptions, `DioException`, and Django `{"error": {"code", "message", "details"}}` envelopes into `AppFailure`. |
| `lib/core/platform/platform_capabilities.dart` | Capability flags for Android, iOS, Web, Windows, macOS, and Linux without `dart:io`. |
| `lib/core/storage/auth_session_storage.dart` | `AccessTokenStore`, `InMemoryAccessTokenStore`, and `AuthCredentialStorage` distinguishing native secure storage from Web `HttpOnly` cookie auth. |
| `lib/core/storage/preferences_storage.dart` | `PreferencesStorage` contract and `HivePreferencesStorage` adapter for non-sensitive preferences. |
| `lib/core/storage/offline_media_storage.dart` | `OfflineLyricsFormat`, `OfflineTrackRecord`, and `OfflineMediaStorage` interface for local audio and lyrics sidecars. |
| `test/app/di/injection_test.dart` | Unit tests for `ServiceLocator`, `configureDependencies`, missing-dependency errors, and `onDispose` cleanup. |
| `test/core/config/app_config_test.dart` | Unit tests for `AppEnvironment`, dev/prod validation rules, credential/scheme rejection, and `buildApiUri()`. |
| `test/core/errors/app_failure_mapper_test.dart` | Unit tests for `AppFailureMapper` across timeouts, connectivity, 400/401/403/404/429 (`Retry-After`)/502 responses, and unknown errors. |
| `test/core/platform/platform_capabilities_test.dart` | Unit tests verifying capability matrices across all 6 target platforms. |
| `test/core/storage/storage_boundaries_test.dart` | Unit tests for `InMemoryAccessTokenStore`, `PreferencesStorage`, and `OfflineTrackRecord`. |
| `PHASE_3_1_ARCHITECTURE_IMPLEMENTATION.md` | This Phase 3.1 engineering report. |

*(12 Dart source files under `lib/`, 5 Dart test files under `test/`, and 1 Markdown report — 18 created files total.)*

### Modified Files (2)
| File | Change & Justification |
|---|---|
| `lib/main.dart` | Refactored to a thin entry point delegating to `bootstrap()` while re-exporting `MyApp` and `bgcolor` so all existing UI imports remain valid without touching any UI file. |
| `lib/Bloc/bloc_model.dart` | Minimal surgical fix to `PlayIndex`, `Position`, and `SongDuration`: tracks active `StreamSubscription` and `_boundPlayer`, avoids duplicate `.listen()` stacking on the same `AudioPlayer`, guards `emit` with `!isClosed`, and cancels subscriptions in `close()`. |

### Deleted Files
- **None.**

---

## 5. Dependency Changes & `get_it` Evaluation

- **Dependency Changes:** **None** (`pubspec.yaml` and `pubspec.lock` were left untouched).
- **Evaluation of `get_it`:**
  - Inspected `pubspec.yaml` and `pubspec.lock`: neither `get_it` nor any dedicated DI container is currently installed (`flutter_bloc` only supplies widget-scoped `BlocProvider`/`RepositoryProvider`, not pre-`runApp` service registration).
  - Because `flutter` and `dart` SDKs are unavailable in this container, adding `get_it` to `pubspec.yaml` right now would desynchronize `pubspec.yaml` from `pubspec.lock` without running `flutter pub get`.
  - Therefore, Phase 3.1 implements a minimal, zero-dependency typed `ServiceLocator` in `lib/app/di/injection.dart` with `get_it`-aligned semantics (`registerSingleton`, `registerLazySingleton`, `registerFactory`, `sl<T>()`, `reset()`). In Phase 3.2—when `pubspec.yaml` is updated for backend networking/storage in a Flutter-enabled environment—`ServiceLocator` can either be swapped to `get_it` in one file or retained cleanly.

---

## 6. Dependency Injection Design

- **Single Entry Point:** `configureDependencies(...)` in `lib/app/di/injection.dart`, called in `bootstrap()` before `runApp()`.
- **Registered Dependencies (existing & concrete only):**
  1. `AppConfig` (singleton)
  2. `PlatformCapabilities` (singleton)
  3. `AccessTokenStore` (`InMemoryAccessTokenStore`, singleton)
  4. `PreferencesStorage` (`HivePreferencesStorage` backed by opened `'settings'` box when provided)
  5. `AudioPlayer` (lazy singleton with `onDispose: (p) => p.dispose()`)
  6. `SongPipelineService` (lazy singleton)
- **Key Guarantees:**
  - Zero service instantiation inside `build()` methods.
  - Zero circular dependencies.
  - `sl.reset()` deterministically disposes registered resources in reverse order for isolated tests.

---

## 7. Configuration Design

- **Files:** `lib/core/config/environment.dart` and `lib/core/config/app_config.dart`.
- **Build-Time Environment Variables:**
  - `APP_ENV` (`development` / `dev` default; or `production` / `prod`).
  - `API_BASE_URL` (backend origin without `/api/`).
- **Validation Rules:**
  - Unknown `APP_ENV` throws `ConfigurationFailure`.
  - **Development:** Safely defaults `API_BASE_URL` to `http://localhost:8000` (standard Django dev server) when omitted; Android emulators can pass `--dart-define=API_BASE_URL=http://10.0.2.2:8000`.
  - **Production:** **Never assumes a confirmed URL.** Missing/blank `API_BASE_URL` throws `ConfigurationFailure(code: 'MISSING_API_BASE_URL')`. Rejects non-`https://` schemes, loopback/emulator hosts (`localhost`, `127.0.0.1`, `0.0.0.0`, `::1`, `10.0.2.2`), embedded URL credentials (`userInfo`), and query/fragment strings.
- **Trailing Slash Normalization:** `AppConfig.buildApiUri()` enforces the `/api/` prefix and trailing `/` required by the Django REST backend (PDF Page 1).

---

## 8. Error-Handling Design

- **Files:** `lib/core/errors/app_failure.dart` and `lib/core/errors/app_failure_mapper.dart`.
- **Sealed Hierarchy (`AppFailure implements Exception`):**
  - `NetworkFailure` (connectivity, TLS, timeouts via `isTimeout`)
  - `AuthenticationFailure` (HTTP `401`)
  - `AuthorizationFailure` (HTTP `403`, e.g., `FORBIDDEN_ORIGIN`, `PLAYBACK_NOT_PERMITTED`, `DOWNLOAD_NOT_PERMITTED`)
  - `ValidationFailure` (HTTP `400` + optional field-level `details` map)
  - `NotFoundFailure` (HTTP `404`)
  - `RateLimitFailure` (HTTP `429` + parsed `Retry-After` `Duration`)
  - `ServerFailure` (HTTP `500–599`, e.g., `PROVIDER_UPSTREAM_ERROR`, `STREAM_UNAVAILABLE`, `DOWNLOAD_TRANSFER_FAILED`)
  - `ConfigurationFailure` (environment/config validation errors)
  - `UnexpectedFailure` (fallback with `cause` and `stackTrace`)
- **Backend Envelope Mapping:** `AppFailureMapper.fromHttpResponse()` extracts `{"error": {"code", "message", "details"}}` without throwing on malformed payloads or claiming success.

---

## 9. Storage Abstraction Design

- **Files:** `lib/core/storage/auth_session_storage.dart`, `preferences_storage.dart`, `offline_media_storage.dart`.
- **Auth Session Boundaries:**
  - `AccessTokenStore` / `InMemoryAccessTokenStore`: keeps short-lived SimpleJWT access tokens strictly in memory across all 6 platforms.
  - `AuthCredentialStorage`: separates `AuthSessionMechanism.nativeSecureAndCookieStore` (native keychain/keystore + encrypted cookie jar in Phase 3.2) from `AuthSessionMechanism.webMemoryAndHttpOnlyCookie` (browser-managed `HttpOnly` `boycott_refresh` cookie via `withCredentials: true`, **never** writing tokens to `localStorage` or shared preferences).
- **Preferences Boundary:** `PreferencesStorage` + `HivePreferencesStorage` wraps non-sensitive UI/audio settings (`settings` Hive box).
- **Offline Media Boundary:** `OfflineMediaStorage` + `OfflineTrackRecord` (`OfflineLyricsFormat.lrc | .txt`) decouples future local audio/lyrics persistence from Android-specific `MediaStore` and `dart:io` paths.

---

## 10. Existing Cubit & Navigation Preservation

- **Preserved State Management:** All 10 existing Cubits (`PlayIndex`, `ActiveColor`, `Apptheam`, `Isplaying`, `Continueplaying`, `Position`, `SongDuration`, `Seeker`, `Lyrices`, `SongDownloads`) remain active via `BoycottAppScope` (`MultiBlocProvider`).
- **Preserved Navigation & UI:** Imperative `Navigator.push` / `showSearch` navigation and every UI file under `lib/Ui/`, `lib/Lyrics/`, `lib/Models/`, `lib/API_Calls/`, `lib/Song_Data/`, and `lib/Song_Decoder/` were kept **100% untouched**.
- **Minimal Lifecycle Fix (`MyApp` + `PlayIndex`/`Position`/`SongDuration`):**
  - Previously, `MyApp.build()` instantiated a new `AudioPlayer()`, attached uncancelled `playerStateStream` listeners, called `PlayIndex.current(player)`, and called `loadFavoriteSongs()` on every widget rebuild.
  - Now `bootstrap()` resolves a singleton `AudioPlayer` and calls `loadFavoriteSongs()` once before `runApp()`; `MyApp._MyAppState` binds listeners once in `initState()` and cancels in `dispose()`; and `PlayIndex`/`Position`/`SongDuration` prevent duplicate listeners when existing UI screens call `.current(player)` / `.position(player)` / `.duration(player)`.

---

## 11. Six-Platform Compatibility Considerations

- **Retained Targets:** Android, iOS, Web, Windows, macOS, Linux (zero platform files removed or broadly altered).
- **`PlatformCapabilities` (`lib/core/platform/platform_capabilities.dart`):** Uses `flutter/foundation.dart` (no `dart:io`) to gate startup initialization in `bootstrap.dart`:
  - `supportsMetadataGodTagging` (`isNative`): skips Web.
  - `supportsMediaStoreExport` (`android` only): skips iOS, Web, Windows, macOS, Linux.
  - `supportsMobileBackgroundAudioPlugin` (`android || ios`): skips Web and desktop.
  - `requiresDesktopAudioBackend` (`windows || linux`): explicitly flags need for `just_audio_media_kit` in later phases.
  - `usesHttpOnlyBrowserRefreshCookie` (`web`): separates browser cookie auth from native secure storage.

---

## 12. Verification Executed vs. Blocked Checks

### Commands Executed (`[Command Verified]`)
- `git status -s` & `git branch -v`: Confirmed branch `restore/flutter-original`, 2 modified files (`lib/main.dart`, `lib/Bloc/bloc_model.dart`), new `lib/app/`, `lib/core/`, `test/app/`, `test/core/` directories, and untouched Phase 2 docs/PDF/React backup.
- `command -v flutter dart`: Confirmed `FLUTTER_DART_UNAVAILABLE`.
- `grep -rn "dart:io" lib/app lib/core`: Confirmed **zero** `dart:io` imports in new foundation files.
- Python import verification across all `.dart` files in `lib/` and `test/`: Confirmed `MISSING_IMPORTS: []` (every `package:boycott_subscription/...` import resolves to an existing file on disk).

### Checks That Could Not Run (`[Blocked — Toolchain Unavailable]`)
Because `flutter` and `dart` SDKs are not installed in this Linux container:
- `flutter pub get` — **Not Run**
- `dart format --output=none --set-exit-if-changed` — **Not Run**
- `flutter analyze` — **Not Run**
- `flutter test` (existing `test/widget_test.dart` + 5 new Phase 3.1 test files) — **Not Run**
- Platform builds (`apk`, `ios`, `web`, `windows`, `macos`, `linux`) — **Not Run**

No builds or test passes are claimed without execution.

---

## 13. Known Limitations & Risks

1. **Untested Compilation/Analyzer Execution Here:** All Phase 3.1 Dart and test files are statically verified by inspection and import resolution, but `flutter analyze` and `flutter test` must be run on a Flutter-equipped machine (Dart `^3.10.0` / Flutter `>=3.35.0`) before Phase 3.2.
2. **Legacy `dart:io` Still Present in Untouched Files:** `lib/Bloc/bloc_model.dart` (`SongDownloads.checkIfDownloaded`) and `lib/Downloads/song_pipeline_service.dart` still import `dart:io` until Phase 3.4 migrates downloads onto `OfflineMediaStorage`.
3. **Existing UI/Model Defects Preserved Deliberately:** Unclamped `Slider`, `PlayIndex(-1)` initial indexing, `song_model.dart` `rights`/`artistMap` defect, empty search clear handler, and legacy `test/widget_test.dart` remain untouched per Phase 3.1 preservation rules.
4. **Native Platform Config Gaps Remain Deferred:** Android `usesCleartextTraffic="true"` & debug release signing, macOS missing `network.client` entitlement, iOS missing `Podfile`/`UIBackgroundModes`, and Windows/Linux audio plugin setup remain deferred to platform-specific phases.

---

## 14. Recommended Next Stage (Phase 3.2)

1. Run `flutter analyze` and `flutter test test/core test/app` in a Flutter SDK environment to verify Phase 3.1 on Dart 3.10+.
2. Clean `pubspec.yaml` (remove 6 unused packages, move icon/splash generators to `dev_dependencies`, optionally add `get_it`, `flutter_secure_storage`, `cookie_jar`, `dio_cookie_manager`, `equatable`).
3. Implement `lib/core/network/` (`Dio` `ApiClient` + Web `withCredentials` / native `PersistCookieJar` adapter + single-flight `boycott_refresh` `AuthInterceptor`) and the `auth` feature module (`AuthRepository`, `AuthBloc`, Login/Register UI wiring).
