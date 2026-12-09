# Phase 1: Complete Flutter Project Audit (`boycott_subscription` / Boycott Sub)

> **Important Audit Scope & Workspace Limitation Notice**
>
> Prior to this Phase 1 audit request, the workspace underwent a cross-framework rewrite to React/TypeScript/Express, which removed the original Flutter directories and config files (`lib/`, `android/`, `ios/`, `macos/`, `linux/`, `windows/`, `web/`, `test/`, `pubspec.yaml`, `analysis_options.yaml`, `devtools_options.yaml`, `.metadata`) from disk after the React build completed.
>
> **What is Verified vs. Unavailable:**
> - **Verified directly from source files inspected prior to cleanup:** Complete contents of `pubspec.yaml`, `android/app/build.gradle.kts`, `android/build.gradle.kts`, `web/index.html`, `docs/index.html`, `docs/styles.css`, `README.md`, `LICENSE`, `.gitignore`, 10 application screenshots in `docs/assets/screenshot/`, and **all 15 Dart source files under `lib/`** (`main.dart`, `Bloc/bloc_model.dart`, `API_Calls/playlist&song_fetcher.dart`, `Song_Decoder/decoder.dart`, `Models/playlist_model.dart`, `Models/song_model.dart`, `Song_Data/playingSong.dart`, `Song_Data/playlist_collection.dart`, `Downloads/song_pipeline_service.dart`, `Lyrics/full_lyrics.dart`, `Lyrics/id&lrc_convertor.dart`, `Lyrics/lyric_model.dart`, `Lyrics/lyric_provider.dart`, `Ui/home.dart`, `Ui/song_list.dart`, `Ui/player_page.dart`, `Ui/miniPlayer.dart`, `Ui/search.dart`, `Ui/lyric_page.dart`).
> - **Unavailable / Unverified (not read prior to cleanup and not present in the current workspace):** `android/app/src/main/AndroidManifest.xml`, `android/app/src/debug/AndroidManifest.xml`, `android/app/src/profile/AndroidManifest.xml`, `android/app/src/main/kotlin/com/example/boycott_subscription/MainActivity.kt`, `android/gradle.properties`, `android/gradle/wrapper/gradle-wrapper.properties`, `android/settings.gradle.kts`, `analysis_options.yaml`, `devtools_options.yaml`, `.metadata`, `test/widget_test.dart`, and iOS/macOS/Linux/Windows runner configs.
> - **Build & Test Execution:** `flutter test`, `flutter analyze`, and Gradle Android builds (`assembleDebug`) **could not be executed** because the Flutter/Android SDK is not present in this Node.js runtime and the Flutter files are no longer on disk. All test/build statuses below reflect this limitation honestly.

---

## 1. Project Overview

| Attribute | Verified Value / Finding |
|---|---|
| **Application Name** | Package: `boycott_subscription`; AppBar title: `"Music Api"`; Branding/Docs: `"Boycott Sub"`; MediaStore download folder: `"Boycott Music"` |
| **Purpose** | Online music streaming player using JioSaavn endpoints, DES-ECB audio stream decryption, song search, favorites bookmarking, real-time synced LRC lyrics, and offline `.m4a` + `.lrc` downloading with embedded artwork/metadata. |
| **Version** | `1.0.0+1` (`pubspec.yaml`) |
| **Dart SDK Constraint** | `^3.10.0` (`pubspec.yaml`) |
| **Flutter SDK Version** | **Unverified** (`.metadata` and `pubspec.lock` unavailable) |
| **Android `namespace` & `applicationId`** | `com.example.boycott_subscription` (`android/app/build.gradle.kts`) |
| **Android `minSdk` / `targetSdk` / `compileSdk`** | Delegated to Flutter Gradle plugin (`flutter.minSdkVersion`, `flutter.targetSdkVersion`, `flutter.compileSdkVersion`, `flutter.ndkVersion` in `android/app/build.gradle.kts`) |
| **Java / Kotlin Target** | `JavaVersion.VERSION_17`, `jvmTarget = "17"` (`android/app/build.gradle.kts`) |
| **Entry Point** | `lib/main.dart` (`Future<void> main() async`) |
| **Navigation Architecture** | Imperative `MaterialApp(home: Home(player: player))` using `Navigator.push(MaterialPageRoute(...))`, `Navigator.pop`, `Scaffold.of(context).openDrawer()`, and `showSearch(delegate: Search(...))`. No named routes, router package, or deep linking. |
| **State Management** | `flutter_bloc` (`^9.1.1`) using 10 `Cubit` classes (`PlayIndex`, `Isplaying`, `Continueplaying`, `Seeker`, `Position`, `SongDuration`, `Lyrices`, `SongDownloads`, `Apptheam`, `ActiveColor`) provided via `MultiBlocProvider` in `lib/main.dart`, paired with mutable top-level global lists (`nowplayingdata`, `favoriteSongs`, `playlistcollection`, etc.) in `lib/Song_Data/`. |
| **Dependency Injection** | **None.** `SongPipelineService` is instantiated once in `main()`; `AudioPlayer` is instantiated inside `_MyAppState.build()` and drilled down via widget constructors (`Home`, `SongListView`, `PlayerPage`, `Miniplayer`, `Search`, `LyricPage`, `Fulllyx`). |
| **Local Storage** | `hive` (`^2.2.3`) + `hive_flutter` (`^1.1.0`) with untyped boxes `"favorite"` and `"settings"`. Downloaded `.m4a` and `.lrc` files are written via `path_provider` + `media_store_plus` into Android Downloads (`Boycott Music`). |
| **Database** | No relational/SQL or cloud database; Hive key-value boxes only. |
| **Authentication** | **None.** All endpoints are unauthenticated public/unofficial APIs. |
| **Build Configuration** | Kotlin DSL (`android/build.gradle.kts`, `android/app/build.gradle.kts`) using `com.android.application`, `kotlin-android`, `dev.flutter.flutter-gradle-plugin`. Release `buildType` is configured with `signingConfigs.getByName("debug")` (TODO placeholder). |
| **Environment Configuration** | **None.** No `.env`, `--dart-define`, flavors, or dev/prod environment separation. |

### Architecture Assessment
Although `README.md` describes the project as using *"clean architecture and Bloc state management"* and `lib/` contains folders named `API_Calls`, `Bloc`, `Models`, `Downloads`, `Lyrics`, `Song_Data`, `Song_Decoder`, and `Ui`, **the codebase does not implement Clean Architecture or MVVM**. There are:
- No `domain` layer, entities, use cases, or abstract repository interfaces.
- No `Bloc` event/state separation (only raw `Cubit`s).
- Direct coupling of UI widgets (`Home`, `SongListView`, `PlayerPage`, `Miniplayer`, `Search`) to concrete HTTP calls, Hive boxes, `AudioPlayer` stream subscriptions, and global mutable lists (`lib/Song_Data/playingSong.dart`, `lib/Song_Data/playlist_collection.dart`).

