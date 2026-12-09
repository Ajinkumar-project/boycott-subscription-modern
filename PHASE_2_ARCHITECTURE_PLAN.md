# Boycott Sub — Phase 2: Flutter Architecture & Backend Integration Blueprint

> **Inspection-Only Planning Document — No Source Code Modified**
>
> **Verification & Provenance Status:**
> 1. **`[PDF-Verified]` Authoritative Backend API PDF (All 17 Pages):** `boycott-sub-backend-api-documentation` (v1.0) has been read completely from Page 1 through Page 17 and mapped across all 13 modules (73 endpoints).
> 2. **`[Owner-Supplied Backend Reference — Direct Repo Inaccessible]`:** The Phase 2.1 continuation brief supplied backend clarifications referencing `https://github.com/Ajinkumar-project/music-` (`backend/apps/...`). Direct inspection of that repository in this environment failed (`git clone` exited 128: `fatal: could not read Username for 'https://github.com'`; GitHub REST API returned `HTTP 404 Not Found`), indicating the repo is private or requires credentials absent from this container. Those clarifications are recorded below with their referenced file paths as owner-supplied specifications awaiting direct code read.
> 3. **Upstream Provider Distinction (`[PDF-Verified]`):** The Flutter app communicates **exclusively with the personal Django REST API** (`/api/...`). Internally, Django uses **JioSaavn** and **LRCLIB** as upstream providers; Flutter never calls JioSaavn, LRCLIB, iTunes, or Paxsenix directly and does not perform client-side DES decryption.
> 4. **Workspace Disk State:** The current workspace still holds the Turn 1 React rewrite on disk rather than the restored Flutter repository (`lib/`, `pubspec.yaml`, `android/`, etc.), so Section 12 legacy bug verification continues to reference the verified snapshot in `PROJECT_AUDIT.md`.

---

## 1. Executive Summary

We are modernizing **Boycott Sub** from a single-platform prototype Flutter app tightly coupled to direct JioSaavn/Paxsenix scraping into a **cross-platform (Android, iOS, Web, Windows, macOS, Linux), offline-first, authenticated music streaming client** powered by our **Django 5 + DRF + SimpleJWT** backend and redesigned in **Google Stitch**.

Combining the 17-page backend API specification (`[PDF-Verified]`) with the owner-supplied backend clarifications (`[Owner-Supplied Backend Reference]`):
- **Normalized Catalog (`[PDF-Verified]`):** Uniform `NormalizedSong` objects with automatic `500x500` HTTPS `saavncdn.com` artwork upgrades.
- **Built-in Web & Range Streaming (`[PDF-Verified]` + `[Owner-Supplied]`):** `POST /api/playback/resolve/` accepts native requests lacking an `Origin` header, mints signed stream tickets (`?st=`) that expire after **900 seconds (15 minutes)**, and `GET /api/playback/stream/<provider_song_id>/` supports `HTTP 200/206` byte-range seeking with either `Authorization: Bearer` or `?st=`. Flutter must re-resolve playback when `?st=` expires.
- **Rich Server Personalization & Preferences (`[PDF-Verified]`):** Full `settings_data` (Smart Queue 2.0 discovery balance, EQ bands/presets, crossfade, skip silence, privacy mode, theme, accent color, layout density), personalized mixes, track feedback (including refreshed `deleted` summary on `DELETE`), listening history, and analytics.
- **Clear Separation Between Server Downloads & Device Downloads (`[PDF-Verified]` + `[Owner-Supplied]`):** The backend offers direct tagged M4A streaming (`/api/downloads/direct/<id>/`), lyrics attachment downloads (`/api/songs/<id>/lyrics/download/`), and synchronous server-side `DownloadRecord` creation (`POST /api/downloads/` returning `201` with `status` choices `queued | downloading | completed | failed | cancelled`). **Device-side offline playback** still requires downloading and storing audio + lyrics locally on the client (`Drift` + app-managed storage).

---

## 2. Verified Current Project Structure

### Present on Disk
- `PROJECT_AUDIT.md`, `PHASE_2_ARCHITECTURE_PLAN.md`, `PHASE_2_API_ENDPOINT_MAPPING.md`
- `public/assets/aistudio/boycott-sub-backend-api-documentation_932eea32.pdf` (17-page authoritative backend spec)
- `assets/icon/`, `docs/` (showcase HTML/JS/CSS + 19 Android screenshots)
- Turn 1 React rewrite (`src/`, `server.ts`, `package.json`, etc.)

### Not Present on Disk in Current Workspace
- Restored Flutter repository files (`pubspec.yaml`, `analysis_options.yaml`, `lib/**`, `test/**`, `android/**`, `ios/**`, `web/**`, `windows/**`, `macos/**`, `linux/**`). Must be restored before Phase 3 implementation begins.

---

## 3. Current Architecture Assessment

