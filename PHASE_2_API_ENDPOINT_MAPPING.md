# Boycott Sub — Phase 2: Backend API Endpoint Mapping

> **Inspection & Provenance Status:**
> 1. **`[PDF-Verified]`** — All 17 pages of `boycott-sub-backend-api-documentation` (v1.0) were inspected in full directly in this workspace.
> 2. **`[Owner-Supplied Backend Reference — Direct Repo Inaccessible]`** — The Phase 2.1 continuation brief supplied backend details referencing `https://github.com/Ajinkumar-project/music-` (`backend/apps/...`). Direct inspection of that repository in this environment failed (`git clone` exited 128: `fatal: could not read Username for 'https://github.com'`; GitHub REST API returned `HTTP 404 Not Found`), indicating the repository is private or requires credentials not available in this container. Those items are therefore recorded with explicit file paths as owner-supplied references awaiting direct repository verification, without inventing unverified fields.
> 3. **`[Requires Production Testing / Backend Clarification]`** — Environment-dependent Web cookie/CORS settings and minor details not yet verified directly from backend source.
>
> **Strict No-Invention Policy:** Every HTTP method, URL path, query parameter, request body, response field, rate limit, cookie rule, and error code below preserves the PDF and owner-supplied references without silently changing contracts or inventing missing endpoints.
>
> **Important Upstream Provider Distinction:** The Flutter application **only communicates with the Django backend** (`/api/...`). The Django backend internally uses **JioSaavn** (catalog, search, browse, DES stream decryption, plain lyrics) and **LRCLIB** (time-synced LRC & instrumental fallback) as upstream providers.

---

## 1. Global Backend Contract & Standards (`[PDF-Verified]` + `[Owner-Supplied Backend Reference]`)

| Contract Aspect | Verified / Documented Specification | Provenance |
|---|---|---|
| **Framework & Runtime** | Django 5 + Django REST Framework + SimpleJWT (token blacklisting & rotation enabled) | `[PDF-Verified]` |
| **API Base Prefix** | `/api/` (**all endpoints require trailing slashes unless query-only**) | `[PDF-Verified]` |
| **Authentication** | JWT Bearer access token in `Authorization: Bearer <access>` header (default TTL: **15 min**) | `[PDF-Verified]` + `[Owner-Supplied]` |
| **Session Refresh** | Rotating refresh token (14-day TTL) stored in `HttpOnly` cookie **`boycott_refresh`** (scoped to `/api/auth/`); native clients can also send `{"refresh": str}` in JSON body on refresh/logout | `[PDF-Verified]` + `[Owner-Supplied]` |
| **Stream Ticket TTL** | Signed `?st=` ticket expires after **900 seconds (15 minutes)**; Flutter must re-resolve playback when expired | `[Owner-Supplied]` |
| **Rate Limiting** | Scoped & global DRF throttles: **`anon: 240/min`**, **`user: 600/min`**, **`auth: 20/min`** | `[PDF-Verified]` |
| **Origin Security** | `is_trusted_origin` enforced on **refresh**, **logout**, and **playback stream resolution**; **missing `Origin` header is accepted** (permitting native mobile/desktop clients) | `[PDF-Verified]` + `[Owner-Supplied]` |
| **Backend Upstream Providers** | JioSaavn (catalog, search, DES stream decryption, browse, plain lyrics) & LRCLIB (synced LRC fallback) | `[PDF-Verified]` |
| **Standard Error Envelope** | `{"error": {"code": "...", "message": "...", "details": ...}}` | `[PDF-Verified]` |
| **Artwork Normalization** | Artwork URLs on `saavncdn.com` (including query-parameterized URLs like `?bch=...`) are automatically upgraded to `500x500` HTTPS by the backend | `[PDF-Verified]` |

### Standard Error Codes (PDF Page 1)

| HTTP Status | Error Code(s) | Meaning |
|---|---|---|
| `400` | `VALIDATION_ERROR` (also `INVALID_PASSWORD`, `QUALITY_UNAVAILABLE`, `PROVIDER_BAD_REQUEST`) | Missing/invalid parameters, invalid password, or quality/provider bad request |
| `401` | `UNAUTHORIZED` (`INVALID_CREDENTIALS`, `NO_REFRESH_TOKEN`, `INVALID_TOKEN`) | Missing/expired JWT access token, bad login credentials, or missing/expired refresh token |
| `403` | `FORBIDDEN` (`FORBIDDEN_ORIGIN`, `PLAYBACK_NOT_PERMITTED`, `DOWNLOAD_NOT_PERMITTED`) | Untrusted `Origin` header or feature disabled server-side |
| `404` | `NOT_FOUND` (`PROVIDER_NOT_FOUND`, `LYRICS_NOT_FOUND`) | Resource missing in local DB or upstream |
| `429` | `RATE_LIMITED` (`PROVIDER_RATE_LIMITED`) | DRF throttle exceeded or upstream provider rate-limited |
| `502` / `503` | `PROVIDER_UPSTREAM_ERROR`, `STREAM_UNAVAILABLE`, `DOWNLOAD_TRANSFER_FAILED` (or DB degraded on `/api/health/`) | Upstream failure, stream/download failure, or database unreachable |

### Canonical `NormalizedSong` Schema (PDF Page 4)
```json
{
  "id": "jiosaavn:song:dRAtNrGk",
  "provider": "jiosaavn",
  "provider_id": "dRAtNrGk",
  "url_token": "FDoqRTpCcFg",
  "title": "Halla Bol",
  "artists": [{"id": "456323", "name": "Pritam"}],
  "album": {"id": "1028145", "url_token": "JBaojZeDNsI_", "title": "Goal"},
  "duration_seconds": 305,
  "language": "hindi",
  "release_year": "2007",
  "release_date": "2007-11-23",
  "label": "T-Series",
  "artwork_url": "https://c.saavncdn.com/...-500x500.jpg",
  "explicit": false,
  "has_lyrics": true,
  "supports_320kbps": true,
  "perma_url": "https://www.jiosaavn.com/song/halla-bol/FDoqRTpCcFg"
}
```

---

## 2. Complete Endpoint-to-Feature Mapping (73 Endpoints Across 13 Modules)

### Module 1: Health

#### 1.1 `GET /api/health/`
- **Auth:** `AllowAny` (Public)
- **Request:** None
- **Response (`200` / `503`):** `{"status": "ok", "database": "connected"}` (HTTP `503` when DB unreachable via `SELECT 1`)
- **Flutter Feature:** Service diagnostics / connectivity probe
- **UI States:** Online / Degraded (`503`) / Unreachable