### Original Flutter Project Structure (`lib/`)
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
```

---

## 2. Complete Feature Inventory

| Feature | Screen | Implementation | Dependencies | Status | Modernization |
|---|---|---|---|---|---|
| **Curated Home Playlists (8 categories)** | `Home` (`lib/Ui/home.dart`) | 8 horizontal `GridView.builder` rows fed by `FutureBuilder` calling void `async` functions (`playlistcollections()`, `topGenresTamil()`, etc.) that mutate global lists in `playlist_collection.dart`. | `http`, `JioSaavnAPI`, `JiosaavnPlaylist` | **Partially implemented / Fragile** (void futures complete synchronously before HTTP returns; `topGenresMalayalam` duplicates `8XHj9btcj6SdFAUQTknEXA__`; `topGenresEnglish` has trailing `?` in `"v6gwjI,5dnc_?"`; no loading/error states) | Replace global lists and void functions with repository futures/Bloc states, fix broken tokens, add skeleton loaders, error retry, and pull-to-refresh. |
| **Playlist Track Listing** | `SongListView` (`lib/Ui/song_list.dart`) | Calls `PlaylistSongAPI.fetchSongs(playlistid)` inside `Future(songFinder)` (void async) and renders `ListView.builder` with `Image.network` and `HtmlUnescape`. | `http`, `PlaylistSongAPI`, `JioSaavnSong`, `html_unescape` | **Partially implemented / Fragile** (`songFinder` is `void async`, so `FutureBuilder` resolves before `songdata` populates; no loading/empty/error UI for network playlists) | Return `Future<List<JioSaavnSong>>` directly via a dedicated Playlist Bloc/Cubit with loading, empty, and error states. |
| **Audio Streaming & Queue Playback** | `SongListView`, `PlayerPage`, `Miniplayer`, `main.dart` | Builds `ConcatenatingAudioSource` (`just_audio` deprecated API) from `nowplayingdata` using decrypted 96kbps URL (`decryptedMediaUrl`) and `MediaItem` tags. Auto-advances on `ProcessingState.completed`. | `just_audio`, `just_audio_background`, `dart_des` | **Partially implemented / Buggy** (`AudioPlayer` instantiated inside `MyApp.build()`, creating new instances on rebuild; `PlayIndex`, `Position`, `SongDuration` attach uncancelled `.listen()` subscriptions inside `build()`) | Hoist a single `AudioPlayer` / `AudioHandler` singleton in DI, manage stream subscriptions properly in `close()`, and replace deprecated `ConcatenatingAudioSource` with `player.setAudioSources(...)`. |
| **Now Playing Controls & Scrubber** | `PlayerPage` (`lib/Ui/player_page.dart`) | Displays 500x500 artwork, title, artists, 2-line synced lyrics preview, `Slider`, favorite toggle, previous, play/pause (`StreamBuilder` on `playingStream`), next, and download icon. | `flutter_bloc`, `just_audio`, `html_unescape` | **Partially implemented / Buggy** (`Slider` value is unclamped against `duration`; `build()` calls `checkIfDownloaded` synchronously on filesystem and `isfav` on every rebuild; `to500` falls back poorly if no `NxN` pattern) | Clamp slider bounds, decouple download/favorite checks from `build()`, handle seek/buffering states, and add shuffle/repeat/queue sheet. |
| **Floating Miniplayer** | `Miniplayer` (`lib/Ui/miniPlayer.dart`) | Shown at bottom center (`Align(0.0, 0.95)`) when `Isplaying` Cubit is `true`. Shows 60x60 art, title, artist, play/pause, next; tapping opens `PlayerPage`. | `flutter_bloc`, `just_audio`, `html_unescape` | **Partially implemented** (Fixed `width: 370`; attaches a new `BlocListener` with local `Timer` recreated on every rebuild; reads `nowplayingdata[currentint]` without bounds check) | Make responsive to screen width, guard index bounds, and move lyric-fetch reaction out of UI `BlocListener` into Player Bloc. |
| **Song Search** | `Search` (`lib/Ui/search.dart`) | Custom `SearchDelegate` calling `autocomplete.get` for IDs, then `song.getDetails` for full song objects; renders `SongListView(playlistid: 'Search')`. | `http`, `SearchDelegate`, `JioSaavnSong` | **Partially implemented / Buggy** (Clear `IconButton` `onPressed` is empty `{}`; query is not URI-encoded; `buildSuggestions` fires live API call on every keystroke without debouncing; `SongListView` for `'Search'` omits `Scaffold`/miniplayer) | Implement `query = ''`, URI-encode query, debounce input (300–400ms), handle empty/error states cleanly, and move API calls to a repository. |
| **Synced Lyrics (Preview & Full-Screen)** | `CenterLyricsView` (`lib/Lyrics/lyric_model.dart`), `LyricPage`, `Fulllyx` (`lib/Lyrics/full_lyrics.dart`) | Fetches Apple Music ID via iTunes Search + Paxsenix Apple Music LRC, and Spotify search + Paxsenix Spotify LRC. Parses `[mm:ss.xx]` / `[mm:ss.xxx]`. Tap-to-seek in `Fulllyx`; auto-scroll pauses for 900ms on user scroll. | `http`, `Lyrices` Cubit, `parseLRC` | **Partially implemented / Fragile** (Always runs both Spotify and Apple Music calls sequentially; `CenterLyricsView._getActiveIndex()` returns `0` when past the last lyric line; `Fulllyx` uses hardcoded `_lineHeight = 100` regardless of wrapped text height; `LyricPage` hardcodes white scaffold around dark/light `Fulllyx`) | Use parallel/fallback strategy cleanly, fix `_getActiveIndex` tail behavior, support dynamic line heights (`scrollable_positioned_list`), and handle plain-text vs synced lyrics explicitly. |
| **Favorites Bookmarking** | `Home`, `PlayerPage`, `SongListView`, `playingSong.dart` | Stores full `song.toJson()` + `addedAt` timestamp in Hive box `"favorite"` keyed by `song.id`, sorted newest first into global `favoriteSongs`. | `hive`, `hive_flutter`, `Seeker` Cubit | **Working (with architectural debt)** (No reactive updates to `Home` count without rebuild; global mutable `favoriteSongs`; `JioSaavnSong.fromJson` reads `json["320kbps"] == "true"` while `toJson` writes a `bool`, losing `kbps320` on reload) | Fix `toJson`/`fromJson` type mismatch, store favorites in a dedicated repository + Cubit/Bloc so counts and lists update reactively. |
| **Offline Track + Metadata + LRC Download** | `PlayerPage`, `SongDownloads` Cubit, `SongPipelineService` (`lib/Downloads/song_pipeline_service.dart`) | Downloads 320kbps audio via `Dio` to temp `.m4a`, fetches artwork bytes, embeds ID3/MP4 tags with `MetadataGod`, saves via `MediaStore` (`DirType.download`), fetches LRC and saves `.lrc` to `Download/Boycott Music`. | `dio`, `metadata_god`, `media_store_plus`, `path_provider` | **Partially implemented / Fragile** (`checkIfDownloaded` hardcodes `/storage/emulated/0/Download/Boycott Music` and calls `listSync()` inside `build()`; `audioUrl` is saved to `DirName.download` root while `.lrc` has `relativePath: 'Boycott Music'`, mismatching the check path; `fetchlrc` calls `lrc.toString()` on a `List<LyricLine>` fallback!) | Unify download destination path, use `MediaStore`/app-private or `Downloads/Boycott Music` consistently, store download index in local DB instead of `listSync()` in `build()`, and add offline playback library. |
| **Theme & Accent Color Settings** | `Home` Drawer (`lib/Ui/home.dart`), `Apptheam`, `ActiveColor` | Toggle dark/light mode (`#000000` vs `#FFFFFF`) and select 1 of 6 accent colors (`PinkAccent`, `RedAccent`, `indigoAccent`, `deepPurpleAccent`, `cyanAccent`, `greenAccent`), persisted in Hive box `"settings"`. | `hive_flutter`, `flutter_bloc` | **Working** (Works functionally; light mode mixes `Colors.purple[50]` surfaces with arbitrary accent colors like green/cyan, causing contrast issues; `MyApp` sets `darkTheme.scaffoldBackgroundColor` using `isdark`) | Adopt Material 3 `ColorScheme.fromSeed` / Stitch design tokens with verified WCAG AA contrast in both light and dark modes. |
| **Background Audio Notification** | `main.dart`, `song_list.dart` | Initializes `JustAudioBackground` with Android notification channel `'com.ryanheise.bg_demo.channel.audio'` and attaches `MediaItem` tags. | `just_audio_background`, `just_audio` | **Unverified** (`AndroidManifest.xml` permissions/service declarations could not be inspected before cleanup) | Verify `FOREGROUND_SERVICE` / `FOREGROUND_SERVICE_MEDIA_PLAYBACK` / `WAKE_LOCK` and `AudioService` manifest entries during modernization; replace demo channel ID. |