Based on the verified `lib/` snapshot documented in `PROJECT_AUDIT.md`:
- **Legacy Issues:** `AudioPlayer` instantiated in `MyApp.build()`, uncancelled stream subscriptions inside Cubits, global mutable lists (`nowplayingdata`, `favoriteSongs`, 8 playlist arrays), `void async` functions inside `FutureBuilder`, raw `http.get` inside UI (`search.dart`), synchronous `Directory.listSync()` in `build()`, hardcoded DES decryption in client (`decoder.dart`), and 6 unused dependencies in `pubspec.yaml`.
- **What Changes with the New Django Backend:** Client-side DES decryption (`dart_des`), `html_unescape` workarounds for raw JioSaavn strings, direct `jiosaavn.com`/`itunes.apple.com`/`lyrics.paxsenix.org` calls, and hardcoded playlist codes in `playlist_collection.dart` are **completely retired from Flutter**, replaced by typed calls to the Django `/api/` endpoints.

---

## 4. Complete Backend API Mapping

All **73 documented endpoint operations** across all **13 modules** (Health, Auth/Profile/Preferences, Home & Discovery, Search & Autocomplete, Catalog Details, Lyrics, Playback & Streaming, Downloads, Personal Library, User Playlists, Listening History, Smart Queue & Recommendations, and Analytics) are documented individually in **`PHASE_2_API_ENDPOINT_MAPPING.md`**.

**Trailing Slash Requirement (PDF Page 1):** Every Django endpoint **requires a trailing slash** before query parameters (e.g., `/api/playback/stream/dRAtNrGk/?quality=320&st=...`). All `Dio` path constants must enforce this strictly.

---

## 5. Authentication Architecture (`[PDF-Verified]` + `[Owner-Supplied Backend Reference]`)

### Documented Backend Auth Contract
- **Access & Refresh Lifetimes (`[PDF-Verified]` + `[Owner-Supplied]`):** Default access token TTL is **15 minutes** (`Authorization: Bearer <access>`). Refresh token TTL is **14 days**, with **refresh token rotation and blacklisting enabled**.
- **Refresh Storage & Native Fallback (`[PDF-Verified]` + `[Owner-Supplied]`):** Cookie authentication uses `HttpOnly` cookie **`boycott_refresh`** (scoped to `/api/auth/`). On `POST /api/auth/token/refresh/` and `POST /api/auth/logout/`, native clients can also send the refresh token in the JSON body (`{"refresh": str}`). *(Note: PDF Pages 1 & 5 show `POST /api/auth/register/` and `POST /api/auth/login/` returning `{"tokens": {"access": "..."}, "user": {...}}` and setting `boycott_refresh` via cookie; whether `login`/`register` can ever return a JSON `refresh` field remains unverified directly against the private backend repo, so native clients should persist cookies via `PersistCookieJar`.)*
- **Origin Validation (`[PDF-Verified]` + `[Owner-Supplied]`):** `is_trusted_origin` is enforced on refresh, logout, and playback stream resolution, and **accepts requests with a missing `Origin` header** (allowing Android, iOS, Windows, macOS, and Linux clients without spoofing headers).
- **Account Management & Password Reset Limitation (`[PDF-Verified]` + `[Owner-Supplied]`):** Supports `GET/PATCH/DELETE /api/auth/me/` (deletion requires `{"password": str}`), `POST /api/auth/change-password/`, `GET/PATCH /api/auth/preferences/`, `POST /api/auth/preferences/reset/` *(PDF path; resets user preferences only — strictly distinct from password reset; owner prompt also referenced `/api/preferences/reset/`, flagged for `urls.py` verification)*, and `POST /api/auth/support/report/` (`20/min`). **No forgot-password or reset-password endpoint exists** in the account URL configuration; do not invent or wire one.

### Cross-Platform Cookie & Session Handling

| Platform | Access Token Storage | `boycott_refresh` Cookie / Body Handling | Refresh Request Behavior | Key Caveats |
|---|---|---|---|---|
| **Android / iOS / Windows / macOS / Linux** | In-memory (`TokenStore`) | `PersistCookieJar` (`cookie_jar` + `dio_cookie_manager`) persisted in app-private storage encrypted via key in `flutter_secure_storage` | `CookieManager` attaches `boycott_refresh` on `/api/auth/token/refresh/` and `/api/auth/logout/`; JSON `{"refresh": str}` also accepted by backend if available. Missing `Origin` is accepted by `is_trusted_origin`. | Because PDF shows `login`/`register` issuing `boycott_refresh` via `Set-Cookie`, **native clients must persist cookies across restarts** via `PersistCookieJar`. |
| **Web** | **In-memory only** (`AuthSessionMemoryStore` — never `localStorage` or `SharedPreferences`) | **Browser-managed automatically** (`HttpOnly` cookie invisible to Dart/JS) | `Dio` configured with `BrowserHttpClientAdapter(withCredentials: true)` so browser attaches `boycott_refresh` on `/api/auth/*`. | `dio_cookie_manager` excluded on Web via conditional import. **Web cookie/CORS configuration (`CORS_ALLOW_CREDENTIALS = True`, `CORS_ALLOWED_ORIGINS`, `CSRF_TRUSTED_ORIGINS`, `SameSite=None; Secure` vs `SameSite=Lax`) still requires validation against the production deployment.** |