---

### Module 2: Authentication, Profile & Preferences

#### 2.1 `POST /api/auth/register/`
- **Auth:** `AllowAny` (`auth: 20/min` throttle)
- **Request Body:** `{"email": str, "password": str (min 8), "confirm_password": str, "display_name"?: str}`
- **Response (`201 Created`):** Sets `HttpOnly` cookie `boycott_refresh` (scoped `/api/auth/`) and returns:
  `{"tokens": {"access": "<jwt>"}, "user": {"id": int, "username": str, "email": str, "display_name": str, "preferences": {...}, "date_joined": iso8601}}`
- **Errors:** `400 VALIDATION_ERROR` (unique email across `AccountEmail` & `User`, Django password strength rules), `429 RATE_LIMITED`
- **Flutter Feature:** Registration screen (`AuthBloc`)
- **UI States:** Idle, Submitting, Field validation errors (`details`), Conflict/Network error, Authenticated

#### 2.2 `POST /api/auth/login/`
- **Auth:** `AllowAny` (`auth: 20/min` throttle)
- **Request Body:** `{"email": str, "password": str}`
- **Response (`200 OK`):** Sets `HttpOnly` cookie `boycott_refresh` and returns:
  `{"tokens": {"access": "<jwt>"}, "user": {"id": int, "username": str, "email": str, "display_name": str, "preferences": {...}}}`
- **Errors:** `401 INVALID_CREDENTIALS` (bad credentials or inactive user), `429 RATE_LIMITED`
- **Flutter Feature:** Login screen (`AuthBloc`)
- **UI States:** Idle, Submitting, Invalid credentials banner, Rate-limit cooldown, Authenticated

#### 2.3 `POST /api/auth/token/refresh/`
- **Provenance:** `[PDF-Verified]` + `[Owner-Supplied Backend Reference]`
- **Auth:** `HttpOnly` cookie `boycott_refresh` (or JSON body `{"refresh": str}` for native clients) + `is_trusted_origin` (missing `Origin` accepted)
- **Request:** Cookie `boycott_refresh` automatically sent on `/api/auth/` (or JSON body `{"refresh": str}`)
- **Response (`200 OK`):** Rotates refresh token (blacklists old token, sets new `boycott_refresh` cookie; 14-day lifetime) and returns `{"access": "<jwt>"}` (15-min lifetime)
- **Errors:** `403 FORBIDDEN_ORIGIN` (untrusted browser `Origin` header), `401 NO_REFRESH_TOKEN` or `401 INVALID_TOKEN` (clears cookie)
- **Note:** Web cookie/CORS configuration (`CORS_ALLOW_CREDENTIALS`, allowed origins, `SameSite`/`Secure`) still requires validation against production deployment.
- **Flutter Feature:** `AuthInterceptor` single-flight refresh & Splash session hydration
- **UI States:** Transparent background retry; expired/invalid -> clear session & redirect to Login (or Offline Downloads)

#### 2.4 `POST /api/auth/logout/`
- **Provenance:** `[PDF-Verified]` + `[Owner-Supplied Backend Reference]`
- **Auth:** `HttpOnly` cookie `boycott_refresh` (or JSON body `{"refresh": str}` for native clients) + `is_trusted_origin` (missing `Origin` accepted)
- **Request:** Cookie `boycott_refresh` (or JSON body `{"refresh": str}`)
- **Response (`200 OK`):** Blacklists active refresh token, clears `boycott_refresh` cookie, returns `{"status": "logged_out"}`
- **Errors:** `403 FORBIDDEN_ORIGIN`
- **Flutter Feature:** Profile / Settings Logout action
- **UI States:** Loading, Logged out (clears in-memory access token & user-scoped cache; offline fallback local sign-out)

#### 2.5 `GET /api/auth/me/`
- **Auth:** JWT Required
- **Request:** None
- **Response (`200 OK`):** `{"user": {"id": int, "username": str, "email": str, "display_name": str, "preferences": {...}, "date_joined": iso8601}}`
- **Flutter Feature:** Account / Profile screen & session validation
- **UI States:** Loading, Loaded, Error/Retry

#### 2.6 `PATCH /api/auth/me/`
- **Auth:** JWT Required
- **Request Body (all optional):** `{"email"?: str, "display_name"?: str (max 120 chars), "avatar_url"?: str (http/https only)}`
- **Response (`200 OK`):** `{"user": {"id": int, "email": str, "display_name": str, "preferences": {...}}}`
- **Errors:** `400 VALIDATION_ERROR`
- **Flutter Feature:** Edit Profile modal/screen
- **UI States:** Idle, Saving, Validation error, Saved

#### 2.7 `DELETE /api/auth/me/`
- **Auth:** JWT Required
- **Request Body:** `{"password": str}`
- **Response (`200 OK`):** Permanently deletes account, blacklists refresh token, clears cookies -> `{"deleted": true}`
- **Errors:** `400 INVALID_PASSWORD`
- **Flutter Feature:** Account Deletion confirmation flow
- **UI States:** Confirm password dialog, Deleting, Password error, Account deleted -> Logout cleanup

#### 2.8 `POST /api/auth/change-password/`
- **Auth:** JWT Required
- **Request Body:** `{"current_password": str, "new_password": str (min 8)}`
- **Response (`200 OK`):** `{"status": "password_updated"}`
- **Errors:** `400 VALIDATION_ERROR` / invalid current password or complexity check
- **Flutter Feature:** Account Security -> Change Password
- **UI States:** Idle, Submitting, Validation error, Updated confirmation

#### 2.9 `GET /api/auth/preferences/`
- **Auth:** JWT Required
- **Request:** None
- **Response (`200 OK`):**
  ```json
  {
    "preferences": {
      "display_name": "Music Fan",
      "avatar_url": "",
      "preferred_languages": ["hindi", "english"],
      "playback_quality": "auto",
      "explicit_content_enabled": true,
      "theme": "dark",
      "settings_data": {
        "smart_queue_enabled": true,
        "autoplay_similar": true,
        "discovery_balance": 35,
        "exclude_recent_in_smart_queue": true,
        "preload_next_track": true,
        "crossfade_seconds": 0,
        "skip_silence": false,
        "silence_threshold_db": -45,
        "silence_safety_margin_ms": 120,
        "eq_preset": "flat",
        "eq_bands": [0, 0, 0, 0, 0],
        "default_volume": 0.85,
        "accent_color": "crimson",
        "layout_density": "comfortable",
        "show_lyrics": true,
        "show_visualizers": true,
        "download_quality": "auto",
        "private_listening_mode": false,
        "record_listening_history": true,
        "personalize_recommendations": true
      },
      "recommendation_notes": {
        "recent_searches": [],
        "preferred_genres": [],
        "preferred_moods": [],
        "last_search_query": ""
      }
    }
  }
  ```