---

## 3. API Integration Audit

### Complete API Inventory

| API / Provider | Endpoint | Purpose | HTTP Method | Integration File | Status |
|---|---|---|---|---|---|
| **JioSaavn WebAPI (Playlist by Token)** | `https://www.jiosaavn.com/api.php?__call=webapi.get&token={playlistcode}&type=playlist&includeMetaTags=0&_format=json&_marker=0` | Fetch playlist metadata (`listid`, `listname`, `image`, `list_count`) | `GET` | `lib/API_Calls/playlist&song_fetcher.dart` (`JioSaavnAPI.fetchPlaylist`) | **Active / Unofficial** (Requires stripping `<!--` / `-->` from body; unauthenticated) |
| **JioSaavn Playlist Details** | `https://www.jiosaavn.com/api.php?__call=playlist.getDetails&_format=json&cc=in&_marker=0&listid={playlistId}` | Fetch full song array for a playlist ID | `GET` | `lib/API_Calls/playlist&song_fetcher.dart` (`PlaylistSongAPI.fetchSongs`) | **Active / Unofficial** |
| **JioSaavn Autocomplete Search** | `https://www.jiosaavn.com/api.php?__call=autocomplete.get&_format=json&_marker=0&cc=in&includeMetaTags=1&query={query}` | Search tracks and extract matching song IDs | `GET` | `lib/Ui/search.dart` (`fetchSongIdsFromSearch`) | **Active / Unofficial** (Coupled directly inside UI file; `query` not URL-encoded) |
| **JioSaavn Song Details** | `https://www.jiosaavn.com/api.php?__call=song.getDetails&_format=json&cc=in&_marker=0&pids={commaSeparatedIds}` | Hydrate full `JioSaavnSong` objects (including `encrypted_media_url`) | `GET` | `lib/Ui/search.dart` (`fetchFullSongDetails`) | **Active / Unofficial** |
| **JioSaavn Audio CDN (Decrypted)** | Decrypted via DES-ECB key `'38346591'` (`_12`, `_48`, `_96`, `_160`, `_320` `.mp4`/`.m4a` CDN URLs) | Stream audio (`96kbps`) and download high-quality audio (`320kbps`) | `GET` (`just_audio` / `Dio`) | `lib/Song_Decoder/decoder.dart`, `lib/Downloads/song_pipeline_service.dart` | **Active / Unofficial** |
| **iTunes Search API** | `https://itunes.apple.com/search?term={title artist}&entity=song&limit=1` | Resolve Apple Music `trackId` for lyrics lookup | `GET` | `lib/Lyrics/id&lrc_convertor.dart` (`fetchTrackId`) | **Active / Official public API** (Rate-limited; returns `null` on failure) |
| **Paxsenix Apple Music Lyrics** | `https://lyrics.paxsenix.org/apple-music/lyrics?id={trackId}` | Fetch line-timed LRC string (`data['lrc']`) | `GET` | `lib/Lyrics/lyric_provider.dart` (`fetchLyricLinesFromTitleArtist2`, `fetchLyricLinesFromTitleArtist3`) | **Fragile / Unofficial community API** (No SLA, prone to downtime/schema changes) |
| **Paxsenix Spotify Search** | `https://lyrics.paxsenix.org/spotify/search?q={query}` | Resolve Spotify `trackId` for fallback lyrics | `GET` | `lib/Lyrics/lyric_provider.dart` (`fetchLyricsFromQuery`, `fetchLyricsFromQuery1`) | **Fragile / Unofficial community API** |
| **Paxsenix Spotify Lyrics** | `https://lyrics.paxsenix.org/spotify/lyrics?id={trackId}` | Fetch raw LRC text | `GET` | `lib/Lyrics/lyric_provider.dart` (`fetchLyricsFromQuery`, `fetchLyricsFromQuery1`) | **Fragile / Unofficial community API** |
| **Vecteezy Static Asset URL** | `https://static.vecteezy.com/system/resources/previews/014/142/106/original/simple-music-logo-design-concept-vector.jpg` | Favorite playlist card image and fallback playlist cover | `GET` (`Image.network`) | `lib/Ui/home.dart`, `lib/Models/playlist_model.dart` | **Fragile** (External third-party URL hotlink; no local asset fallback) |

### Detailed API Audit Findings
1. **HTTP Clients & Headers**: Uses raw `package:http` static calls (`http.get`) for JioSaavn, iTunes, and Paxsenix, and a separate unconfigured `Dio()` instance inside `SongPipelineService` for downloads/artwork. **No custom `User-Agent`, `Accept`, or auth headers** are configured.
2. **Timeouts, Retries, Caching, Rate Limits**:
   - `http.get` calls have **zero timeouts**, **zero retry/backoff**, **zero response caching**, and **zero rate-limit (`429`) handling**.
   - `Dio` only sets 5-minute timeouts on `downloadToTemp`, not on `fetchArtworkBytes`.
3. **JSON Serialization & Model Quality**:
   - Manual `fromJson`/`toJson` maps only; no `json_serializable` or `freezed`.
   - `JioSaavnSong.fromJson` contains several verified defects:
     - Line 100 & 103: `firstWhere(...)` without `orElse` crashes if `encrypted_media_url` is empty/malformed.
     - Line 139: `rights: Map<String, String>.from(json["artistMap"] ?? {})` copies `artistMap` instead of `rights` (and throws if values are non-String).
     - Line 127 & 177: `fromJson` checks `json["320kbps"] == "true"`, whereas `toJson` serializes a `bool`, breaking round-trip deserialization from Hive.
   - `JiosaavnPlaylist` has misspelled `discription` and a dead `void operator +(JiosaavnPlaylist other) {}`.
4. **Duplicate Implementations**:
   - `lib/Song_Decoder/decoder.dart` defines 4 nearly identical DES decryption functions (`createDownloadLinks`, `createDownloadLinks320kbps`, `createDownloadLinks320kbps1`, `createDownloadLinksMaxQuality`).
   - `lib/Lyrics/lyric_provider.dart` duplicates `fetchLyricsFromQuery` / `fetchLyricsFromQuery1` and `fetchLyricLinesFromTitleArtist2` / `fetchLyricLinesFromTitleArtist3` solely to return parsed `List<LyricLine>` vs raw `lrc`.
5. **UI Coupling**:
   - `lib/Ui/search.dart` contains raw API URLs, HTTP calls, and JSON parsing directly in the UI layer.
   - `lib/Ui/home.dart` and `lib/Ui/song_list.dart` directly trigger API functions inside widget `build()` methods.
6. **Error Handling & States**:
   - `JioSaavnAPI.fetchPlaylist` and `PlaylistSongAPI.fetchSongs` throw uncaught `Exception`s inside `Future(playlistcollections)` / `Future(songFinder)` with no UI error handling.
   - `fetchLyricsFromQuery1` catches errors and returns `[LyricLine(...)]` from a function expected by `SongDownloads` to return a `String`, causing `[Instance of 'LyricLine']` to be written into `.lrc` files on failure.