### Concurrency, Session Expiry & Logout
1. **Single-Flight Refresh Lock (`QueuedInterceptor` + `Completer`):** Because `boycott_refresh` **rotates and blacklists** the prior token on every refresh, two simultaneous `401` refreshes would invalidate the user's session. All `401` retries queue behind one `_refreshCompleter`, using a separate unintercepted `_refreshDio` instance.
2. **Proactive Refresh & Cold Boot:** On Splash (all platforms, especially Web where memory access token clears on reload), call `POST /api/auth/token/refresh/` first; if `200`, call `GET /api/auth/me/` + `GET /api/auth/preferences/` and enter Home. If `401 NO_REFRESH_TOKEN` / `INVALID_TOKEN`, clear local session and route to Login (while allowing Offline Library playback if downloaded tracks exist on native).
3. **Account Deletion (`DELETE /api/auth/me/`) & Logout:** Clear in-memory access token, wipe `PersistCookieJar`, clear user-scoped caches (Library/History/Recommendations/Server Download list), and reset `AuthBloc`.

---

## 6. Proposed Flutter Architecture

### Retaining & Upgrading `flutter_bloc`
- **Retain `flutter_bloc` (`^9.1.1`)** + add `bloc_concurrency` (`restartable()` for search/playback resolution, `droppable()` for duplicate button taps) and `equatable` for immutable state comparison.
- Replace raw global mutable lists and `build()`-time Cubit calls with clean feature Blocs consuming repository interfaces.

### Feature-First Layered Architecture
```text
lib/
├── main.dart
├── app/
│   ├── app.dart                     # MaterialApp.router + root BlocProviders
│   ├── config/app_config.dart       # --dart-define-from-file (API_BASE_URL, APP_ENV)
│   ├── di/service_locator.dart      # get_it registrations
│   ├── router/app_router.dart       # go_router + Auth/Offline guards + responsive ShellRoute
│   └── theme/                       # Stitch theme tokens, light/dark ColorSchemes, accent map
├── core/
│   ├── error/                       # AppFailure sealed hierarchy + ErrorMapper (PDF error codes)
│   ├── logging/app_logger.dart      # Debug-only logger redacting Authorization, Cookie, passwords, ?st=
│   ├── network/
│   │   ├── api_client.dart          # Centralized Dio + Web/Native adapters
│   │   ├── auth_interceptor.dart    # Bearer JWT + single-flight boycott_refresh lock
│   │   └── retry_interceptor.dart   # Idempotent GET retries + 429 Retry-After backoff
│   ├── platform/                    # Conditional imports: cookie_storage, local_media_store
│   ├── storage/app_database.dart    # Drift SQLite DB (offline tracks, synced preferences cache, telemetry queue)
│   └── utils/                       # lrc_parser, url_resolver, filename_sanitizer
└── features/
    ├── auth/                        # Register, Login, Refresh, Logout, Me, ChangePassword
    ├── home/                        # Home feed, Browse, Trending, Charts
    ├── search/                      # Suggestions + Paginated Songs/Albums/Artists/Playlists
    ├── catalog/                     # Song/Album/Artist/ProviderPlaylist details
    ├── player/                      # AudioPlayerService, BoycottAudioHandler, PlayerBloc, NowPlaying, Queue, Miniplayer
    ├── lyrics/                      # LyricsRepository (API + local sidecar), LyricsBloc, FullLyricsScreen
    ├── downloads/                   # Device DownloadManager + Server Download sync + DownloadsScreen
    ├── library/                     # Favorites, Saved Albums, Followed Artists, Saved Provider Playlists, History
    ├── playlists/                   # User Playlists CRUD + Add/Reorder/Remove tracks
    ├── recommendations/             # Personalized Recs, Daily Discovery/Deep Cuts mixes, Feedback, Smart Queue 2.0
    ├── analytics/                   # Listening Summary screen
    └── settings/                    # Preferences sync (EQ, crossfade, skip silence, Smart Queue, theme/accent, privacy), Support Report
```

---

## 7. Dependency Recommendations