- **Flutter Feature:** `SettingsCubit` hydration (audio, EQ, crossfade, skip silence, Smart Queue, theme/accent/density, privacy, recommendation notes)
- **UI States:** Loading (fallback to cached local preferences), Loaded, Sync error

#### 2.10 `PATCH /api/auth/preferences/`
- **Auth:** JWT Required
- **Request Body (partial):** `{"preferred_languages"?: str[], "playback_quality"?: "auto"|"96"|"160"|"320", "theme"?: "dark"|"light"|"system", "explicit_content_enabled"?: bool, "settings_data"?: {...}, "recommendation_notes"?: {...}}`
- **Response (`200 OK`):** `{"preferences": { ...updated preferences object... }}` (server sanitizes & range-clamps `settings_data`)
- **Flutter Feature:** Settings toggles & audio controls
- **UI States:** Optimistic local update, Background PATCH sync, Error rollback/toast

#### 2.11 `POST /api/auth/preferences/reset/`
- **Provenance:** `[PDF-Verified]` (path on Pages 2 & 7); `[Owner-Supplied]` clarification on password-reset separation
- **Auth:** JWT Required
- **Request:** None
- **Response (`200 OK`):** `{"preferences": { ...default preferences object... }}`
- **Critical Distinction & Path Note:** This resets **user preferences only** (`preferred_languages`, `playback_quality`, `theme`, `settings_data`, `recommendation_notes`) — it is **NOT** a password-reset or forgot-password endpoint. (The owner's Phase 2.1 note referenced `/api/preferences/reset/`, whereas the PDF documents `/api/auth/preferences/reset/`; the PDF path is preserved here pending direct inspection of Django `urls.py`.)
- **Password Reset API Gap Confirmed:** Account URL configuration does **not** expose any forgot-password or reset-password endpoint (only authenticated `POST /api/auth/change-password/` exists). No password-reset endpoint should be invented or wired in Flutter.
- **Flutter Feature:** Settings -> Reset to Defaults
- **UI States:** Confirmation dialog, Resetting, Applied

#### 2.12 `POST /api/auth/support/report/`
- **Auth:** JWT Required (`auth: 20/min` throttle)
- **Request Body:** `{"category": "bug"|"playback"|"account"|"feedback", "subject": str (<=120), "message": str (10..2000), "contact_email"?: str}`
- **Response (`200`/`201`):** `{"submitted": true, "reference_id": "BS-4A91F2C0"}`
- **Flutter Feature:** Settings -> Report a Problem / Feedback
- **UI States:** Form validation, Submitting, Reference ID confirmation, Rate-limit/Error

---

### Module 3: Home Feed & Discovery

#### 3.1 `GET /api/home/`
- **Auth:** JWT Required
- **Query Params:** `?language=<code_or_preferred>` (defaults to user's primary preferred language, fallback `'hindi'`)
- **Response (`200 OK`):**
  ```json
  {
    "language": "hindi",
    "supported_languages": [{"code": "hindi", "label": "Hindi"}],
    "browse": {
      "language": "hindi",
      "new_trending": [],
      "charts": [],
      "top_playlists": [],
      "new_albums": [],
      "browse_discover": []
    },
    "personalized": {
      "recently_played": [],
      "recommended_for_you": [{"song": {}, "reason": "...", "score": 8.4}],
      "recommended_label": "Generated by Boycott Sub",
      "favorite_artists": [],
      "user_playlists": [{"id": 3, "title": "Late Night", "description": "", "visibility": "private", "track_count": 14}]
    }
  }
  ```
- **Provenance:** `[PDF-Verified]` + `[Owner-Supplied Backend Reference: backend/apps/home/views.py]` (top-level keys `language`, `supported_languages`, `browse`, `personalized`)
- **Pagination:** None
- **Flutter Feature:** Home Screen (`HomeBloc`)
- **UI States:** Shimmer loading, Loaded shelves, Language selector filter, Offline fallback (Downloads/Cached Favorites), Error + Retry

#### 3.2 `GET /api/discover/browse/`
- **Auth:** JWT Required
- **Query Params:** `?language=<code_or_preferred>`
- **Response (`200 OK`):** `{"language": str, "browse": {"language": str, "new_trending": [...], "charts": [...], "top_playlists": [...], "new_albums": [...], "browse_discover": [...]}}`
- **Pagination:** None
- **Flutter Feature:** Browse / Discovery Screen
- **UI States:** Loading, Loaded carousels/grids, Empty, Error

#### 3.3 `GET /api/discover/trending/`
- **Provenance:** `[PDF-Verified]` + `[Owner-Supplied Backend Reference: backend/apps/home/views.py]`
- **Auth:** JWT Required
- **Query Params:** `?language=<code_or_preferred>`
- **Response (`200 OK`):** `{"language": str, "results": [...]}` (PDF Page 9 shows items like `{"provider": "jiosaavn", "type": "song", "provider_id": str, "title": str, "artwork_url": str}`; exact optional fields on `NormalizedBrowseItem` abbreviated as `...` on Page 8/9)
- **Pagination:** None
- **Flutter Feature:** Discovery -> Trending view
- **UI States:** Loading, Loaded list, Empty, Error

#### 3.4 `GET /api/discover/charts/`
- **Provenance:** `[PDF-Verified]` + `[Owner-Supplied Backend Reference: backend/apps/home/views.py]`
- **Auth:** JWT Required
- **Query Params:** `?language=<code_or_preferred>`
- **Response (`200 OK`):** `{"language": str, "results": [...]}` (PDF Page 9 shows items like `{"provider": "jiosaavn", "type": "playlist", "provider_id": str, "url_token": str, "title": str}`)
- **Pagination:** None
- **Flutter Feature:** Discovery -> Charts view
- **UI States:** Loading, Loaded chart cards, Empty, Error

---

### Module 4: Search & Autocomplete

#### 4.1 `GET /api/search/suggestions/`
- **Auth:** JWT Required
- **Query Params:** `?q=<search_term>` (empty `q` returns empty arrays)
- **Response (`200 OK`):** `{"suggestions": {"songs": [...], "albums": [...], "artists": [...], "playlists": [...]}}`
- **Pagination:** None
- **Flutter Feature:** Search Screen live debounced autocomplete
- **UI States:** Empty/Recent searches, Loading, Grouped suggestions, Error

#### 4.2 `GET /api/search/songs/`
- **Auth:** JWT Required
- **Query Params:** `?q=<required>&page=1&page_size=20` (`page >= 1`, `page_size` `1..50`)
- **Response (`200 OK`):** `{"query": str, "page": int, "page_size": int, "total": int, "results": [...NormalizedSong...]}`
- **Errors:** `400 PROVIDER_BAD_REQUEST` if `q` is empty
- **Pagination:** Page-based (`page`, `page_size`, `total`)
- **Flutter Feature:** Search Results -> Songs tab
- **UI States:** Loading, Paginated results + load-more, No results, Error

#### 4.3 `GET /api/search/albums/`
- **Auth:** JWT Required
- **Query Params:** `?q=<required>&page=1&page_size=20` (`page >= 1`, `page_size` `1..50`)
- **Response (`200 OK`):** `{"query": str, "page": int, "page_size": int, "total": int, "results": [...NormalizedAlbum...]}`
- **Errors:** `400 PROVIDER_BAD_REQUEST` if `q` empty
- **Pagination:** Page-based (`page`, `page_size`, `total`)
- **Flutter Feature:** Search Results -> Albums tab
- **UI States:** Loading, Paginated list/grid, Empty, Error

#### 4.4 `GET /api/search/artists/`
- **Auth:** JWT Required
- **Query Params:** `?q=<required>&page=1&page_size=20` (`page >= 1`, `page_size` `1..50`)
- **Response (`200 OK`):** `{"query": str, "page": int, "page_size": int, "total": int, "results": [...NormalizedArtist...]}`
- **Errors:** `400 PROVIDER_BAD_REQUEST` if `q` empty
- **Pagination:** Page-based (`page`, `page_size`, `total`)
- **Flutter Feature:** Search Results -> Artists tab
- **UI States:** Loading, Paginated list/grid, Empty, Error

#### 4.5 `GET /api/search/playlists/`
- **Auth:** JWT Required
- **Query Params:** `?q=<required>&page=1&page_size=20` (`page >= 1`, `page_size` `1..50`)
- **Response (`200 OK`):** `{"query": str, "page": int, "page_size": int, "total": int, "results": [...NormalizedPlaylist...]}`
- **Errors:** `400 PROVIDER_BAD_REQUEST` if `q` empty
- **Pagination:** Page-based (`page`, `page_size`, `total`)
- **Flutter Feature:** Search Results -> Playlists tab
- **UI States:** Loading, Paginated list/grid, Empty, Error

---

### Module 5: Catalog Details

#### 5.1 `GET /api/songs/<provider_song_id>/`
- **Auth:** JWT Required
- **Path Params:** `provider_song_id` (or `jiosaavn:song:<id>`)
- **Response (`200 OK`):** `{"song": {...NormalizedSong...}}`
- **Errors:** `404 PROVIDER_NOT_FOUND`
- **Flutter Feature:** Track metadata hydration / Deep link song view
- **UI States:** Loading, Loaded, Not found (`404`), Error

#### 5.2 `GET /api/albums/<provider_album_id>/`
- **Auth:** JWT Required
- **Path Params:** numeric album ID or URL token
- **Response (`200 OK`):** `{"album": {"id": str, "title": str, "subtitle": str, "year": str, "track_count": int, "total_duration_seconds": int, "artwork_url": str, "songs": [...NormalizedSong...]}}`
- **Flutter Feature:** Album Details Screen
- **UI States:** Loading, Loaded header + tracklist, Empty tracks, Offline/Error

#### 5.3 `GET /api/artists/<provider_artist_id>/`
- **Auth:** JWT Required
- **Path Params:** numeric artist ID or URL token
- **Response (`200 OK`):** `{"artist": {"id": str, "name": str, "follower_count": int, "bio": str, "top_songs": [...], "top_songs_total": int, "top_albums": [...]}}`
- **Flutter Feature:** Artist Details Screen
- **UI States:** Loading, Loaded profile + top songs + top albums, Error

#### 5.4 `GET /api/artists/<provider_artist_id>/songs/`
- **Auth:** JWT Required
- **Path Params:** numeric `provider_artist_id`
- **Query Params:** `?page=0` (**0-indexed**)
- **Response (`200 OK`):** `{"artist_id": str, "page": int, "total": int, "songs": [...NormalizedSong...]}`
- **Errors:** `400 PROVIDER_BAD_REQUEST` if `provider_artist_id` is non-numeric
- **Pagination:** 0-indexed `?page=`
- **Flutter Feature:** Artist Details -> Full Catalog Songs
- **UI States:** Loading, Infinite scroll, Empty, Error

#### 5.5 `GET /api/provider-playlists/<provider_playlist_token>/`
- **Auth:** JWT Required
- **Path Params:** playlist token or numeric `listid`
- **Query Params:** `?p=1&n=50&full=false` (`n` max `100`; `full=true` loads complete playlist)
- **Response (`200 OK`):** `{"playlist": {"id": str, "title": str, "owner_name": str, "track_count": int, "artwork_url": str, "songs": [...NormalizedSong...]}}`
- **Pagination:** Page/size via `p` & `n`, or full via `full=true`
- **Flutter Feature:** Playlist Details Screen (Provider mode)
- **UI States:** Loading, Loaded header + tracks + Save toggle, Empty, Error

---

### Module 6: Lyrics

#### 6.1 `GET /api/songs/<provider_song_id>/lyrics/`
- **Auth:** JWT Required
- **Path Params:** `provider_song_id`
- **Backend Behavior:** Retrieves lyrics from JioSaavn (plain) or falls back to LRCLIB (time-synced LRC or instrumental detection).
- **Response (`200 OK`):**
  ```json
  {
    "lyrics": {
      "song_id": "dRAtNrGk",
      "title": "Halla Bol",
      "source": "LRCLIB",
      "synced": true,
      "instrumental": false,
      "plain_lyrics": "Halla Bol\nAage Dhol",
      "synced_lyrics": "[00:12.50] Halla Bol\n[00:16.00] Aage Dhol",
      "lines": [{"time_ms": 12500, "timestamp": "[00:12.50]", "text": "Halla Bol"}],
      "download_format": "lrc"
    }
  }
  ```
- **Flutter Feature:** Now Playing 2-line preview & Full Lyrics Screen (`LyricsBloc`)
- **UI States:** Loading, Synced timed lines, Instrumental badge, Plain untimed fallback, Unavailable, Offline local sidecar fallback

#### 6.2 `GET /api/songs/<provider_song_id>/lyrics/download/`
- **Auth:** JWT Required
- **Path Params:** `provider_song_id`
- **Response (`200 OK` Binary/Text Attachment):** `HTTP 200 text/plain; charset=utf-8 | Content-Disposition: attachment; filename="<title>.lrc"` (`.lrc` if synced exists, otherwise `.txt`)
- **Errors:** `404 LYRICS_NOT_FOUND` when neither synced nor plain lyrics exist
- **Flutter Feature:** Device Offline Download sidecar fetcher
- **UI States:** Downloading sidecar, Saved `.lrc`/`.txt`, `404` skipped gracefully (audio download still completes)

---

### Module 7: Playback & Streaming

#### 7.1 `POST /api/playback/resolve/`
- **Provenance:** `[PDF-Verified]` + `[Owner-Supplied Backend Reference]`
- **Auth:** JWT + Trusted Origin (`is_trusted_origin` accepts missing `Origin` for native clients)
- **Request Body:** `{"provider_id": str, "quality"?: "auto"|"96"|"160"|"320", "mode"?: "play"|"preload"}`
- **Response (`200 OK`):**
  ```json
  {
    "playback": {
      "provider": "jiosaavn",
      "provider_id": "dRAtNrGk",
      "stream_url": "/api/playback/stream/dRAtNrGk/?quality=320&st=<signed_token>",
      "available_qualities": ["96", "160", "320"],
      "selected_quality": "320",
      "codec": "aac-lc",
      "container": "m4a",
      "is_preview": false,
      "duration_seconds": 305,
      "song": { "...NormalizedSong..." }
    }
  }
  ```
  *(Note: `stream_url` is a relative path resolved against `API_BASE_URL` origin. The signed `?st=` ticket expires after **900 seconds (15 minutes)** `[Owner-Supplied]` — Flutter must re-call `POST /api/playback/resolve/` if the ticket expires.)*
- **Errors:** `403 PLAYBACK_NOT_PERMITTED` (`ENABLE_PLAYBACK=false`), `403 FORBIDDEN_ORIGIN`, `400 QUALITY_UNAVAILABLE`
- **Flutter Feature:** `TrackSourceResolver` / `AudioPlayerService`
- **UI States:** Resolving, Ready, Quality fallback, Error

#### 7.2 `GET /api/playback/stream/<provider_song_id>/`
- **Provenance:** `[PDF-Verified]` + `[Owner-Supplied Backend Reference]`
- **Auth:** `Authorization: Bearer <jwt>` **OR** `?st=<stream_token>` query ticket (expires after **900 seconds / 15 minutes**; required if no Bearer header — enables Web `<audio>` elements)
- **Query Params:** `?quality=auto|96|160|320` & `?st=<stream_token>`
- **Request Headers:** Optional `Range: bytes=<start>-<end>`
- **Response (`200 OK` or `206 Partial Content`):** Binary `audio/mp4` `StreamingHttpResponse` with headers `Content-Length`, `Content-Range`, `Accept-Ranges: bytes`, `Cache-Control: no-store`
- **Errors:** `401 UNAUTHORIZED` (expired/invalid `?st=` or JWT -> client re-resolves via `7.1`), `502/503 STREAM_UNAVAILABLE`
- **Flutter Feature:** `just_audio` streaming `AudioSource`
- **UI States:** Buffering, Playing, Seeking (`206` range), Stream interrupted / Re-resolve expired `?st=`

#### 7.3 `POST /api/playback/events/`
- **Auth:** JWT Required
- **Request Body:** `{"session_id": str, "song"?: {...}, "provider_id"?: str, "source_context"?: str, "played_seconds": int, "position_seconds": int, "completed": bool, "skipped": bool}`
- **Response (`200 OK`):**
  - Normal: `{"event": {"id": int, "session_id": str, "played_seconds": int, "last_position_seconds": int, "completed": bool, "skipped": bool, "qualified": bool}}` (qualified play = `>=15s`, `>=40%`, or `completed`)
  - When `private_listening_mode` enabled or `record_listening_history` disabled: `{"recorded": false, "reason": "privacy_setting"}`
- **Flutter Feature:** `PlaybackTelemetryManager` (play/complete/skip milestones + offline telemetry queue)

#### 7.4 `POST /api/playback/progress/`
- **Auth:** JWT Required
- **Request Body:** Same schema as `/api/playback/events/` (`session_id`, `song`/`provider_id`, `source_context`, `played_seconds`, `position_seconds`, `completed`, `skipped`)
- **Response (`200 OK`):** Same `{"event": {...}}` or `{"recorded": false, "reason": "privacy_setting"}` structure
- **Flutter Feature:** Periodic playback progress heartbeat & taste affinity updates

---

### Module 8: Downloads (Server Downloads vs. Device Downloads)

> **Architecture Distinction:** Endpoints `8.3`–`8.10` manage **Server Downloads** (M4A + sidecar + `.metadata.json` stored on the Django server's disk under `DownloadRecord`). For **Device Offline Playback** without internet, the Flutter app must independently download and persist audio + lyrics sidecars on the device (via `8.2` or `8.9`/`8.10` + `6.2`) inside a local Drift database and app-managed storage.

#### 8.1 `POST /api/downloads/resolve/`
- **Auth:** JWT Required
- **Request Body:** `{"provider_id": str, "quality"?: "auto"|"96"|"160"|"320"}`
- **Response (`200 OK`):** `{"permitted": true, "song": {...}, "available_qualities": [...], "recommended_quality": "320", "selected_quality": "320", "container": "m4a", "codec": "aac-lc"}`
- **Errors:** `403 DOWNLOAD_NOT_PERMITTED` (response still includes `song` metadata & `candidate_qualities`)
- **Flutter Feature:** Pre-download permission & quality validation

#### 8.2 `GET /api/downloads/direct/<provider_song_id>/`
- **Auth:** JWT Required
- **Query Params:** `?quality=auto|96|160|320`
- **Response (`200 OK` Binary Attachment):** Freshly tagged MP4/M4A stream (`HTTP 200 audio/mp4 | Content-Disposition: attachment; filename="<title>.m4a"`) with embedded cover art, iTunes metadata tags, and synced/plain lyrics
- **Errors:** `403 DOWNLOAD_NOT_PERMITTED`, `502 DOWNLOAD_TRANSFER_FAILED`
- **Flutter Feature:** Direct **Device Download** pipeline (paired with `GET /api/songs/<id>/lyrics/download/` for device sidecar)

#### 8.3 `GET /api/downloads/`
- **Auth:** JWT Required
- **Response (`200 OK`):**
  ```json
  {
    "downloads_enabled": true,
    "total_size_bytes": 7420912,
    "results": [
      {
        "id": 5,
        "status": "completed",
        "actual_quality": "320",
        "container": "m4a",
        "codec": "aac-lc",
        "base_filename": "Halla Bol",
        "lyrics_ext": "lrc",
        "file_size_bytes": 7420912,
        "created_at": "...",
        "completed_at": "...",
        "song": { "...NormalizedSong..." }
      }
    ]
  }
  ```
- **Flutter Feature:** Server Downloads list / cross-device sync

#### 8.4 `POST /api/downloads/`
- **Provenance:** `[PDF-Verified]` + `[Owner-Supplied Backend Reference: backend/apps/playback/views.py, backend/apps/playback/models.py]`
- **Auth:** JWT Required
- **Request Body:** `{"provider_id": str, "quality"?: "auto"|"96"|"160"|"320"}`
- **Behavior:** Currently performs the download transfer synchronously on the server, tagging and storing M4A + lyrics sidecar (`.lrc`/`.txt`) + safe `.metadata.json`. A successful response normally has `status: "completed"`.
- **Response (`201 Created`):**
  ```json
  {
    "download": {
      "id": 5,
      "status": "completed",
      "actual_quality": "320",
      "container": "m4a",
      "codec": "aac-lc",
      "base_filename": "Halla Bol",
      "lyrics_ext": "lrc",
      "file_size_bytes": 7420912
    }
  }
  ```
  *(Note: `DownloadRecord.status` enum choices are `queued`, `downloading`, `completed`, `failed`, `cancelled`. Presence of additional serialized fields such as `created_at`/`completed_at`/`song` awaits direct inspection of the serializer in `backend/apps/playback/`.)*
- **Errors:** `403 DOWNLOAD_NOT_PERMITTED`, `502 DOWNLOAD_TRANSFER_FAILED` (on transfer failure)
- **Flutter Feature:** Optional server-persisted download creation (if cross-device server history/files are synced)

#### 8.5 `GET /api/downloads/<download_id>/`
- **Auth:** JWT Required
- **Path Params:** `download_id`
- **Response (`200 OK`):** `{"download": {...}}` (`status` in `queued | downloading | completed | failed | cancelled`)
- **Flutter Feature:** Inspect server `DownloadRecord`

#### 8.6 `GET /api/downloads/<download_id>/status/`
- **Provenance:** `[PDF-Verified]` + `[Owner-Supplied Backend Reference: backend/apps/playback/views.py, backend/apps/playback/models.py]`
- **Auth:** JWT Required
- **Path Params:** `download_id`
- **Response (`200 OK`):** `{"download": {...}}` with `status` (`queued`, `downloading`, `completed`, `failed`, `cancelled`) and related metadata (`actual_quality`, `container`, `codec`, `base_filename`, `lyrics_ext`, `file_size_bytes`, etc.)
- **Flutter Feature:** Poll server download status before fetching `/file/` & `/lyrics/`

#### 8.7 `PATCH /api/downloads/<download_id>/`
- **Auth:** JWT Required
- **Path Params:** `download_id`
- **Request Body:** `{"name": str}`
- **Response (`200 OK`):** `{"base_filename": "New Title"}` (renames server audio & synchronized lyrics sidecar)
- **Flutter Feature:** Rename server download (mirrored locally in Drift `offline_tracks.display_filename`)

#### 8.8 `DELETE /api/downloads/<download_id>/`
- **Auth:** JWT Required
- **Path Params:** `download_id`
- **Response (`200 OK`):** `{"deleted": true}` (removes server-stored files & DB record)
- **Flutter Feature:** Delete server download record

#### 8.9 `GET /api/downloads/<download_id>/file/`
- **Auth:** JWT Required
- **Path Params:** `download_id`
- **Response (`200 OK` Binary Attachment):** `audio/mp4` attachment of server-stored tagged M4A
- **Flutter Feature:** Fetch server-stored audio onto device storage

#### 8.10 `GET /api/downloads/<download_id>/lyrics/`
- **Auth:** JWT Required
- **Path Params:** `download_id`
- **Response (`200 OK` Text Attachment):** `text/plain; charset=utf-8` attachment of server-stored `.lrc`/`.txt` sidecar
- **Flutter Feature:** Fetch server-stored lyrics sidecar onto device storage

---

### Module 9: Personal Library

#### 9.1 `GET /api/library/`
- **Provenance:** `[PDF-Verified]` + `[Owner-Supplied Backend Reference: backend/apps/library/views.py]`
- **Auth:** JWT Required
- **Response (`200 OK`):** Top-level arrays: `{"favorites": [{"id": int, "created_at": iso8601, "song": {...NormalizedSong...}}], "albums": [...], "artists": [...], "provider_playlists": [...]}`
- **Flutter Feature:** Library Overview Screen

#### 9.2–9.4 Favorite Songs (`/api/library/favorites/`)
- `GET /api/library/favorites/` — `[Owner-Supplied: backend/apps/library/views.py]` Returns `{"results": [{"id": int, "created_at": iso8601, "song": {...NormalizedSong...}}]}`.
- `POST /api/library/favorites/` — `[PDF-Verified]` Body: `{"provider_id": str}` or `{"song": {...NormalizedSong...}}`. Idempotent `get_or_create`. Response `201`/`200`: `{"favorite": {"id": int, "created_at": iso8601, "song": {...}}, "already_saved": bool}`.
- `DELETE /api/library/favorites/<item_id>/` — `[PDF-Verified]` `<item_id>` matches `provider_id`, `url_token`, or numeric DB `id`. Response `200`: `{"deleted": true}`.

#### 9.5–9.7 Saved Albums (`/api/library/albums/`)
- `GET /api/library/albums/` — `[Owner-Supplied: backend/apps/library/views.py]` Returns `{"results": [{"id": int, "created_at": iso8601, "album": {...}}]}`.
- `POST /api/library/albums/` — `[PDF-Verified]` Body: `{"provider_id": str}` or `{"album": {...}}`. Idempotent `get_or_create`.
- `DELETE /api/library/albums/<item_id>/` — `[PDF-Verified]` `<item_id>` matches `provider_id`, `url_token`, or numeric DB `id`. Response `200`: `{"deleted": true}`.

#### 9.8–9.10 Followed Artists (`/api/library/artists/`)
- `GET /api/library/artists/` — `[Owner-Supplied: backend/apps/library/views.py]` Returns `{"results": [{"id": int, "created_at": iso8601, "artist": {...}}]}`.
- `POST /api/library/artists/` — `[PDF-Verified]` Body: `{"provider_id": str}` or `{"artist": {...}}`. Idempotent `get_or_create`.
- `DELETE /api/library/artists/<item_id>/` — `[PDF-Verified]` `<item_id>` matches `provider_id`, `url_token`, or numeric DB `id`. Response `200`: `{"deleted": true}`.

#### 9.11–9.13 Saved Provider Playlists (`/api/library/provider-playlists/`)
- `GET /api/library/provider-playlists/` — `[Owner-Supplied: backend/apps/library/views.py]` Returns `{"results": [{"id": int, "created_at": iso8601, "playlist": {...}}]}`.
- `POST /api/library/provider-playlists/` — `[PDF-Verified]` Body: `{"provider_id": str}` or `{"url_token": str}` or `{"playlist": {...}}`. Idempotent `get_or_create`.
- `DELETE /api/library/provider-playlists/<item_id>/` — `[PDF-Verified]` `<item_id>` matches `provider_id`, `url_token`, or numeric DB `id`. Response `200`: `{"deleted": true}`.

---

### Module 10: User Playlists

#### 10.1 `GET /api/playlists/`
- **Provenance:** `[PDF-Verified]` + `[Owner-Supplied Backend Reference: backend/apps/playlists/views.py]`
- **Auth:** JWT Required
- **Response (`200 OK`):** `{"results": [{"id": int, "title": str, "description": str, "cover_image": str, "visibility": "private"|"public", "track_count": int, "created_at": iso8601, "updated_at": iso8601}]}`

#### 10.2 `POST /api/playlists/`
- **Auth:** JWT Required
- **Request Body:** `{"title": str (<=200), "description"?: str, "visibility"?: "private"|"public"}`
- **Response (`201 Created`):** `{"playlist": {"id": int, "title": str, "description": str, "cover_image": str, "visibility": "private"|"public", "track_count": 0, "created_at": iso8601, "updated_at": iso8601, "tracks": []}}`

#### 10.3 `GET /api/playlists/<playlist_id>/`
- **Auth:** JWT Required (owner-scoped)
- **Response (`200 OK`):** `{"playlist": {"id": int, "title": str, "track_count": int, "tracks": [{"track_id": int, "position": int, "added_at": iso8601, "song": {...NormalizedSong...}}]}}`

#### 10.4 `PATCH /api/playlists/<playlist_id>/`
- **Auth:** JWT Required (owner-scoped)
- **Request Body (partial):** `{"title"?: str, "description"?: str, "visibility"?: "private"|"public"}`
- **Response (`200 OK`):** `{"playlist": {...}}`

#### 10.5 `DELETE /api/playlists/<playlist_id>/`
- **Auth:** JWT Required (owner-scoped)
- **Response (`200 OK`):** `{"deleted": true}`

#### 10.6 `POST /api/playlists/<playlist_id>/tracks/`
- **Auth:** JWT Required (owner-scoped)
- **Request Body:** `{"songs": [...]}` | `{"song": {...}}` | `{"provider_id": str}`
- **Response (`201 Created`):** `{"added_count": int, "playlist": {...}}` (appends unique songs)

#### 10.7 `PATCH /api/playlists/<playlist_id>/tracks/reorder/`
- **Auth:** JWT Required (owner-scoped)
- **Request Body:** `{"track_ids": int[]}`
- **Response (`200 OK`):** `{"playlist": {...}}` (reorders positions)

#### 10.8 `DELETE /api/playlists/<playlist_id>/tracks/<track_id>/`
- **Auth:** JWT Required (owner-scoped)
- **Response (`200 OK`):** `{"playlist": {...}}` (removes track and compacts positions)

---

### Module 11: Listening History

#### 11.1 `GET /api/history/recently-played/`
- **Auth:** JWT Required
- **Response (`200 OK`):** Returns up to 30 unique recently qualified tracks in reverse chronological order:
  `{"results": [{"id": int, "played_at": iso8601, "played_seconds": int, "completed": bool, "source_context": str, "song": {...NormalizedSong...}}]}`

#### 11.2 `DELETE /api/history/`
- **Auth:** JWT Required
- **Response (`200 OK`):** `{"cleared": true, "deleted_count": int}`

---

### Module 12: Smart Queue & Recommendations

#### 12.1 `GET /api/recommendations/`
- **Auth:** JWT Required
- **Query Params:** `?language=<optional_lang>`
- **Response (`200 OK`):** `{"cold_start": bool, "label": "Generated by Boycott Sub", "results": [{"song": {...NormalizedSong...}, "reason": str, "score": float}]}`

#### 12.2 `GET /api/recommendations/mixes/`
- **Auth:** JWT Required
- **Response (`200 OK`):** Up to 2 curated mixes (*Daily Discovery Mix* & *Deep Cuts & Fresh Finds*, 12 tracks each):
  `{"mixes": [{"id": str, "title": str, "subtitle": str, "artwork_url": str, "songs": [...NormalizedSong...]}]}`

#### 12.3 `GET /api/recommendations/feedback/`
- **Auth:** JWT Required
- **Response (`200 OK`):** `{"dismissed_ids": str[], "more_like_ids": str[], "less_like_ids": str[], "items": [...]}`

#### 12.4 `POST /api/recommendations/feedback/`
- **Auth:** JWT Required
- **Request Body:** `{"feedback_type": "dismiss"|"more_like"|"less_like", "provider_id": str, "song"?: {...}, "reason"?: str}`
- **Response (`200`/`201`):** `{"dismissed_ids": [...], "more_like_ids": [...], "less_like_ids": [...], "items": [...], "feedback": {"provider_id": str, "feedback_type": str, "title": str, "updated_at": iso8601}}`

#### 12.5 `DELETE /api/recommendations/feedback/`
- **Provenance:** `[PDF-Verified]` + `[Owner-Supplied Backend Reference: backend/apps/recommendations/views.py]`
- **Auth:** JWT Required
- **Query Params:** `?provider_id=<pid>`
- **Response (`200 OK`):** Returns the refreshed feedback summary, including `dismissed_ids`, `more_like_ids`, `less_like_ids`, `items`, and `deleted`.

#### 12.6 `GET /api/recommendations/similar/<provider_song_id>/`
- **Auth:** JWT Required
- **Path Params:** `provider_song_id`
- **Query Params:** `?limit=12` (`1..24`), `?exclude=csv`, `?languages=csv`, `?artists=csv`, `?albums=csv`, `?searches=csv`, `?genres=csv`, `?moods=csv`, `?dismissed_ids=csv`, `?more_like_ids=csv`, `?less_like_ids=csv`, `?skipped_ids=csv`, `?discovery_balance=0..100`, `?exclude_recent=true|false`, `?q=str`, `?explicit=true|false`
- **Response (`200 OK`):**
  ```json
  {
    "seed_song": { "...NormalizedSong..." },
    "label": "Smart Queue · Boycott Music",
    "source": "provider_reco",
    "results": [ "...NormalizedSong..." ],
    "reasons": {"dINhql-A": "Recommended from this track"},
    "items": [{"song": {...}, "score": 11.42, "reason": "Recommended from this track", "primary_signal": "similarity"}]
  }
  ```

---

### Module 13: Analytics

#### 13.1 `GET /api/analytics/summary/`
- **Auth:** JWT Required
- **Response (`200 OK`):**
  ```json
  {
    "summary": {
      "qualified_plays": 64,
      "listening_minutes": 218.5,
      "favorites_count": 19,
      "saved_albums_count": 4,
      "followed_artists_count": 7,
      "top_languages": [{"language": "hindi", "plays": 51}],
      "top_artists": [{"name": "Pritam", "plays": 18}]
    }
  }
  ```

---

## 3. Provenance Matrix: Resolved vs. Remaining Clarifications & Production Testing

### A. Previously Unresolved Questions Updated from Owner-Supplied Backend References *(Pending Direct Read of `https://github.com/Ajinkumar-project/music-`)*
1. **`is_trusted_origin` for Non-Browser Clients:** Owner confirmed missing `Origin` is accepted by `is_trusted_origin`; native mobile/desktop clients can send refresh tokens via JSON body (`{"refresh": str}`) or `HttpOnly` cookie, with rotation & blacklisting enabled (15m access / 14d refresh).
2. **`POST /api/downloads/` & `DownloadRecord.status` (`backend/apps/playback/views.py`, `backend/apps/playback/models.py`):** Owner confirmed `POST /api/downloads/` runs synchronously (`HTTP 201` with `download` containing `id`, `status`, `actual_quality`, `container`, `codec`, `base_filename`, `lyrics_ext`, `file_size_bytes`; normally `status: "completed"`; `HTTP 502 DOWNLOAD_TRANSFER_FAILED` on failure) and `DownloadRecord.status` choices are `queued`, `downloading`, `completed`, `failed`, `cancelled`.
3. **Personal Library GET Envelopes (`backend/apps/library/views.py`):** Favorites (`id`, `created_at`, `song`), Saved Albums (`id`, `created_at`, `album`), Followed Artists (`id`, `created_at`, `artist`), and Saved Provider Playlists (`id`, `created_at`, `playlist`) all return `{"results": [...]}`; `GET /api/library/` returns top-level `favorites`, `albums`, `artists`, `provider_playlists` arrays.
4. **User Playlists GET Envelope (`backend/apps/playlists/views.py`):** `GET /api/playlists/` returns `{"results": [...]}` with `id`, `title`, `description`, `cover_image`, `visibility`, `track_count`, `created_at`, `updated_at`.
5. **Discovery Shapes (`backend/apps/home/views.py`):** Trending & Charts return `{"language": ..., "results": [...]}`; Home returns `language`, `supported_languages`, `browse`, `personalized`.
6. **Recommendation Feedback Deletion (`backend/apps/recommendations/views.py`):** `DELETE /api/recommendations/feedback/` returns refreshed `dismissed_ids`, `more_like_ids`, `less_like_ids`, `items`, and `deleted`.
7. **Signed Stream Ticket (`?st=`) TTL:** Owner confirmed signed `?st=` expires after **900 seconds (15 minutes)**; Flutter must re-resolve playback when expired.
8. **Password Reset Limitation:** Confirmed no forgot-password or reset-password endpoint exists in the account URL configuration; preferences reset (`POST /api/auth/preferences/reset/` in PDF) is strictly distinct from password reset.

### B. Items Still Requiring Direct Source Inspection, Backend Clarification, or Production Deployment Testing
1. **Direct Inspection of Private Backend Repository:** `https://github.com/Ajinkumar-project/music-` returned `HTTP 404` / Git authentication prompt in this container; direct read of `backend/apps/...` files is still needed to verify exact code-level parity against the PDF and owner summary.
2. **Production Web Cookie & CORS Deployment Validation:** Verify `CORS_ALLOW_CREDENTIALS`, `CORS_ALLOWED_ORIGINS`, `CSRF_TRUSTED_ORIGINS`, and `boycott_refresh` cookie `SameSite`/`Secure`/`Domain` attributes in the actual production Web deployment.
3. **Preferences Reset URL Route Check:** Confirm whether Django `urls.py` exposes `POST /api/auth/preferences/reset/` (PDF Pages 2 & 7) or `/api/preferences/reset/` (referenced in Phase 2.1 text).
4. **Login / Register JSON Refresh Token Availability:** Verify in auth views/serializers whether `POST /api/auth/login/` and `/register/` ever return `refresh` in JSON for native clients or strictly via the `boycott_refresh` `Set-Cookie` header (PDF Pages 5 & 1 state `boycott_refresh` cookie only on login/register).
5. **Abbreviated Optional Fields:** Confirm exact extra fields (if any) on `NormalizedBrowseItem` (for trending/charts) and timestamp fields (`created_at`, `completed_at`, `song`) on `POST /api/downloads/` / `GET /api/downloads/{id}/status/`.
6. **Abbreviated `POST /api/library/{albums|artists|provider-playlists}/` Wrappers:** PDF Page 14 exemplifies `{"favorite": ..., "already_saved": bool}` for favorites; direct serializer inspection will confirm exact wrapper keys (`"album"`, `"artist"`, `"provider_playlist"` vs `"playlist"`) for the other three `POST` endpoints.