7. **Secrets / Credentials Check**:
   - No user/API tokens or cloud API keys were found in the inspected Dart files.
   - A hardcoded 8-byte DES ECB key string exists in `lib/Song_Decoder/decoder.dart` (lines 16, 58, 94, 128 — client stream-URL obfuscation key for JioSaavn media URLs; value omitted per audit rule 7, though note it is a known public JioSaavn client parameter rather than a private account credential).

### Personal API Integration Readiness
To integrate your own personal APIs cleanly and replace/augment existing providers:
1. **Centralized API Client Architecture**: Introduce a single configured `Dio` client (`core/network/api_client.dart`) with `BaseOptions` (timeouts, JSON headers) and modular `Interceptor`s (auth token injection, structured logging in debug only, error normalization, retry on transient 5xx/timeouts).
2. **Service / Repository Abstraction**: Define domain repository interfaces (e.g., `MusicCatalogRepository`, `SearchRepository`, `LyricsRepository`, `FavoritesRepository`, `DownloadRepository`) so UI and Bloc layers never know whether data comes from your personal API, JioSaavn, or local cache.
3. **Configurable Base URLs & Environment Separation**: Use `--dart-define` / `--dart-define-from-file` (`env/dev.json`, `env/prod.json`) parsed into an `AppConfig` class so personal API base URLs and feature flags switch cleanly between dev, staging, and production without code edits.
4. **Secure Token Management**: If your personal APIs use JWT/OAuth/API keys, store tokens in `flutter_secure_storage` (never `Hive` plain boxes or `SharedPreferences`) and handle `401` refresh flow inside an auth `Interceptor`.
5. **Consistent Response & Error Envelope**: Introduce a typed `Result<T, AppFailure>` (or sealed `ApiResponse<T>`) mapping `DioException` / HTTP status codes to user-friendly failures (`NetworkFailure`, `UnauthorizedFailure`, `ServerFailure`, `NotFoundFailure`).
6. **Model Separation (DTO vs Domain)**: Keep API-specific DTOs (`data/dtos/`) separate from app domain models (`domain/entities/`). When your personal API replaces JioSaavn/Paxsenix, only the DTO + DataSource + Mapper change—zero UI or Bloc rewrites needed.
7. **Zero-Downtime Migration Strategy**: Implement new personal-API `RemoteDataSource`s behind the repository interfaces and swap providers one capability at a time (e.g., Catalog -> Search -> Stream URLs -> Lyrics -> Favorites Sync), verified with contract tests.

> **Pending Personal API Details:** Endpoints, HTTP methods, auth headers, pagination schemas, and JSON response payloads for your personal APIs are marked **Pending** until you provide your API documentation.

---

## 4. Architecture and Code Quality Audit

### Verified Architectural & Code Quality Issues
1. **Stateful Resources Created in `build()` (`lib/main.dart`)**:
   - `MyApp.build()` constructs `AudioPlayer()`, registers a `playerStateStream` listener, calls `context.read<PlayIndex>().current(player)`, and calls `loadFavoriteSongs()` on every widget rebuild. `player` and `playerSub` are never disposed.
2. **Global Mutable State (`lib/Song_Data/`)**:
   - `nowplayingdata`, `favoriteSongs`, `playlistcollection`, `topGenreTamil`, `topGenreMalayalam`, `topGenreHindi`, `topGenreEnglish`, `editorPick`, `freshHits`, and `topKPops` are top-level mutable Dart lists mutated asynchronously without change notifications.
3. **Stream Subscription Leaks in Cubits (`lib/Bloc/bloc_model.dart`)**:
   - `PlayIndex.current()`, `Position.position()`, and `SongDuration.duration()` subscribe to streams every time they are invoked (often inside `build()`), never cancel prior subscriptions, and never override `close()`.
4. **Synchronous File I/O Inside `build()` (`lib/Ui/player_page.dart`, `lib/Bloc/bloc_model.dart`)**:
   - `PlayerPage` triggers `checkIfDownloaded()` inside `BlocBuilder.builder`, which calls `Directory.listSync()` on `/storage/emulated/0/Download` and `/storage/emulated/0/Download/Boycott Music` synchronously on the main UI isolate.
5. **UI Coupled with Side Effects**:
   - `Miniplayer.build()` declares local `Timer? _indexTimer` and `int? _lastIndex` inside `build()` (reset on every rebuild!) and calls `setLyrics` inside a `BlocListener`.
   - `PlayerPage.build()` duplicates the same `_indexTimer` / `_lastIndex` inside `build()` and emits `Seeker.isfav()` inside `BlocBuilder.builder`.
6. **Code Duplication**:
   - `home.dart` repeats 8 almost identical 70-line `Padding` + `SizedBox(height: 290, child: FutureBuilder(... GridView.builder ...))` blocks.
   - `song_list.dart` duplicates the entire `playsong()` + `ListView.builder` + `ListTile` structure 3 times (`FAV`, `Search`, and network playlists).
   - `player_page.dart` duplicates the entire 40-line `downloadSong(...)` argument list for both `DownloadState.failed` and `DownloadState.notDownloaded`.
7. **Naming & Null-Safety Hygiene**:
   - Misspelled identifiers throughout: `Apptheam`, `Lyrices`, `Fulllyx`, `discription`, `currint`, `snapshort`, `responce`, `decryptedUrl360kbps`.
   - `player_page.dart` uses `// ignore_for_file: use_build_context_synchronously` and `playindex` indexing (`nowplayingdata[playindex]`) without checking `playindex < 0 || playindex >= nowplayingdata.length` (Note: `PlayIndex` initializes at `-1`, so building `PlayerPage` or `Miniplayer` at `-1` throws a `RangeError`).
   - `song_list.dart` uses `final unescape = HtmlUnescape();` recreated per build and `Future(songFinder)` instead of returning the `Future`.

---

## 5. Dependency and Compatibility Audit

Inspected from `pubspec.yaml` (Dart SDK `^3.10.0`) and `android/app/build.gradle.kts`:

| Dependency | Current Constraint | Purpose | Currency / Status | Compatibility & Risks | Recommendation |
|---|---|---|---|---|---|
| `flutter_bloc` | `^9.1.1` | Cubit/Bloc state management | Modern (v9.x) | Compatible with Dart 3.x | **Keep** (refactor Cubits to proper Blocs/Cubits with lifecycle cleanup). |
| `http` | `^1.6.0` | REST API calls | Current | Lacks interceptors/cancellation; redundant alongside `dio` | **Consolidate onto `dio`** for unified client/interceptors. |
| `dio` | `^5.9.0` | File downloads & artwork fetch | Current (v5.x) | Good; reuse as primary HTTP client | **Keep & promote** to centralized API client. |
| `just_audio` | `^0.10.5` | Audio playback | Modern | Uses deprecated `ConcatenatingAudioSource` in `song_list.dart` | **Keep**, migrate to `player.setAudioSources(...)`. |
| `just_audio_background` | `^0.0.1-beta.17` | Background playback & media notification | Beta / tightly coupled to `just_audio` | Requires strict Android manifest `AudioService` & foreground service type on Android 14+ (API 34+) | **Verify manifest & evaluate `audio_service`** directly if custom queue/background controls grow. |
| `hive` / `hive_flutter` | `^2.2.3` / `^1.1.0` | Local key-value storage | **Stagnant / legacy v2** (original `hive` unmaintained) | Works on Dart 3 but lacks active maintenance and encryption hygiene for tokens | **Migrate** to `hive_ce` / `hive_ce_flutter` (or `drift`/`isar` + `flutter_secure_storage` for secrets). |
| `dart_des` | `^1.0.2` | DES decryption for JioSaavn URLs | Legacy (`1.0.2`) | Only needed while JioSaavn encrypted URLs remain active | **Retain temporarily** behind `JioSaavnDataSource`; remove when personal API replaces JioSaavn. |
| `html_unescape` | `^2.0.0` | Decode HTML entities in titles/artists | Stable | Fine for legacy JioSaavn strings | **Keep** inside JioSaavn mapper only. |
| `metadata_god` | `^1.1.0` | Write MP4/audio metadata tags | Native/FFI plugin | Potential NDK/Rust/native build fragility on newer AGP/iOS builds | **Verify Android build**; consider server-side tagging or `audiotags` if build breaks. |
| `media_store_plus` | `^0.1.3` | Save downloaded tracks to Android MediaStore | Older / Android-only | Scoped storage behavior varies across Android 10–15 (`WRITE_EXTERNAL_STORAGE` vs MediaStore API) | **Audit permissions & targetSdk 35/36 behavior**. |
| `path_provider` | `^2.1.5` | Temp/app directory resolution | Current | Compatible | **Keep**. |
| `ytmusicapi_dart` | `^2.3.0` | Unused in `lib/` | **Dead dependency** | Unnecessary bloat & transitive conflicts | **Remove** unless planned for use. |
| `youtube_explode_dart` | `^3.0.5` | Unused in `lib/` | **Dead dependency** | Heavy transitive deps (`http`, XML, etc.) | **Remove**. |
| `jiosaavn` | `^0.1.1` | Unused in `lib/` | **Dead dependency** | App wrote custom JioSaavn API calls instead | **Remove**. |
| `uri` | `^1.0.0` | Unused in `lib/` | **Dead dependency** | Redundant with `dart:core` `Uri` | **Remove**. |
| `html` | `^0.15.4` | Unused in `lib/` | **Dead dependency** | Redundant | **Remove**. |
| `flutter_cache_manager` | `^3.4.1` | Unused directly in `lib/` | **Unused directly** | Consider `cached_network_image` for UI image caching | **Replace/use intentionally**. |
| `cupertino_icons` | `^1.0.8` | iOS icons | Standard | Harmless if targeting iOS; optional for Android-only | **Keep** or remove if Android-only. |
| `flutter_launcher_icons` / `flutter_native_splash` | `^0.14.3` / `^2.4.6` | App icon & splash generation | Modern | Currently in `dependencies` instead of `dev_dependencies` | **Move to `dev_dependencies`**. |
| `flutter_lints` | `^6.0.0` | Lint rules | Modern | `analysis_options.yaml` rules unverified | **Keep** and enforce strict lints. |

### Android Gradle / Toolchain Compatibility
- `android/app/build.gradle.kts` uses modern Kotlin DSL and Java 17 (`JavaVersion.VERSION_17`), which aligns with AGP 8.x+.
- Exact `com.android.application` plugin version, `org.jetbrains.kotlin.android` version, and Gradle wrapper version in `settings.gradle.kts` / `gradle-wrapper.properties` are **Unverified** because those files were not read prior to cleanup.
- Release `buildTypes` currently signs with `debug` keys (`signingConfigs.getByName("debug")`), which blocks Google Play / production release.

---

## 6. UI/UX Audit for Google Stitch

### Global UI/UX Evaluation
- **Design Consistency**: Minimalist monochrome canvas (`#000000` dark / `#FFFFFF` light) accented almost exclusively by a single user-selected neon/accent color (`PinkAccent`, `RedAccent`, `indigoAccent`, `deepPurpleAccent`, `cyanAccent`, `greenAccent`) applied to *every* text label, icon, and heading.
- **Typography & Contrast**: Uses default system font with heavy bold weights (`FontWeight.w900` / `w700`) everywhere. In Light Mode, `cyanAccent` (`#18FFFF`) and `greenAccent` (`#00E676`) on `#FFFFFF` fail WCAG AA contrast severely; secondary text (`Song Count-`) has identical visual weight to titles.
- **Responsiveness**: Relies on hardcoded pixel sizes (`mainAxisExtent: 200`, `height: 290`, `Miniplayer width: 370`, `PlayerPage artwork: 350x350`, `Fulllyx title width: 200`, `Miniplayer title width: 212`). Will clip or overflow on narrow devices (<370dp) or landscape/tablet viewports.
- **States (Loading / Empty / Error)**:
  - **Home**: No loading skeletons, no empty state if offline, no error banner.
  - **SongList**: No loading spinner or error state for playlists; only `FAV` shows `"No song found"`.
  - **Search**: Shows `CircularProgressIndicator` (unthemed) and raw `"Error${snapshot.error}"`.
- **Feedback & Transitions**: Uses default `MaterialPageRoute` transitions; no snackbars/toasts on download start/completion/failure or favorite toggle.

### Complete Stitch Screen Inventory

| Screen | Current Purpose | Existing Functionality | UI/UX Problems | Must-Preserve Interactions & Components | Stitch Redesign Recommendations |
|---|---|---|---|---|---|
| **1. Home Screen** (`Home`) | Primary discovery hub & library entry | AppBar (drawer menu, `"Music Api"` title, search icon), Drawer (Dark Mode switch, Active Color selector), vertical list of horizontal carousels (Favorites + 8 genre/curated sections), floating `Miniplayer`. | Fixed heights (`290`), cramped 2-line titles colliding with `"Song Count- X"`, external Vecteezy URL for Favorites card, no loading/error/refresh states, unstyled `Drawer`. | Drawer settings (theme + accent), Search trigger, Favorites entry card, horizontal playlist carousels, persistent bottom Miniplayer. | Clean editorial section headers, responsive card sizing (`AspectRatio`), local vector/branded Favorites cover, shimmer loading states, dedicated Settings bottom sheet or styled drawer, neutral text hierarchy (primary title vs muted song count). |
| **2. Song List Screen** (`SongListView`) | Display tracks inside a playlist or Favorites | AppBar with back button & playlist title, scrollable list of song cards (`thumbnail`, `title`, `primaryArtists`), tap to play queue + open `PlayerPage`, floating `Miniplayer`. | No track duration, no loading/error state for API playlists, no active-track highlight on the currently playing row, raw `ListTile` inside uniform boxes, bottom items hidden behind `Miniplayer`. | Back navigation, playlist header, track tap-to-play queue at index, Favorites & playlist modes, Miniplayer overlay. | Add bottom list padding above Miniplayer, highlight currently playing track, add playlist header banner (art + count + Play All), shimmer skeleton, and pull-to-refresh. |
| **3. Search Screen** (`Search`) | Search songs across catalog | `SearchDelegate` app bar with text field, clear icon (broken), back arrow, live search results rendered via `SongListView`. | Empty `onPressed` on clear icon, fires API on every keystroke, `"Type to search"` unthemed, no empty-results view, missing Miniplayer inside search results. | Instant search input, clear query button, back navigation, tap result to play & open `PlayerPage`. | Replace `SearchDelegate` with a dedicated `SearchScreen` featuring debounced search bar, recent searches (optional), clear button that resets state, empty/no-results/error states, and Miniplayer clearance. |
| **4. Now Playing Screen** (`PlayerPage`) | Full-screen media playback & track actions | Back button + `"Now Playing"` header, 1:1 album artwork, track title + artists, 2-line synced lyrics preview (tap -> Lyrics), seek slider + timestamps, Favorite / Previous / Play-Pause / Next / Download controls. | Fixed `350x350` image overflows small screens, single accent color on all text reduces hierarchy, hidden slider thumb, no download progress feedback beyond tiny spinner, no repeat/shuffle/queue controls. | Artwork, title/artist, 2-line `CenterLyricsView` tap target, seek scrubber, Favorite toggle, Prev/Play-Pause/Next, Download button states (`notDownloaded` / `downloading` / `downloaded` / `failed`). | Dynamic/adaptive backdrop (blurred artwork or subtle tonal surface), responsive `AspectRatio` artwork, clear typographic hierarchy, accessible thumb-friendly scrubber, tactile lyrics card preview, clear download toast/progress state. |
| **5. Full Lyrics Screen** (`LyricPage` / `Fulllyx`) | Immersive synced lyrics & playback control | Header with back button, 100x100 artwork, title & artist; scrollable LRC lines (active highlighted, tap any line to seek); bottom seek bar + Prev/Play-Pause/Next. | `LyricPage` wraps dark `Fulllyx` in hardcoded white `Scaffold`, fixed `width: 200` header text, fixed `_lineHeight = 100` clips/misaligns multi-line lyrics, same `fontSize: 25` for active and inactive lines, no fallback indicator when lyrics are unsynced/unavailable. | Header track summary, tap-to-seek on any lyric line, auto-scroll pausing during manual scroll, bottom scrubber + playback controls. | Unified theme background, dynamic line heights with smooth active line scaling & opacity fade, subtle gradient edge masks top/bottom, "Jump to current line" button if user scrolls away. |
| **6. Floating Miniplayer** (`Miniplayer`) | Persistent quick-control bar across browse screens | Rounded glowing container showing cover art, scrolling/truncated title & artist, Play/Pause, Next; tap opens `PlayerPage`. | Hardcoded `width: 370` overflows <370dp phones and looks small on tablets; heavy 4-layer outer `BoxShadow` blur looks harsh in light mode; no progress indicator. | Visibility toggled by active playback state, cover/title/artist display, Play/Pause, Next, tap-to-expand `PlayerPage`. | Responsive full-width floating bar (`margin: EdgeInsets.symmetric(horizontal: 12)`), subtle thin top/bottom progress bar, clean elevation/glass surface, swipe-to-dismiss or swipe-next gesture. |