| Package | Purpose | Android | iOS | Web | Windows | macOS | Linux | Notes |
|---|---|---|---|---|---|---|---|---|
| `flutter_bloc` (`^9.1.1`) + `bloc_concurrency` + `equatable` | Event-driven state management | Yes | Yes | Yes | Yes | Yes | Yes | Retain `flutter_bloc`; retire global mutable state. |
| `dio` (`^5.9.0`) | Centralized HTTP, streaming downloads, progress | Yes | Yes | Yes | Yes | Yes | Yes | Replaces `package:http`; uses `BrowserHttpClientAdapter(withCredentials: true)` on Web. |
| `cookie_jar` + `dio_cookie_manager` | Persist `boycott_refresh` cookie on native | Yes | Yes | **No** | Yes | Yes | Yes | Conditional import (`dart:io` only). |
| `flutter_secure_storage` | Encrypt cookie store key & local secrets | Yes | Yes | Limited | Yes | Yes | Yes | Do **not** store auth tokens on Web; Linux requires `libsecret`. |
| `get_it` | Dependency injection | Yes | Yes | Yes | Yes | Yes | Yes | Singleton `ApiClient`, `AudioHandler`, `AppDatabase`, Repos. |
| `go_router` | Declarative navigation, Web URLs, auth guards | Yes | Yes | Yes | Yes | Yes | Yes | Supports mobile `NavigationBar` + desktop/tablet `NavigationRail` `ShellRoute`. |
| `just_audio` (`^0.10.5`) | Audio playback & range streaming | Yes | Yes | Yes | With `media_kit` | Yes | With `media_kit` | Pair with `just_audio_media_kit` + `media_kit_libs_audio` for Windows/Linux. |
| `audio_service` + `audio_session` | Background playback, lock-screen controls, audio focus | Yes | Yes | Partial | SMTC | Yes | MPRIS | Replaces beta `just_audio_background`. |
| `drift` + `drift_flutter` | Relational local DB (replaces legacy `hive` v2) | Yes | Yes | Yes (WASM) | Yes | Yes | Yes | Stores `offline_tracks`, cached preferences, and offline `pending_telemetry`. |
| `path_provider` (`^2.1.5`) | App-managed private directories | Yes | Yes | **No** | Yes | Yes | Yes | Guarded behind `LocalMediaStore` abstraction. |
| `cached_network_image` | Cached `500x500` artwork loading | Yes | Yes | Yes | Yes | Yes | Yes | Replaces uncached `Image.network` + unused `flutter_cache_manager`. |
| `connectivity_plus` | Network state monitoring | Yes | Yes | Yes | Yes | Yes | Yes | Triggers offline mode & telemetry queue flush. |
| `json_annotation` / `json_serializable` | Type-safe DTO parsing | Yes | Yes | Yes | Yes | Yes | Yes | Eliminates manual `fromJson` type mismatches. |

**Removed Legacy Packages:** `dart_des` (decryption moved to Django backend), `ytmusicapi_dart`, `youtube_explode_dart`, `jiosaavn`, `http`, `uri`, `html`, `html_unescape` (unless legacy unescaping needed), `hive`/`hive_flutter`, `just_audio_background`, `metadata_god`/`media_store_plus` (optional only if explicit public "Export to Device Downloads" is requested; backend `/api/downloads/direct/` already embeds MP4/iTunes metadata & cover art!).

---

## 8. Centralized API Client Design

- **Base URL Configuration:** Supplied via `--dart-define-from-file=env/<env>.json` (`API_BASE_URL`), validated in `AppConfig` (`https://` required in prod). Never hardcoded.
- **Relative Stream URL Resolution:** Because `/api/playback/resolve/` returns relative `"stream_url": "/api/playback/stream/..."`, `ApiClient` exposes `resolveUrl(String relativeOrAbsolute)` combining `AppConfig.apiBaseUrl` origin with the returned path.
- **Rate-Limit Compliance (`anon: 240/min`, `user: 600/min`, `auth: 20/min`):**
  - Search suggestions debounced (`350ms`) + `restartable()`.
  - Telemetry progress throttled (e.g., every 15–30s + state transitions `start`/`pause`/`complete`/`skip`) rather than per-second polling.
  - `429 RATE_LIMITED` parses `Retry-After` and surfaces friendly cooldown UI on auth/support endpoints (`20/min`).
- **Error Mapping:** All non-2xx responses parse `{"error": {"code": "...", "message": "...", "details": ...}}` into typed `AppFailure` subclasses (`ValidationFailure`, `UnauthorizedFailure`, `ForbiddenOriginFailure`, `PlaybackDisabledFailure`, `DownloadDisabledFailure`, `RateLimitFailure`, `UpstreamFailure`, `NetworkFailure`).
- **Credential-Safe Logging:** Redacts `Authorization`, `Cookie`, `Set-Cookie`, password fields, and `?st=` stream ticket tokens in debug logs; disabled in release.

---

## 9. Music Player Architecture

### Canonical `PlayerState`
Managed by `PlayerBloc` + `BoycottAudioHandler` (`BaseAudioHandler`):
- `queue`: `List<QueueItem>` (`NormalizedSong` + `sourceType`: `remoteStream` | `localOffline` + optional `localPath` / `streamUrl` / `selectedQuality`)
- `originalQueue`: `List<QueueItem>`
- `currentIndex`: `int?` (`null` when empty — prevents `-1` `RangeError`)
- `status`: `idle | resolving | buffering | playing | paused | completed | error`
- `position`: `Duration` (clamped `0 <= position <= duration`)
- `duration`: `Duration`
- `bufferedPosition`: `Duration`
- `shuffleEnabled`: `bool`
- `repeatMode`: `off | one | all`
- `volume`: `double` (defaults from `preferences.settings_data.default_volume`)
- `smartQueueEnabled`: `bool` (synced with `preferences.settings_data.smart_queue_enabled`)
- `sourceContext`: `String` (e.g., `"home"`, `"search"`, `"playlist"`, `"downloads"` for telemetry)

