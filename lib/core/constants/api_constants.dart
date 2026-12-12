/// Backend API and authentication contract constants.
///
/// Provenance:
/// - `[PDF-Verified]`: Derived directly from
///   `docs/boycott-sub-backend-api-documentation.pdf`.
/// - `[Owner-Supplied Backend Reference — Direct Repo Inaccessible]`:
///   Documented from owner-supplied references to `Ajinkumar-project/music-`
///   where direct backend repository inspection was unavailable.
abstract final class ApiConstants {
  /// `[PDF-Verified]` Base API path prefix mounted by Django REST Framework.
  static const String apiPrefix = '/api/';

  /// `[PDF-Verified]` HttpOnly rotating refresh cookie issued by the backend.
  static const String refreshCookieName = 'boycott_refresh';

  /// `[PDF-Verified]` Path scope of [refreshCookieName] on the backend.
  static const String refreshCookiePath = '/api/auth/';

  /// `[PDF-Verified]` Default SimpleJWT access token lifetime (15 minutes).
  static const Duration accessTokenTtl = Duration(minutes: 15);

  /// `[PDF-Verified]` Default SimpleJWT rotating refresh token lifetime (14 days).
  static const Duration refreshTokenTtl = Duration(days: 14);

  /// `[Owner-Supplied Backend Reference — Direct Repo Inaccessible]`
  /// Signed playback stream ticket (`?st=`) lifetime (900 seconds / 15 minutes).
  /// Note: The PDF states "short-lived"; the exact 900s TTL is owner-supplied.
  static const Duration streamTicketTtl = Duration(seconds: 900);

  /// `[PDF-Verified]` Documented DRF rate limits (requests per minute).
  static const int anonRateLimitPerMinute = 240;
  static const int userRateLimitPerMinute = 600;
  static const int authRateLimitPerMinute = 20;
}

/// Canonical error codes returned in the backend's
/// `{"error": {"code": "...", "message": "...", "details": ...}}` envelope.
abstract final class ApiErrorCodes {
  static const String validationError = 'VALIDATION_ERROR';
  static const String invalidPassword = 'INVALID_PASSWORD';
  static const String qualityUnavailable = 'QUALITY_UNAVAILABLE';
  static const String providerBadRequest = 'PROVIDER_BAD_REQUEST';

  static const String unauthorized = 'UNAUTHORIZED';
  static const String invalidCredentials = 'INVALID_CREDENTIALS';
  static const String noRefreshToken = 'NO_REFRESH_TOKEN';
  static const String invalidToken = 'INVALID_TOKEN';

  static const String forbidden = 'FORBIDDEN';
  static const String forbiddenOrigin = 'FORBIDDEN_ORIGIN';
  static const String playbackNotPermitted = 'PLAYBACK_NOT_PERMITTED';
  static const String downloadNotPermitted = 'DOWNLOAD_NOT_PERMITTED';

  static const String notFound = 'NOT_FOUND';
  static const String providerNotFound = 'PROVIDER_NOT_FOUND';
  static const String lyricsNotFound = 'LYRICS_NOT_FOUND';

  static const String rateLimited = 'RATE_LIMITED';
  static const String providerRateLimited = 'PROVIDER_RATE_LIMITED';

  static const String providerUpstreamError = 'PROVIDER_UPSTREAM_ERROR';
  static const String streamUnavailable = 'STREAM_UNAVAILABLE';
  static const String downloadTransferFailed = 'DOWNLOAD_TRANSFER_FAILED';
}

/// Centralized Django REST API endpoint paths (`[PDF-Verified]`).
///
/// All path-based endpoints preserve the backend's trailing-slash requirement.
/// No forgot-password / password-reset endpoint exists in the backend spec.
abstract final class ApiEndpoints {
  static const String health = '/api/health/';

  static const String authRegister = '/api/auth/register/';
  static const String authLogin = '/api/auth/login/';
  static const String authTokenRefresh = '/api/auth/token/refresh/';
  static const String authLogout = '/api/auth/logout/';
  static const String authMe = '/api/auth/me/';
  static const String authChangePassword = '/api/auth/change-password/';
  static const String authPreferences = '/api/auth/preferences/';
  static const String authPreferencesReset = '/api/auth/preferences/reset/';
  static const String authSupportReport = '/api/auth/support/report/';