### Stitch Design Alignment Rules
- Stitch designs will serve as the single visual source of truth for colors, typography, spacing, and component geometry.
- The Flutter implementation must extract reusable components (`PlaylistCard`, `SongTile`, `MiniplayerBar`, `SyncedLyricsView`, `PlayerControls`) and preserve all existing playback, queue, favorites, download, and settings behaviors without adding unapproved visual clutter.

---

## 7. Performance and Security Audit

### Performance Findings
1. **Critical — Repeated `AudioPlayer` Allocation & Unclosed Listeners (`lib/main.dart`)**: `AudioPlayer()` is created inside `_MyAppState.build()`, leaking native ExoPlayer instances and stream listeners on any theme/app rebuild.
2. **High — Synchronous Filesystem Scan in `build()` (`lib/Bloc/bloc_model.dart` + `lib/Ui/player_page.dart`)**: `checkIfDownloaded()` calls `Directory.listSync()` synchronously on the main UI thread during `PlayerPage` builds, causing frame drops/jank.
3. **High — Uncancelled Stream Subscriptions in `build()` (`lib/Bloc/bloc_model.dart`, `lib/Ui/player_page.dart`, `lib/Ui/miniPlayer.dart`)**: Calling `.current(player)` / `.position(player)` / `.duration(player)` repeatedly attaches duplicate stream listeners that emit redundant Cubit states.
4. **High — Eager Startup API Burst (`lib/Ui/home.dart`, `lib/Song_Data/playlist_collection.dart`)**: Launches **56 concurrent `http.get` requests** (across 8 playlist sections) on Home build—and re-triggers them whenever `Home` rebuilds—saturating mobile radio/bandwidth and causing image/layout thrashing.
5. **Medium — Uncached Network Images**: Uses raw `Image.network` without `cached_network_image`, `memCacheWidth`, or placeholders/error widgets (`flutter_cache_manager` is in `pubspec.yaml` but unused).
6. **Medium — Search Keystroke Storm**: Every character typed in `Search` triggers `autocomplete.get` + `song.getDetails` without debouncing or request cancellation.
7. **Low — `full_lyrics.dart` `didUpdateWidget` Extra `setState`**: Calls `setState(() {})` inside `didUpdateWidget`, scheduling redundant rebuilds during playback position ticks.

### Security Findings
1. **Medium — Hardcoded DES Decryption Key (`lib/Song_Decoder/decoder.dart`)**: The 8-byte DES-ECB key used for JioSaavn media URL decryption is hardcoded in 4 functions. While this is a known public client parameter for JioSaavn's API rather than a personal user secret, any future personal API secrets/tokens must **never** be hardcoded in Dart source.
2. **Medium — Unauthenticated & Unsanitized API Inputs (`lib/Ui/search.dart`, `lib/Lyrics/lyric_provider.dart`)**: Search `query` in `fetchSongIdsFromSearch` is interpolated directly into the URI string (`...&query=$query`) without `Uri.encodeQueryComponent`, allowing query-parameter injection.
3. **Medium — Unvalidated Filename in File Downloads (`lib/Downloads/song_pipeline_service.dart`, `lib/Bloc/bloc_model.dart`)**: Song titles from external APIs are interpolated directly into file paths (`'${tempDir.path}/$filename.m4a'` and `'$title.lrc'`) without path-traversal or illegal-character sanitization (`/`, `..`, `:`, `?`).
4. **Medium — Debug Signing in Release Build (`android/app/build.gradle.kts`)**: `buildTypes.release` explicitly uses `signingConfigs.getByName("debug")`.
5. **Medium — Sensitive / Debug `print()` Calls**: Production code uses `print(...)` in `player_page.dart` (printing decrypted 320kbps URLs), `search.dart`, `lyric_provider.dart`, `id&lrc_convertor.dart`, and `song_pipeline_service.dart`.
6. **Low / Unverified — Android Manifest & Cleartext Traffic**: `AndroidManifest.xml` could not be inspected prior to cleanup; permissions (`INTERNET`, `WAKE_LOCK`, `FOREGROUND_SERVICE`, `READ_MEDIA_AUDIO`, `WRITE_EXTERNAL_STORAGE`), exported components, and `usesCleartextTraffic` status are **Unverified**.
7. **Low — Unencrypted Local Storage**: Hive boxes (`"favorite"`, `"settings"`) are unencrypted (acceptable for non-sensitive preferences/bookmarks, unacceptable if personal auth tokens are added later).

---

## 8. Testing and Build Audit

| Check | Status | Details |
|---|---|---|
| **Unit Tests** | **Unavailable / Unverified** | No unit tests existed in `lib/`; `test/widget_test.dart` was present in the initial file tree but was not read prior to cleanup and cannot be executed in this environment. |
| **Widget Tests** | **Unavailable / Unverified** | `test/widget_test.dart` not inspected; `flutter test` unavailable (no Flutter SDK in container). |
| **Integration Tests** | **Missing** | No `integration_test/` directory in initial file tree. |
| **Android Build (`assembleDebug`)** | **Unavailable / Not Executed** | Android/Gradle SDK unavailable in container and `android/` was removed during Turn 1 rewrite. |
| **Static Analysis (`flutter analyze`)** | **Unavailable / Not Executed** | `analysis_options.yaml` was not inspected and Dart/Flutter analyzer could not be run. |
| **Android Manifest & Permissions** | **Unverified** | `android/app/src/main/AndroidManifest.xml`, `debug/AndroidManifest.xml`, `profile/AndroidManifest.xml` were not inspected prior to cleanup. |
| **Gradle Wrapper / Settings** | **Unverified** | `gradle-wrapper.properties`, `gradle.properties`, `settings.gradle.kts` were not inspected prior to cleanup. |

*(Static code inspection of the 15 Dart files revealed multiple runtime crash risks, including `Slider` value out-of-bounds assertion, `PlayIndex` initial `-1` index access, `firstWhere` without `orElse` on empty encrypted URLs, and `Directory('/storage/emulated/0/Download').listSync()` throwing on missing paths/permissions.)*