### Streaming vs. Offline Playback Resolution
1. **Local First:** Check Drift `offline_tracks` by `song.id` / `provider_id`. If `status == completed` and local audio file exists, play directly from `AudioSource.file(localAudioPath)` (or Web Blob URL) with local `.lrc`/`.txt` sidecar—zero network required.
2. **Remote Stream Resolution (`POST /api/playback/resolve/` + `GET /api/playback/stream/<provider_song_id>/`):** Otherwise call `POST /api/playback/resolve/` (`{"provider_id": ..., "quality": preferredQuality, "mode": "play"}`), construct full HTTPS URL from `playback.stream_url` (which includes `?quality=...&st=<signed_token>`), and feed `just_audio`:
   - On **Web**, HTML5 `<audio>` plays `<origin>/api/playback/stream/<id>/?quality=...&st=...` directly without needing custom `Authorization` headers.
   - On **Native**, `just_audio` plays via `?st=` (or Bearer header), supporting `200`/`206 Partial Content` HTTP `Range` requests with `Content-Length`, `Content-Range`, `Accept-Ranges: bytes`, and `Cache-Control: no-store`.
   - **Signed Ticket Expiry (900s / 15 min) & Re-Resolution:** `[Owner-Supplied]` Signed stream tickets expire after **900 seconds**. Whenever playback resumes/seeks after a long pause or receives `401 UNAUTHORIZED`, `PlayerBloc` must **re-call `POST /api/playback/resolve/`**, swap to the fresh `stream_url`, and seek back to `position`.
   - If `preferences.settings_data.preload_next_track` is enabled, optionally pre-resolve next queue item with `"mode": "preload"`.
3. **Telemetry & Smart Queue 2.0 Integration:**
   - Emit `POST /api/playback/events/` & `/api/playback/progress/` (honoring `private_listening_mode` and `record_listening_history`; queuing locally in Drift if offline).
   - When `smartQueueEnabled` is true and queue nears end, query `GET /api/recommendations/similar/<provider_song_id>/` passing user `discovery_balance`, `exclude_recent`, `dismissed_ids`, `more_like_ids`, `less_like_ids`, and `explicit` settings.
4. **Audio Settings Support:** Apply `default_volume`, `crossfade_seconds`, `skip_silence`, and `eq_preset`/`eq_bands` where supported per platform (`AndroidEqualizer` on Android; graceful capability checks on iOS/Web/Desktop).

---

## 10. Full Offline Architecture (Server Downloads vs. Device Downloads)

### Critical Distinction
- **Server Downloads (`/api/downloads/`, `<id>/`, `<id>/status/`, `<id>/file/`, `<id>/lyrics/`):** Files created, tagged, and persisted **on the Django backend** (`[Owner-Supplied: backend/apps/playback/views.py, models.py]`). `POST /api/downloads/` currently performs transfer synchronously and returns HTTP `201` with a `download` object (`id`, `status`, `actual_quality`, `container`, `codec`, `base_filename`, `lyrics_ext`, `file_size_bytes`; normally `status: "completed"`, or HTTP `502 DOWNLOAD_TRANSFER_FAILED` on failure). `DownloadRecord.status` enum values are `queued`, `downloading`, `completed`, `failed`, and `cancelled`.
- **Device Downloads (Flutter Offline Library):** Files persisted **locally on the user's device** for true internet-free playback. Even if the user calls `POST /api/downloads/`, offline playback **cannot work without downloading the audio & lyrics onto the device**.

### Device Offline Pipeline
1. **Preflight:** Call `POST /api/downloads/resolve/` (`{"provider_id": ..., "quality": downloadQuality}`). Handles `403 DOWNLOAD_NOT_PERMITTED`.
2. **Duplicate Prevention:** Check Drift `offline_tracks` by `provider_id` (`song.id`). Skip if already `completed` at equal/higher quality.
3. **Device Acquisition:**
   - **Audio:** Stream `GET /api/downloads/direct/<provider_song_id>/?quality=<selected>` (already tagged M4A with embedded cover art + iTunes metadata!) via `Dio.download` to `<appSupport>/offline_media/audio/<provider_id>.m4a.part` -> atomic rename to `.m4a`. *(Alternatively, if syncing server-persisted records: `POST /api/downloads/` -> fetch `<id>/file/` & `<id>/lyrics/`.)*
   - **Lyrics Sidecar:** Fetch `GET /api/songs/<provider_song_id>/lyrics/download/` into `<appSupport>/offline_media/lyrics/<provider_id>.lrc` (or `.txt`); handle `404 LYRICS_NOT_FOUND` gracefully without failing the track download.
   - **Metadata & Artwork:** Store normalized `NormalizedSong` JSON + `actual_quality`, `file_size_bytes`, `base_filename`, `lyrics_ext`, `downloaded_at`, and optional `server_download_id` in Drift `offline_tracks`; cache `500x500` artwork locally.
4. **Resumable / Interrupted Recovery:** On startup, mark any `downloading` rows as `paused`/`failed`; support HTTP `Range` resume or clean retry; verify file existence on disk.
5. **Rename, Delete & Storage Usage:**
   - Rename updates `display_filename` in Drift (keeping `<provider_id>.m4a` internal filename stable!) and calls `PATCH /api/downloads/<id>/` if linked to a server download.
   - Delete removes local `.m4a`, `.lrc`/`.txt`, Drift row, and optionally `DELETE /api/downloads/<id>/`.
   - Storage usage computed asynchronously via SQLite `SUM(file_size_bytes)` verified against disk.

