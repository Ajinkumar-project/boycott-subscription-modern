/// Strategy used to maintain user authentication sessions across targets.
enum AuthSessionMechanism {
  /// Mobile and desktop targets: in-memory access JWT paired with secure
  /// native persistence (OS keychain/keystore + encrypted cookie store).
  nativeSecureAndCookieStore,

  /// Web target: in-memory access JWT paired with the browser-managed
  /// `HttpOnly` `boycott_refresh` cookie (`withCredentials: true`).
  ///
  /// Web clients must NEVER store refresh tokens or access secrets in
  /// `localStorage`, `sessionStorage`, or `SharedPreferences`.
  webMemoryAndHttpOnlyCookie,
}

/// Boundary for storing the short-lived SimpleJWT access token in memory.
///
/// Shared safely across all 6 platforms (Android, iOS, Web, Windows, macOS, Linux).
abstract interface class AccessTokenStore {
  String? readAccessToken();
  void writeAccessToken(String? token);
  void clear();
}

/// Default in-memory implementation of [AccessTokenStore].
class InMemoryAccessTokenStore implements AccessTokenStore {
  String? _accessToken;

  @override
  String? readAccessToken() => _accessToken;

  @override
  void writeAccessToken(String? token) {
    final normalized = token?.trim();
    _accessToken = (normalized == null || normalized.isEmpty)
        ? null
        : normalized;
  }

  @override
  void clear() {
    _accessToken = null;
  }
}

/// Boundary for native secure secret/cookie persistence vs. Web `HttpOnly`
/// cookie delegation.
///
/// Concrete native secure-storage and cookie-jar implementations will be wired
/// in a later phase after platform dependency compatibility is finalized.
abstract interface class AuthCredentialStorage {
  AuthSessionMechanism get mechanism;

  /// Whether this storage expects the client to persist refresh credentials
  /// locally (`true` on native targets, `false` on Web where the browser
  /// owns the `HttpOnly` cookie).
  bool get persistsClientRefreshCredentials;

  Future<void> writeRefreshCredential(String? value);
  Future<String?> readRefreshCredential();
  Future<void> clearSession();
}