---

## 9. Final Audit Report

### A. Executive Summary
The existing Flutter app (`boycott_subscription` / **Boycott Sub**) delivers a compelling core feature set—curated music browsing, search, streaming playback, synced LRC lyrics, favorites, and offline M4A + LRC downloads—with a working UI flow across 6 screens/overlays. However, the codebase is **not production-ready** for long-term maintenance or personal API integration. Its primary blockers are lifecycle/state bugs (`AudioPlayer` created inside `MyApp.build()`, uncancelled stream subscriptions, `void async` functions passed to `FutureBuilder`, synchronous file I/O in `build()`), direct coupling of UI widgets to unofficial JioSaavn/Paxsenix APIs, dead dependencies, and hardcoded dimensions/colors. **The business logic and user flows are salvageable**, so a structured, incremental refactor into a layered feature-first Clean/Repository architecture is recommended rather than starting from zero.

### B. Existing Architecture
- **Pattern**: Monolithic Presentation + Cubit helpers + Top-level mutable global lists (`nowplayingdata`, `favoriteSongs`, 8 playlist lists).
- **Data Flow**: UI Widget (`build()`) -> Global function / `http.get` -> Mutates global list -> `FutureBuilder` / `BlocBuilder` -> `AudioPlayer` passed via constructor drilling.
- **Persistence**: Untyped Hive boxes (`"favorite"`, `"settings"`) + raw `/storage/emulated/0/Download/Boycott Music` path checks + `MediaStore`.

### C. Complete Feature Inventory
*(See Section 2 table for full per-feature breakdown: 11 verified features — 2 Working, 8 Partially Implemented/Buggy, 1 Unverified.)*

### D. API Integration Inventory
*(See Section 3 table for full per-endpoint breakdown: 9 API endpoints across JioSaavn, iTunes, and Paxsenix, plus 1 external Vecteezy image URL.)*

### E. Dependency and Compatibility Report
*(See Section 5 table: 6 unused dependencies in `pubspec.yaml`, 1 unmaintained local DB (`hive` v2), 1 beta media plugin (`just_audio_background`), and unverified Gradle/AGP/Manifest versions.)*

### F. UI/UX Screen Inventory
*(See Section 6 table: 6 screens/overlays — `Home`, `SongListView`, `Search`, `PlayerPage`, `LyricPage`/`Fulllyx`, and `Miniplayer`.)*

### G. Security and Performance Findings
- **Performance Top Issues**: `AudioPlayer()` allocated inside `build()`; 56 eager API calls on Home without caching; `Directory.listSync()` on main thread; duplicate stream `.listen()` leaks; uncached `Image.network`; undebounced search.
- **Security Top Issues**: Unsanitized search query string interpolation; unsanitized song title in local file paths; release build configured with debug signing; verbose `print()` logging of media URLs; unverified `AndroidManifest.xml` permissions/cleartext settings.

### H. Technical Debt

| Category | Item | Action |
|---|---|---|
| **Fix Immediately** | `AudioPlayer` creation, stream listener & `loadFavoriteSongs()` inside `MyApp.build()` | **Fix** — move to singleton service + lifecycle-managed Bloc/Cubit |
| **Fix Immediately** | `Future(voidAsyncFn)` in `Home` & `SongListView` | **Fix** — return typed `Future`s via Repository/Bloc |
| **Fix Immediately** | `Slider` unclamped `value`, `PlayIndex == -1` out-of-bounds access, `firstWhere` without `orElse` | **Fix** — clamp bounds & add null/empty guards |
| **Fix Immediately** | Broken search clear button (`onPressed: () {}`), unencoded search query, duplicated playlist code (`8XHj9btcj6SdFAUQTknEXA__`), trailing `?` on `"v6gwjI,5dnc_?"` | **Fix** |
| **Refactor** | Global mutable lists (`playingSong.dart`, `playlist_collection.dart`), UI-embedded HTTP calls (`search.dart`), duplicate `decoder.dart` / `lyric_provider.dart` functions, typos (`Apptheam`, `Lyrices`, `Fulllyx`, `discription`) | **Refactor** into repositories, DTOs, and clean feature Blocs |
| **Refactor** | Sync `listSync()` in `checkIfDownloaded()` and mismatched `.m4a` vs `.lrc` download folders | **Refactor** into indexed local download tracking + unified folder |
| **Remove** | Unused dependencies (`ytmusicapi_dart`, `youtube_explode_dart`, `jiosaavn`, `uri`, `html`, `flutter_cache_manager`) | **Remove** |
| **Retain** | DES decryption logic (until personal API replaces JioSaavn), LRC timestamp parser (`parseLRC`), `MetadataGod` / `MediaStore` download pipeline concept, user-customizable theme + accent feature | **Retain & encapsulate** |

### I. Modernization Recommendations

#### Proposed Modernized Project Architecture (Feature-First Layered Architecture)
```text
lib/
├── main.dart
├── app/
│   ├── app.dart                     # MaterialApp.router + global BlocProviders
│   ├── config/app_config.dart       # --dart-define env config (dev/prod base URLs)
│   ├── di/service_locator.dart      # get_it setup (Dio, AudioHandler, Repos, Blocs)
│   ├── router/app_router.dart       # go_router declarative routes
│   └── theme/app_theme.dart         # Stitch design tokens, light/dark ColorSchemes
├── core/
│   ├── error/failures.dart          # Sealed AppFailure types
│   ├── network/
│   │   ├── api_client.dart          # Centralized Dio + auth/retry/logging interceptors
│   │   └── api_result.dart          # Typed Result<T>
│   ├── storage/
│   │   ├── secure_storage.dart      # Token storage (flutter_secure_storage)
│   │   └── local_storage.dart       # hive_ce boxes / typed adapters
│   └── utils/
│       ├── lrc_parser.dart
│       └── filename_sanitizer.dart
├── features/
│   ├── home/                        # data (DTOs, JioSaavn/PersonalApi datasource, repo), domain, presentation (HomeBloc, widgets)
│   ├── playlist/                    # Playlist songs + PlayQueue integration
│   ├── search/                      # Debounced SearchBloc + SearchScreen
│   ├── player/                      # AudioPlayerService (just_audio + audio_service), PlayerBloc, PlayerScreen, Miniplayer
│   ├── lyrics/                      # LyricsRepository (Personal API / fallback), LyricsBloc, FullLyricsScreen
│   ├── favorites/                   # FavoritesRepository (local + optional remote sync), FavoritesBloc
│   ├── downloads/                   # DownloadService (Dio + MetadataGod + MediaStore + local index), DownloadsBloc
│   └── settings/                    # ThemeMode + AccentColor SettingsCubit
```
- **Why this fits**: Preserves `flutter_bloc` (already used in the repo), eliminates global mutable state, isolates third-party JioSaavn/Paxsenix quirks behind `data/` sources so your personal APIs plug in seamlessly via `domain/` repository interfaces, and keeps Stitch UI screens pure presentation widgets.

### J. Risk Assessment

