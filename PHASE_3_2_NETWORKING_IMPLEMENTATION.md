# Phase 3.2 — Networking Foundation & API Client Implementation Report

**Project:** Boycott Subscription (`boycott_subscription`)  
**Phase:** 3.2 — Networking Foundation & API Client (no UI/feature migration yet)  
**Target Branch:** `feature/phase-3-2-networking-foundation` (see [Git & Environment Status](#8-git-status-local-verification-and-cloud-ci-notes))  
**SDK Baseline:** Flutter `3.50.2` / Dart `3.14.2`

---

## 1. Executive Summary

Phase 3.2 establishes the reusable networking, environment configuration, platform-aware credential storage, typed error mapping, and authentication API foundation required for the Flutter application to communicate with the Django REST Framework + SimpleJWT backend (`docs/boycott-sub-backend-api-documentation.pdf`).

All existing application UI, Stitch-approved screens, Cubits, navigation, local playback/downloads, and JioSaavn code remain untouched. No login/register screens were added and no Phase 3.3 feature migrations were started.

---

## 2. Files Added and Modified

### New Files
- **Core Networking (`lib/core/network/`)**
  - `lib/core/network/api_client.dart` — Centralized `ApiClient` managing a primary `Dio` instance and an unintercepted `_refreshDio` instance, typed HTTP helpers (`get`, `post`, `patch`, `put`, `delete`, `requestRaw`), trailing-slash URI resolution, JSON normalization, cancellation handling, and error mapping.
  - `lib/core/network/api_request_options.dart` — Request-level `extra` metadata helpers (`requiresAuth`, `withCredentials`, `retryAttempted`) via `ApiRequestExtra`, `apiRequestOptions(...)`, and `ApiRequestOptionsExtension`.
  - `lib/core/network/auth_interceptor.dart` — `AuthInterceptor` attaching `Authorization: Bearer <access>` on authenticated requests, performing single-flight 401 refresh + at-most-once retry (`retryAttempted`), preserving headers/query/body/`CancelToken`, and bypassing `/api/auth/login/`, `/api/auth/register/`, `/api/auth/token/refresh/`, and `/api/auth/logout/`.
  - `lib/core/network/auth_refresh_coordinator.dart` — `AuthRefreshCoordinator` implementing single-flight locking (`_inFlightRefresh`), native JSON/cookie refresh credential rotation, Web `withCredentials: true` cookie delegation, and conservative credential clearing (clears local session on `AuthenticationFailure`, clears access token on `AuthorizationFailure`, preserves native refresh credentials on network/timeout/5xx failures).
  - `lib/core/network/auth_api_service.dart` — `AuthApiService` covering `register`, `login`, `refreshToken`, `hydrateSession`, `logout`, `getMe`, `updateMe`, and `changePassword`.
  - `lib/core/network/dio_adapter_factory.dart`, `dio_adapter_factory_stub.dart`, `dio_adapter_factory_web.dart` — Conditional-import `HttpClientAdapter` factory enabling `BrowserHttpClientAdapter(withCredentials: true)` on Web (`dart.library.js_interop`, WASM-compatible) without importing Web/Browser packages on native targets.
  - `lib/core/network/network_log_sanitizer.dart` & `lib/core/network/redacting_log_interceptor.dart` — Credential-safe logging interceptor redacting `Authorization`, `Cookie`, `Set-Cookie`, `X-CSRFToken`, passwords, `access`/`refresh` JWTs, `?st=` stream-ticket query values, and `stream_url` payloads.
- **Networking Models (`lib/core/network/models/`)**
  - `lib/core/network/models/api_response.dart` — `ApiResponse<T>` and `PaginatedResponse<T>` (handling flexible backend item keys such as `results`, `songs`, `tracks`, etc., and both 0-based and 1-based pagination).
  - `lib/core/network/models/api_error_response.dart` — `ApiErrorResponse` parsing the Django `{"error": {"code", "message", "details"}}` envelope and DRF `{"detail": ...}` fallback into typed `AppFailure` subclasses.
  - `lib/core/network/models/auth_models.dart` — `AuthTokens`, `UserProfile`, and `AuthSessionResponse`.
- **Platform-Safe Network Error Classification (`lib/core/errors/`)**
  - `lib/core/errors/network_error_classifier.dart`, `network_error_classifier_io.dart`, `network_error_classifier_stub.dart` — Conditional-import classifier mapping `dart:io` `SocketException`, `HandshakeException`, `TlsException`, and `HttpException` to `NetworkFailure` without importing `dart:io` in shared/Web core modules.
- **Platform-Aware Auth Credential Storage (`lib/core/storage/`)**
  - `lib/core/storage/auth_credential_storage_factory.dart`, `auth_credential_storage_io.dart`, `auth_credential_storage_web.dart` — Conditional-import factory selecting `SecureNativeAuthCredentialStorage` (backed by `FlutterSecureStorage`) on Android/iOS/Windows/macOS/Linux and `WebAuthCredentialStorage` on Web.
- **Tests (`test/core/network/`)**
  - `test/core/network/api_client_test.dart`
  - `test/core/network/auth_api_service_test.dart`

### Modified Files
- `pubspec.yaml` & `pubspec.lock` — Added `flutter_secure_storage: ^11.2.0` (only `flutter_secure_storage` + its platform bindings / `ffi` / `win32` transitive dependencies resolved; existing packages such as `dio: ^5.9.0` were not upgraded).
- `.github/workflows/flutter-ci.yml` — Added `libsecret-1-dev` to `build_linux` `apt-get install` (required by `flutter_secure_storage_linux`) and added `feature/phase-3-2-networking-foundation` to `on.push.branches`.
- `lib/core/config/environment.dart` — Added `AppEnvironment.staging` (`stage` / `staging`) and `isStaging`.
- `lib/core/config/app_config.dart` — Enforced HTTPS + required `API_BASE_URL` on both `staging` and `production`, stripped accidental trailing `/api` suffix from `apiBaseUrl`, defaulted `enableHttpLogging` to `!env.isProduction`, and added `resolveUrl(...)`.
- `lib/core/constants/api_constants.dart` — Added `ApiEndpoints` centralizing documented Django REST paths (preserving trailing slashes).
- `lib/core/errors/app_failure_mapper.dart` — Integrated `isNativeNetworkTransportError(...)` and `FormatException` (`INVALID_RESPONSE_FORMAT`) handling.
- `lib/core/storage/auth_session_storage.dart` — Added `persistsClientRefreshCredentials`, `WebAuthCredentialStorage`, and `InMemoryAuthCredentialStorage`.
- `lib/app/di/injection.dart` — Registered `AuthCredentialStorage`, `ApiClient` (with `onDispose: (client) => client.close()`), `AuthRefreshCoordinator`, and `AuthApiService` inside `configureDependencies(...)`.
- Existing unit tests updated for Phase 3.2 coverage:
  - `test/core/config/app_config_test.dart`
  - `test/core/errors/app_failure_mapper_test.dart`
  - `test/core/storage/storage_boundaries_test.dart`
  - `test/app/di/injection_test.dart`

---

## 3. Architecture & Endpoint Contract Alignment

### API Client & Environment Configuration
- `AppConfig` accepts `APP_ENV` (`development`/`dev`, `staging`/`stage`, `production`/`prod`) and `API_BASE_URL` via `--dart-define`.
- `development` defaults safely to `http://localhost:8000` (with Android emulator `http://10.0.2.2:8000` supported).
- `staging` and `production` fail fast with `ConfigurationFailure` (`MISSING_API_BASE_URL`) if `API_BASE_URL` is omitted, and enforce `https://` (`INSECURE_STAGING_BASE_URL` / `INSECURE_PRODUCTION_BASE_URL`). `production` also rejects loopback hosts (`LOOPBACK_PRODUCTION_BASE_URL`).
- `buildApiUri(...)` normalizes `/api/` prefixes and enforces trailing slashes on API path endpoints.
- `resolveUrl(...)` resolves backend-returned relative media/stream paths (such as `/api/playback/stream/{id}/?quality=320&st=...`) against the configured origin without altering query parameters.

### Documented Refresh Endpoint Alignment
- The authoritative backend API specification (`docs/boycott-sub-backend-api-documentation.pdf`, Pages 2 & 5) and `PHASE_2_API_ENDPOINT_MAPPING.md` establish the SimpleJWT refresh route as **`POST /api/auth/token/refresh/`** (not `/api/auth/refresh/`).
- `ApiEndpoints.authTokenRefresh` uses `/api/auth/token/refresh/` as the canonical default, while `ApiClient` and `AuthRefreshCoordinator` accept an injectable `refreshPath` parameter if an alternative route is ever needed in tests.
- No undocumented endpoints (such as forgot-password/reset-password) were invented.

---

## 4. Platform-Aware Token & Refresh Lifecycle

| Target | Access Token Storage | Refresh Credential Storage | Refresh Request Mechanism |
|---|---|---|---|
| **Native** (Android, iOS, Windows, macOS, Linux) | In-memory (`InMemoryAccessTokenStore`) | OS-encrypted secure storage (`SecureNativeAuthCredentialStorage` via `FlutterSecureStorage`) | Sends `{"refresh": "<token>"}` JSON body; persists rotated refresh token from JSON `refresh` or `Set-Cookie: boycott_refresh=...` |
| **Web** | In-memory (`InMemoryAccessTokenStore`) | None client-side (`WebAuthCredentialStorage`, `persistsClientRefreshCredentials = false`) | Browser `HttpOnly` cookie (`boycott_refresh`, `Path=/api/auth/`) sent via `BrowserHttpClientAdapter(withCredentials: true)` |

### Security & Stability Guarantees
- **No insecure Web persistence:** Web never stores access or refresh tokens in `localStorage`, `sessionStorage`, `SharedPreferences`, or JS-readable cookies (`document.cookie` is never read). On page reload, `AuthApiService.hydrateSession()` silently calls `POST /api/auth/token/refresh/` with `withCredentials: true` to obtain a fresh in-memory access token.
- **Single-flight concurrency (`AuthRefreshCoordinator`):** Concurrent 401 responses share a single `_inFlightRefresh` future cleared in a `try / finally` block (avoiding dangling error futures). Once refreshed, `AuthInterceptor` replays each queued request at most once (`ApiRequestExtra.retryAttempted = true`) with the new `Bearer` token while preserving original headers, query parameters, body, and `CancelToken`.
- **Safe failure handling:**
  - `401` on refresh (`AuthenticationFailure`) clears the local in-memory access token and native secure refresh storage.
  - `403` (`AuthorizationFailure`) clears the in-memory access token.
  - Network timeouts, offline errors, or `5xx` server errors during refresh preserve native refresh credentials so users are not logged out while offline.
- **Dedicated refresh `Dio`:** `ApiClient` uses a separate unintercepted `_refreshDio` instance so refresh calls never re-enter `AuthInterceptor` and cannot trigger recursive refresh loops.
- **Credential-safe logging:** `RedactingLogInterceptor` + `NetworkLogSanitizer` scrub sensitive headers, JSON auth fields, passwords, JWTs, cookies, and `?st=` stream-ticket parameters before printing logs (and logging defaults to disabled in `production`).

---

## 5. Error Mapping Contract

`AppFailureMapper` and `ApiErrorResponse` normalize transport failures and Django REST error payloads (`{"error": {"code": "...", "message": "...", "details": ...}}`) into typed `AppFailure` classes:
- `400` -> `ValidationFailure` (preserves field `details`)
- `401` -> `AuthenticationFailure` (`UNAUTHORIZED`, `INVALID_CREDENTIALS`, `NO_REFRESH_TOKEN`, `INVALID_TOKEN`)
- `403` -> `AuthorizationFailure` (`FORBIDDEN`, `FORBIDDEN_ORIGIN`, `PLAYBACK_NOT_PERMITTED`, `DOWNLOAD_NOT_PERMITTED`)
- `404` -> `NotFoundFailure` (`NOT_FOUND`, `PROVIDER_NOT_FOUND`, `LYRICS_NOT_FOUND`)
- `429` -> `RateLimitFailure` (parses `Retry-After` header into `Duration`)
- `5xx` -> `ServerFailure` (`PROVIDER_UPSTREAM_ERROR`, `STREAM_UNAVAILABLE`, `DOWNLOAD_TRANSFER_FAILED`)
- Timeouts / DNS / TLS / socket errors -> `NetworkFailure` (`isTimeout` distinguished)
- Malformed JSON -> `UnexpectedFailure(code: 'INVALID_RESPONSE_FORMAT')`
- Cancellations -> `UnexpectedFailure(code: 'REQUEST_CANCELLED')`

---

## 6. Dependency & Platform Compatibility Audit (`flutter_secure_storage: ^11.2.0`)

- **Android:** Compatible with `compileSdk = flutter.compileSdkVersion` (`36`), `minSdk = 24`, Java `17`, and `tink-android` without Kotlin Gradle Plugin or AGP conflicts.
- **Linux:** `flutter_secure_storage_linux` requires `libsecret-1` headers at build time (`libsecret-1-dev` added to `.github/workflows/flutter-ci.yml`).
- **Windows / macOS / iOS:** Compatible with existing deployment targets (DPAPI / Keychain) with no extra platform overrides required.
- **Web:** Isolated behind conditional imports (`if (dart.library.js_interop)`); Web builds omit `flutter_secure_storage` native channels cleanly.

---

## 7. Verification Results Observed

All commands below were executed against the final edited workspace state using Flutter `3.50.2` / Dart `3.14.2`:

| Check | Command | Result |
|---|---|---|
| Dependency resolution | `flutter pub get` | Passed (`flutter_secure_storage: ^11.2.0` resolved cleanly) |
| Formatting check | `dart format --output=none --set-exit-if-changed lib test` | Passed (`67 files (0 changed)`) |
| Static analysis | `flutter analyze` | Passed (`No issues found!`) |
| Focused unit tests | `flutter test test/core test/app` | Passed (`39/39` tests passed) |
| Full test suite | `flutter test` | Passed (`42/42` tests passed, including `test/widget_test.dart`) |
| Web build (WASM dry-run) | `flutter build web` | Passed (`Wasm dry run succeeded.`, built `build/web`) |
| Native platform-boundary scan | `grep` across shared/Web core & DI modules | Passed (zero `dart:io`, `localStorage`, `sessionStorage`, or `document.cookie` usage) |

### Test Coverage Added in Phase 3.2
- `test/core/config/app_config_test.dart`: `staging` parsing, HTTPS requirement, trailing `/api` normalization, and `resolveUrl(...)`.
- `test/core/errors/app_failure_mapper_test.dart`: `FormatException`, `400`/`401`/`403`/`404`/`429` (`Retry-After`)/`502` Django envelope mapping, and timeout classification.
- `test/core/storage/storage_boundaries_test.dart`: Web vs native `AuthCredentialStorage` separation and non-persistence guarantees.
- `test/core/network/api_client_test.dart`: headers, `Bearer` injection, `PaginatedResponse` parsing, Django error mapping, malformed JSON, timeouts, `requiresAuth: false` bypass, `CancelToken` cancellation, native refresh + rotation + single retry, Web `withCredentials: true` cookie refresh, single-flight concurrent 401 coalescing, anti-loop protection, offline credential preservation, and log redaction.
- `test/core/network/auth_api_service_test.dart`: `register`, `login` (including `Set-Cookie` capture and JSON `refresh`), native `logout`, Web `hydrateSession` + `logout`, `getMe`, `updateMe`, and `changePassword`.
- `test/app/di/injection_test.dart`: singleton resolution and disposal of `ApiClient`, `AuthRefreshCoordinator`, `AuthApiService`, and `AuthCredentialStorage`.

---

## 8. Git Status, Local Verification, and Cloud CI Notes

- **Git repository metadata unavailable in workspace:** `.git` is not present in `/app/applet`, so creating/checking out `feature/phase-3-2-networking-foundation`, committing, and pushing to `Ajinkumar-project/boycott-subscription-modern` could not be performed inside this environment. Please create `feature/phase-3-2-networking-foundation` from `main` in your local/remote Git checkout, stage these changes, commit, and push to trigger GitHub Actions.
- **Unrun native builds in this container:** Java, Android SDK, Windows, Linux GTK/libsecret desktop build tools, macOS, and iOS Xcode toolchains are not installed in this Linux container. Only `dart format`, `flutter analyze`, `flutter test`, and `flutter build web` ran locally; Android, Windows, Linux, macOS, and iOS builds require verification on the GitHub Actions matrix in `.github/workflows/flutter-ci.yml`.
- **Backend integration items to confirm during Phase 3.3+ integration:**
  - Verify deployed Django CORS/cookie settings (`CORS_ALLOW_CREDENTIALS = True`, `CSRF_TRUSTED_ORIGINS`, `SameSite` / `Secure` attributes) for cross-origin Flutter Web cookie refresh (`POST /api/auth/token/refresh/`) and logout.
  - Verify whether native clients receive `refresh` in the JSON payload or solely via `Set-Cookie: boycott_refresh=...` on `login`/`register`/`token/refresh` (both paths are supported by `AuthRefreshCoordinator`).

---

**Phase 3.2 Status:** Complete and ready for review. Phase 3.3 has **not** been started pending your approval.
