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

/// Boundary for native secure secret persistence vs. Web `HttpOnly`
/// cookie delegation.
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

/// Web implementation of [AuthCredentialStorage] that delegates refresh state
/// strictly to the browser-managed `HttpOnly` `boycott_refresh` cookie and
/// never persists credentials in `localStorage` or `sessionStorage`.
class WebAuthCredentialStorage implements AuthCredentialStorage {
  const WebAuthCredentialStorage();

  @override
  AuthSessionMechanism get mechanism =>
      AuthSessionMechanism.webMemoryAndHttpOnlyCookie;

  @override
  bool get persistsClientRefreshCredentials => false;

  @override
  Future<void> writeRefreshCredential(String? value) async {}

  @override
  Future<String?> readRefreshCredential() async => null;

  @override
  Future<void> clearSession() async {}
}

/// In-memory [AuthCredentialStorage] suitable for isolated unit tests on native
/// flows without touching platform channels.
class InMemoryAuthCredentialStorage implements AuthCredentialStorage {
  InMemoryAuthCredentialStorage({
    this.mechanism = AuthSessionMechanism.nativeSecureAndCookieStore,
    this.persistsClientRefreshCredentials = true,
  });

  String? _refreshCredential;

  @override
  final AuthSessionMechanism mechanism;

  @override
  final bool persistsClientRefreshCredentials;

  @override
  Future<void> writeRefreshCredential(String? value) async {
    final normalized = value?.trim();
    _refreshCredential = (normalized == null || normalized.isEmpty)
        ? null
        : normalized;
  }

  @override
  Future<String?> readRefreshCredential() async => _refreshCredential;

  @override
  Future<void> clearSession() async {
    _refreshCredential = null;
  }
}