| Severity | Risk | Why It Matters |
|---|---|---|
| **Critical** | `AudioPlayer` and stream listeners instantiated inside `MyApp.build()` and child `build()` methods | Causes native audio player leaks, duplicate audio/notification events, unpredictable playback crashes, and severe memory growth. |
| **Critical** | Unofficial third-party dependencies (JioSaavn internal `api.php` + `lyrics.paxsenix.org`) with zero error handling | Any endpoint/CORS/rate-limit/schema change silently breaks playlists, search, playback, or lyrics across the app. |
| **High** | `Future(voidAsync)` pattern in `Home` & `SongListView` + `PlayIndex(-1)` / unclamped `Slider` | Produces blank lists on slow networks, `RangeError` crashes on empty queues, and Flutter `AssertionError` crashes during seek/track transitions. |
| **High** | Release build uses debug signing & `AndroidManifest.xml` is unverified | Prevents store/production distribution and risks runtime crashes on Android 13–15 (`FOREGROUND_SERVICE_MEDIA_PLAYBACK`, scoped storage permissions). |
| **High** | Synchronous `Directory('/storage/emulated/0/Download').listSync()` in `build()` + unsanitized file paths | Causes UI jank, fails on iOS or restricted Android directories, and risks malformed file paths from track titles. |
| **Medium** | 56 concurrent uncached HTTP requests on startup + uncached `Image.network` | Wastes cellular data, slows app startup, and risks API rate-limiting. |
| **Medium** | Hardcoded fixed UI dimensions (`370`, `350`, `290`, `200`) & low-contrast accent colors (`cyanAccent`/`greenAccent` on white) | Breaks layout on small/large Android screens and fails accessibility legibility standards. |
| **Medium** | Zero automated test coverage & 6 unused `pubspec.yaml` packages | Increases regression risk during API migration and inflates APK size/build conflicts. |
| **Low** | Legacy `hive` v2 package & misspelling/typos in class/field names | Slows developer onboarding and increases maintenance friction over time. |

### K. Modernization Roadmap

| Phase | Objectives | Files / Modules Involved | Dependencies | Risks | Expected Outcome | Completion Criteria |
|---|---|---|---|---|---|---|
| **1. Project Preparation & Backup** | Restore original Flutter repo snapshot on a dedicated branch, tag baseline, inspect missing Android/test files (`AndroidManifest.xml`, `gradle-wrapper.properties`, `test/`). | Git branches, `android/`, `pubspec.yaml`, `analysis_options.yaml` | GitHub repo access | Working against stale/wrong branch | Clean baseline branch with verified build & full file visibility | `flutter analyze` and `flutter build apk --debug` baseline recorded |
| **2. Architecture & Dependency Modernization** | Remove 6 unused packages, move dev tools to `dev_dependencies`, add `get_it`, `go_router`, `cached_network_image`, `flutter_secure_storage`, `hive_ce`; establish feature-first folder structure and fix `MyApp` lifecycle. | `pubspec.yaml`, `lib/main.dart`, `lib/app/`, `lib/core/` | Phase 1 | Plugin compatibility with Gradle/Android SDK | Clean DI, routing, and zero `build()` leaks | App boots cleanly with `flutter analyze` passing 0 errors |
| **3. API Architecture Preparation** | Implement `ApiClient` (`Dio` + interceptors), `AppConfig` (`--dart-define`), `Result`/`AppFailure`, domain entities, and repository interfaces; wrap existing JioSaavn/Paxsenix calls in isolated `DataSource`s. | `lib/core/network/`, `lib/features/*/domain/`, `lib/features/*/data/` | Phase 2 | Breaking existing deserialization | Legacy APIs still work identically via clean repositories | All existing playlists, search, playback, and lyrics work through repositories |
| **4. Personal API Integration** | Implement `PersonalApiDataSource`s, DTOs, mappers, and secure auth interceptor using your API specs; switch repositories via config/feature flags. | `lib/features/*/data/datasources/`, `lib/core/storage/secure_storage.dart` | Phase 3 + Personal API docs | Schema mismatch, auth edge cases | Seamless migration to personal APIs with fallback capability | Integration/contract tests pass against personal dev API |
| **5. Functionality Improvements** | Fix `Search` clear/debounce/encoding, fix `Slider` clamping & `PlayIndex` bounds, unify download folder & local download DB index, fix `CenterLyricsView` tail index, add offline playback queue. | `player`, `search`, `lyrics`, `downloads`, `favorites` Blocs & repos | Phase 3/4 | Regressing existing queue/download UX | Reliable playback, search, lyrics, favorites, and downloads | All bug items in Section 2 & H verified fixed |
| **6. Google Stitch UI Redesign** | Design all 6 core screens + dialogs/empty/error/loading states in Google Stitch using unified dark/light color tokens and responsive breakpoints. | Google Stitch project specs | Feature inventory (Section 6) | Missing edge states (loading/empty/error/offline) | Approved Stitch screens & design tokens | User sign-off on all 6 Stitch screens |
| **7. Flutter UI Implementation** | Build reusable Stitch theme & widgets (`PlaylistCard`, `SongTile`, `MiniplayerBar`, `SyncedLyricsView`) and wire all 6 screens to existing Blocs/repositories. | `lib/app/theme/`, `lib/features/*/presentation/` | Phase 5 + Phase 6 | Layout drift or accidental logic inside widgets | Pixel-accurate Stitch UI with clean Bloc wiring | Visual parity verified across small, standard, and tablet Android sizes |
| **8. Testing & Performance Optimization** | Write unit tests (DES decoder, LRC parser, DTO mappers, Blocs), widget tests (Player, Search, Lyrics), profile startup & frame times, verify image caching. | `test/` | Phase 7 | Flaky async audio/network tests without mocks | High confidence & smooth 60fps UI | `flutter test` green; startup & scroll profiling clean |
| **9. Android Release Preparation** | Audit `AndroidManifest.xml` permissions (`FOREGROUND_SERVICE_MEDIA_PLAYBACK`, scoped storage), configure release keystore/ProGuard/R8, update app ID from `com.example.*`, test release APK/AAB. | `android/app/build.gradle.kts`, `AndroidManifest.xml`, `proguard-rules.pro` | Phase 8 | Release R8 stripping or Android 14/15 permission denials | Production-ready signed AAB/APK | Signed release build tested on physical Android devices |

### L. Questions and Missing Information

Before beginning Phase 2+ implementation, please provide:

1. **Repository & Missing Files**:
   - Confirm whether you want Phase 2+ implementation performed on a **fresh Flutter workspace** (or a branch restored from GitHub `Ajinkumar-project/Boycott-subscription`) so `lib/`, `android/`, and `test/` are present on disk.
   - Share `android/app/src/main/AndroidManifest.xml`, `android/gradle/wrapper/gradle-wrapper.properties`, `android/settings.gradle.kts`, `analysis_options.yaml`, and `test/widget_test.dart` if auditing the exact original native/test setup is required before refactoring.
2. **Personal API Documentation**:
   - Base URLs (dev/staging/prod), endpoints, HTTP methods, query/body schemas, pagination format, and sample JSON responses for catalog/playlists, search, streaming URLs, lyrics, and (if applicable) user favorites/sync.
3. **API Authentication Requirements**:
   - Auth type (e.g., Bearer JWT, OAuth2, API key header, public/anonymous), token refresh endpoint, and whether user login/registration screens should be added.
4. **Feature & Scope Changes**:
   - Should **offline playback** (playing downloaded `.m4a` + `.lrc` files directly inside the app) be added, or only downloading to device storage?
   - Are `ytmusicapi_dart` / `youtube_explode_dart` intended for future integration or safe to remove?
   - Do you want queue management, shuffle, repeat modes, or multi-language filtering added?
5. **Target Platforms & UI Preferences**:
   - Are we targeting **Android only** going forward (removing `ios/`, `macos/`, `linux/`, `windows/`, `web/`), or multi-platform?
   - What brand name should replace `"Music Api"` / `"Boycott Sub"` and what package ID should replace `com.example.boycott_subscription`?
   - Do you want to retain the 6-color Accent Color picker alongside Dark/Light mode in the Stitch redesign, or adopt a unified fixed palette?
6. **External Services & Configuration** *(never paste raw secrets in chat)*:
   - Confirm if any Firebase services, analytics, crash reporting (e.g., Crashlytics), or push notifications will be used, and how `--dart-define` / `.env` config keys will be named.