### Explicit Web Offline Limitations
- **No `dart:io` filesystem:** Web stores downloaded M4A blobs & LRC strings in **IndexedDB / OPFS** via Drift WASM / `idb_shim`, played via `URL.createObjectURL(blob)`.
- **Browser Constraints:** Subject to browser storage quotas, evictable unless `navigator.storage.persist()` is granted, **cleared automatically on Private/Incognito exit**, and no background downloads after tab closure. UI must explicitly inform Web users of these browser limits.

---

## 11. Cross-Platform Capability Matrix

| Capability | Android | iOS | Web | Windows | macOS | Linux |
|---|---|---|---|---|---|---|
| **Auth (`boycott_refresh`)** | `PersistCookieJar` | `PersistCookieJar` | Browser `HttpOnly` cookie (`withCredentials`) | `PersistCookieJar` | `PersistCookieJar` | `PersistCookieJar` |
| **Background Audio** | `ForegroundService` | `UIBackgroundModes: audio` | Active tab/PWA only | App process | App process | App process |
| **OS Media Controls** | MediaStyle Notification | Control Center / Lock screen | Browser MediaSession | Windows SMTC | macOS Now Playing | MPRIS D-Bus |
| **Streaming (`?st=` + `Range`)** | `just_audio` (`206`) | `just_audio` (`206`) | HTML5 `<audio>` (`?st=`, `206`) | `just_audio_media_kit` | `just_audio` | `just_audio_media_kit` |
| **Audio EQ / Crossfade / Skip Silence** | Supported (`AndroidEqualizer` etc.) | Partial (no Android EQ pipeline) | Basic volume/playback only | Partial (`media_kit` filters) | Partial | Partial (`media_kit`) |
| **Offline Storage** | App Support dir + Drift SQLite | App Support dir + Drift SQLite | IndexedDB/OPFS blobs (evictable) | AppData + Drift SQLite | App Support + Drift SQLite | XDG Data + Drift SQLite |
| **Secure Storage** | Android Keystore | iOS Keychain | In-memory only (no secret storage) | Windows DPAPI | macOS Keychain | `libsecret` |

---

## 12. Existing Bug Verification (vs. `PROJECT_AUDIT.md`)

Because the restored Flutter repository is not present on disk in this container (only the Turn 1 React rewrite + the backend PDF), none of the 15 legacy Dart issues from `PROJECT_AUDIT.md` can be re-verified against new Flutter commits:
- **All 15 items** (`AudioPlayer` in `build()`, uncancelled stream listeners, global mutable lists, 56 Home API calls in `build()`, `Future(voidAsync)`, unencoded search query, missing search debounce/broken clear button, `PlayIndex(-1)` invalid indexing, unclamped seek `Slider`, sync `listSync()` in `build()`, download folder mismatch, `lrc.toString()` lyrics sidecar bug, deprecated `ConcatenatingAudioSource`, hardcoded dimensions, and debug release signing) remain **Confirmed in prior `PROJECT_AUDIT.md` snapshot / Unable to verify against restored source**.

---

## 13. Stitch Design-System Plan

- **Theme Parity with Backend `preferences`:** Support `"dark"`, `"light"`, and `"system"` themes, backend `accent_color` presets (e.g., `"crimson"` and mapped palette tokens with WCAG AA contrast validation), `layout_density` (`"comfortable"` / `"compact"`), `show_lyrics`, and `show_visualizers` toggles!
- **Typography & Spacing:** 2-font system (display + readable body) with `tabular-nums` for track durations, EQ dB/ms values, analytics minutes, and storage bytes; 4/8pt spacing scale.
- **Responsive Breakpoints:**
  - `<600dp` Mobile: Bottom `NavigationBar` + Miniplayer above nav bar.
  - `600–1024dp` Tablet: `NavigationRail` + multi-column grids + persistent bottom player.
  - `>=1024dp` Desktop/Web: Extended sidebar `NavigationRail` + full-width bottom player bar + optional Now Playing / Queue / Lyrics side panel.

---

## 14. Screen Inventory for Google Stitch

