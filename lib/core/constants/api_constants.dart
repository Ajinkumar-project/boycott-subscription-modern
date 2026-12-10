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
}