  static const String home = '/api/home/';
  static const String discoverBrowse = '/api/discover/browse/';
  static const String discoverTrending = '/api/discover/trending/';
  static const String discoverCharts = '/api/discover/charts/';

  static const String searchSuggestions = '/api/search/suggestions/';
  static const String searchSongs = '/api/search/songs/';
  static const String searchAlbums = '/api/search/albums/';
  static const String searchArtists = '/api/search/artists/';
  static const String searchPlaylists = '/api/search/playlists/';
  static String searchByType(String entityType) => '/api/search/$entityType/';

  static String songDetail(String providerSongId) =>
      '/api/songs/$providerSongId/';
  static String albumDetail(String providerAlbumId) =>
      '/api/albums/$providerAlbumId/';
  static String artistDetail(String providerArtistId) =>
      '/api/artists/$providerArtistId/';
  static String artistSongs(String providerArtistId) =>
      '/api/artists/$providerArtistId/songs/';
  static String providerPlaylistDetail(String providerPlaylistToken) =>
      '/api/provider-playlists/$providerPlaylistToken/';

  static String songLyrics(String providerSongId) =>
      '/api/songs/$providerSongId/lyrics/';
  static String songLyricsDownload(String providerSongId) =>
      '/api/songs/$providerSongId/lyrics/download/';

  static const String playbackResolve = '/api/playback/resolve/';
  static String playbackStream(String providerSongId) =>
      '/api/playback/stream/$providerSongId/';
  static const String playbackEvents = '/api/playback/events/';
  static const String playbackProgress = '/api/playback/progress/';

  static const String downloadsResolve = '/api/downloads/resolve/';
  static String downloadsDirect(String providerSongId) =>
      '/api/downloads/direct/$providerSongId/';
  static const String downloads = '/api/downloads/';
  static String downloadDetail(int downloadId) => '/api/downloads/$downloadId/';
  static String downloadStatus(int downloadId) =>
      '/api/downloads/$downloadId/status/';
  static String downloadFile(int downloadId) =>
      '/api/downloads/$downloadId/file/';
  static String downloadLyrics(int downloadId) =>
      '/api/downloads/$downloadId/lyrics/';

  static const String library = '/api/library/';
  static const String libraryFavorites = '/api/library/favorites/';
  static String libraryFavoriteItem(String itemId) =>
      '/api/library/favorites/$itemId/';
  static const String libraryAlbums = '/api/library/albums/';
  static String libraryAlbumItem(String itemId) =>
      '/api/library/albums/$itemId/';
  static const String libraryArtists = '/api/library/artists/';
  static String libraryArtistItem(String itemId) =>
      '/api/library/artists/$itemId/';
  static const String libraryProviderPlaylists =
      '/api/library/provider-playlists/';
  static String libraryProviderPlaylistItem(String itemId) =>
      '/api/library/provider-playlists/$itemId/';

  static const String playlists = '/api/playlists/';
  static String playlistDetail(int playlistId) => '/api/playlists/$playlistId/';
  static String playlistTracks(int playlistId) =>
      '/api/playlists/$playlistId/tracks/';
  static String playlistTracksReorder(int playlistId) =>
      '/api/playlists/$playlistId/tracks/reorder/';
  static String playlistTrackItem(int playlistId, int trackId) =>
      '/api/playlists/$playlistId/tracks/$trackId/';

  static const String history = '/api/history/';
  static const String historyRecentlyPlayed = '/api/history/recently-played/';

  static const String recommendations = '/api/recommendations/';
  static const String recommendationsMixes = '/api/recommendations/mixes/';
  static const String recommendationsFeedback =
      '/api/recommendations/feedback/';
  static String recommendationsSimilar(String providerSongId) =>
      '/api/recommendations/similar/$providerSongId/';

  static const String analyticsSummary = '/api/analytics/summary/';
}