1. **Splash** — Silent `POST /api/auth/token/refresh/` session bootstrap + offline fallback check.
2. **Onboarding** — Intro to Boycott Sub -> Login / Register / Offline Downloads.
3. **Login** — Email + password (`POST /api/auth/login/`), validation & `429` cooldown feedback.
4. **Registration** — Email, password, confirm password, display name (`POST /api/auth/register/`).
5. **Forgot Password (Omitted — Confirmed API Gap):** Account URLs do **not** expose forgot-password or reset-password endpoints (preferences reset `/api/auth/preferences/reset/` is unrelated). Do **not** invent an endpoint or implement a Forgot Password flow in Stitch/Flutter unless backend support is added later.
6. **Home** — Language selector + `GET /api/home/` browse shelves + personalized shelves (Recently Played, Recommended For You with reason badges, Favorite Artists, User Playlists).
7. **Search** — Debounced `GET /api/search/suggestions/` + recent searches from `recommendation_notes`.
8. **Search Results** — Tabbed paginated `GET /api/search/{songs|albums|artists|playlists}/`.
9. **Browse / Discovery** — `GET /api/discover/browse/`, `trending/`, `charts/` by language.
10. **Album Details** — `GET /api/albums/<id>/` + Save Album toggle + Play/Download.
11. **Artist Details** — `GET /api/artists/<id>/` + Follow toggle + Top Albums + paginated `/songs/`.
12. **Playlist Details** — Dual mode: Provider Playlist (`GET /api/provider-playlists/<token>/`) & User Playlist (`GET /api/playlists/<id>/` with Edit, Delete, Add, Drag-to-Reorder, Remove).
13. **Now Playing** — Artwork, quality badge, 2-line synced lyrics preview, clamped seek bar, Shuffle/Repeat/Prev/Play-Pause/Next, Favorite, Add to Playlist, Download, Smart Queue & Lyrics triggers.
14. **Queue** — Active queue + Smart Queue 2.0 (`GET /api/recommendations/similar/<id>/`) with reason labels & `dismiss` / `more_like` / `less_like` feedback.
15. **Lyrics** — `GET /api/songs/<id>/lyrics/` synced auto-scrolling LRC / plain text / instrumental badge + tap-to-seek + offline `.lrc`/`.txt` sidecar fallback.
16. **Favorites** — `GET/POST/DELETE /api/library/favorites/`.
17. **Library** — `GET /api/library/` overview (Favorites, User Playlists, Saved Albums, Followed Artists, Saved Provider Playlists, Recently Played, Device Downloads).
18. **Downloads** — Device Offline Library (play without internet, progress/retry, rename, delete, storage usage) + optional Server Downloads sync (`GET /api/downloads/`).
19. **Recommendations** — `GET /api/recommendations/` + `mixes/` (*Daily Discovery Mix*, *Deep Cuts & Fresh Finds*) + feedback management.
20. **Settings** — Full `preferences` & `settings_data` controls (Language, Playback/Download Quality, Explicit toggle, Smart Queue & Discovery Balance, Crossfade/Skip Silence/EQ, Theme/Accent/Density, Private Listening & Privacy toggles, Reset Defaults, Support Report, Clear History).
21. **Account / Profile** — `GET/PATCH/DELETE /api/auth/me/`, Change Password, Listening Summary analytics (`GET /api/analytics/summary/`), Logout.

---

## 15. Testing Strategy

- **Automated (`flutter test`):**
  - `ApiClient` & `AuthInterceptor`: Bearer attachment, trailing-slash validation, `401` single-flight refresh (`Completer`) with rotating `boycott_refresh`, `403 FORBIDDEN_ORIGIN`, `429` backoff, standard `{"error": {"code", "message", "details"}}` parsing.
  - DTO golden JSON tests covering all 13 backend modules directly from the PDF examples.
  - `PlayerBloc` & `TrackSourceResolver`: local-first offline resolution, `?st=` relative-to-absolute URL construction, queue bounds (`currentIndex == null`), repeat/shuffle, Smart Queue 2.0 append.
  - `DownloadManager` & Drift DB (`NativeDatabase.memory()`): atomic `.part`, duplicate prevention, crash recovery, rename/delete, storage byte sums, offline telemetry queue.
  - Responsive widget tests (`360dp`, `768dp`, `1440dp`).
- **Physical Device / Manual:** Android background service & scoped storage, iOS Control Center & Keychain, Web `withCredentials` cookie refresh + `<audio>` `?st=` `206` range seeking + IndexedDB quota behavior, Windows/macOS/Linux `media_kit` playback & OS media keys.

---

## 16. Resolved Clarifications vs. Remaining Uncertainties & Deployment Testing

### Resolved from 17-Page PDF + Owner-Supplied Backend References
*(Owner-supplied items cite `https://github.com/Ajinkumar-project/music-` paths; direct code read pending because the repo returned `HTTP 404` / auth failure in this environment.)*
1. **`is_trusted_origin` & Token Lifecycle:** Missing `Origin` is accepted (native clients work without Origin spoofing); JSON `{"refresh": str}` and `HttpOnly` `boycott_refresh` cookie auth are supported; refresh rotation + blacklisting are enabled; access TTL is **15m**, refresh TTL is **14d**.
2. **Stream Ticket (`?st=`) TTL:** Signed `?st=` expires after **900 seconds (15 minutes)**; Flutter must re-call `POST /api/playback/resolve/` when expired.
3. **`POST /api/downloads/` & `DownloadRecord.status` (`backend/apps/playback/views.py`, `models.py`):** Synchronous transfer returning HTTP `201` with `download` (`id`, `status`, `actual_quality`, `container`, `codec`, `base_filename`, `lyrics_ext`, `file_size_bytes`), `502 DOWNLOAD_TRANSFER_FAILED` on error, and `status` choices `queued`, `downloading`, `completed`, `failed`, `cancelled`.
4. **Library, Playlists, Discovery & Feedback Shapes (`backend/apps/library/`, `playlists/`, `home/`, `recommendations/`):** `GET` list endpoints return `{"results": [...]}` with verified item keys; `DELETE /api/recommendations/feedback/` returns refreshed `dismissed_ids`, `more_like_ids`, `less_like_ids`, `items`, `deleted`.
5. **Password Reset Limitation:** Account URL config exposes no forgot-password or reset-password endpoints; preferences reset (`/api/auth/preferences/reset/` in PDF) only resets preferences.

### Remaining Items Requiring Direct Source Inspection, Clarification, or Production Testing
1. **Direct Access to Private Backend Repo:** Grant read access or inspect `https://github.com/Ajinkumar-project/music-` directly to confirm 1:1 serializer/URL parity with the PDF and owner summary.
2. **Production Web Cookie & CORS Validation:** Verify `CORS_ALLOW_CREDENTIALS`, `CORS_ALLOWED_ORIGINS`, `CSRF_TRUSTED_ORIGINS`, and `boycott_refresh` cookie flags (`SameSite=None; Secure` vs `SameSite=Lax`) in the live production Web deployment.
3. **Preferences Reset Route Prefix Check:** Confirm whether Django `urls.py` mounts `POST /api/auth/preferences/reset/` (PDF Pages 2 & 7) or `/api/preferences/reset/` (referenced in Phase 2.1 notes).
4. **Login / Register JSON Refresh Availability:** Confirm in auth views/serializers whether `login`/`register` can also return `refresh` in JSON for native clients or strictly via `boycott_refresh` `Set-Cookie`.
5. **Platform Audio Feature Parity:** Backend `preferences.settings_data` includes `crossfade_seconds`, `skip_silence`, and 5-band `eq_bands`; `just_audio` only exposes `AndroidEqualizer` and `setSkipSilenceEnabled` natively on Android, so iOS/Web/Desktop require capability-gated UI or platform audio pipeline work.

---

## 17. Security Considerations

- In-memory access tokens only; `PersistCookieJar` + `flutter_secure_storage` on native; Web relies strictly on browser-managed `HttpOnly` `boycott_refresh` cookie (`withCredentials: true`).
- Validate `https://` in production `AppConfig`; set `usesCleartextTraffic="false"` on Android release.
- Redact `Authorization`, `Cookie`, `Set-Cookie`, passwords, and `?st=` signed stream tokens from all logs.
- Sanitize `base_filename` / `provider_id` paths; replace Android release debug signing with production keystore.

---

## 18. Risks, Migration Strategy & Phased Implementation Roadmap

### Migration Strategy & Phases
1. **Phase 2B (Pre-Implementation):** Restore Flutter repo to workspace, verify Web CORS/cookie config against staging/prod deployment, and confirm the minor route/serializer details above.
2. **Phase 3 (Foundation):** Clean `pubspec.yaml`, set up `get_it`, `go_router`, `AppConfig`, `Dio` `ApiClient` (enforcing trailing slashes), `Drift` schema, and platform storage/cookie adapters.
3. **Phase 4 (Auth & Preferences):** Implement `AuthBloc`, `AuthInterceptor` single-flight refresh, Profile, Change/Delete Account, Preferences sync, and Support Reports (with Forgot Password omitted).
4. **Phase 5 (Audio & Offline Engine):** Implement `BoycottAudioHandler`, `PlayerBloc` (`?st=` 900s re-resolution + local-first playback + telemetry queue), and Device `DownloadManager` (using `/api/downloads/direct/` + `/api/songs/<id>/lyrics/download/` + optional `/api/downloads/` sync).
5. **Phase 6 (Feature Modules):** Implement Home/Discover, Search/Autocomplete, Catalog Details, Lyrics, Personal Library, User Playlists, History, Smart Queue 2.0, and Analytics repositories + Blocs.
6. **Phase 7 (Google Stitch UI):** Implement Stitch design tokens and responsive screens.
7. **Phase 8 (Testing & Release):** Run automated suite, physical cross-platform QA (including Web cookie/CORS & 900s stream expiry recovery), and release signing.

---

## 19. Decisions Requiring Owner Approval

1. **Workspace Restoration:** Restore the original Flutter repository into this workspace so Phase 3 implementation can begin.
2. **Production Web Cookie / CORS Validation & Route Prefix Check:** Confirm live CORS/cookie behavior for Web and whether Django `urls.py` uses `/api/auth/preferences/reset/` (PDF) or `/api/preferences/reset/`.
3. **Server vs. Device Downloads Sync:** Confirm whether device offline downloads should use `/api/downloads/direct/<id>/` directly (simpler, immediate) or also create/sync `DownloadRecord` entries via `POST /api/downloads/` across devices.
4. **Non-Android EQ / Crossfade / Skip Silence:** Confirm whether to hide unsupported audio DSP toggles on iOS/Web/Desktop or only expose them where the platform audio backend supports them.
5. **Desktop Audio (`just_audio_media_kit`) & Production App ID:** Approve `media_kit` bundling for Windows/Linux and provide final `applicationId` / `Bundle Identifier`.
