import 'package:boycott_subscription/core/constants/api_constants.dart';
import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/network/api_client.dart';
import 'package:boycott_subscription/core/network/models/auth_models.dart';
import 'package:dio/dio.dart';

/// Backend authentication and profile networking service implementing the
/// documented `/api/auth/` contract without UI coupling.
class AuthApiService {
  AuthApiService({required ApiClient apiClient}) : _apiClient = apiClient;

  final ApiClient _apiClient;

  /// Registers a new account (`POST /api/auth/register/`), stores the in-memory
  /// access JWT, and persists native refresh credentials if present.
  Future<AuthSessionResponse> register({
    required String email,
    required String password,
    required String confirmPassword,
    String? displayName,
    CancelToken? cancelToken,
  }) async {
    final payload = <String, dynamic>{
      'email': email.trim(),
      'password': password,
      'confirm_password': confirmPassword,
    };
    final trimmedName = displayName?.trim();
    if (trimmedName != null && trimmedName.isNotEmpty) {
      payload['display_name'] = trimmedName;
    }

    final response = await _apiClient.post<AuthSessionResponse>(
      ApiEndpoints.authRegister,
      data: payload,
      requiresAuth: false,
      cancelToken: cancelToken,
      decoder: (json) => AuthSessionResponse.fromJson(_requireMap(json)),
    );

    await _apiClient.refreshCoordinator.persistSessionFromResponse(
      response.data.tokens,
      Headers.fromMap(response.headers),
    );
    return response.data;
  }

  /// Authenticates with email and password (`POST /api/auth/login/`), stores
  /// the in-memory access JWT, and persists native refresh credentials.
  Future<AuthSessionResponse> login({
    required String email,
    required String password,
    CancelToken? cancelToken,
  }) async {
    final response = await _apiClient.post<AuthSessionResponse>(
      ApiEndpoints.authLogin,
      data: <String, dynamic>{'email': email.trim(), 'password': password},
      requiresAuth: false,
      cancelToken: cancelToken,
      decoder: (json) => AuthSessionResponse.fromJson(_requireMap(json)),
    );

    await _apiClient.refreshCoordinator.persistSessionFromResponse(
      response.data.tokens,
      Headers.fromMap(response.headers),
    );
    return response.data;
  }

  /// Refreshes the active access token (`POST /api/auth/token/refresh/`).
  ///
  /// Useful both for explicit refresh calls and Web reload session hydration
  /// via the browser's `HttpOnly` `boycott_refresh` cookie.
  Future<String> refreshToken({CancelToken? cancelToken}) {
    return _apiClient.refreshCoordinator.refreshAccessToken(
      cancelToken: cancelToken,
    );
  }

  /// Attempts to restore an in-memory access token on startup or browser reload.
  Future<bool> hydrateSession({CancelToken? cancelToken}) async {
    try {
      await refreshToken(cancelToken: cancelToken);
      return true;
    } on AuthenticationFailure {
      return false;
    }
  }

  /// Blacklists the active refresh token (`POST /api/auth/logout/`) and clears
  /// in-memory and native secure session state.
  Future<void> logout({CancelToken? cancelToken}) async {
    final isNative =
        _apiClient.credentialStorage.persistsClientRefreshCredentials;

    Map<String, dynamic>? body;
    if (isNative) {
      final storedRefresh = await _apiClient.credentialStorage
          .readRefreshCredential();
      if (storedRefresh != null && storedRefresh.isNotEmpty) {
        body = <String, dynamic>{'refresh': storedRefresh};
      }
    }

    try {
      await _apiClient.post<Map<String, dynamic>>(
        ApiEndpoints.authLogout,
        data: body,
        requiresAuth: false,
        cancelToken: cancelToken,
        decoder: _requireMap,
      );
    } finally {
      await _apiClient.refreshCoordinator.clearLocalSession();
    }
  }

  /// Fetches the authenticated user's profile (`GET /api/auth/me/`).
  Future<UserProfile> getMe({CancelToken? cancelToken}) async {
    final response = await _apiClient.get<UserProfile>(
      ApiEndpoints.authMe,
      cancelToken: cancelToken,
      decoder: (json) => UserProfile.fromJson(_requireMap(json)),
    );
    return response.data;
  }

  /// Updates the authenticated user's profile (`PATCH /api/auth/me/`).
  Future<UserProfile> updateMe({
    String? email,
    String? displayName,
    String? avatarUrl,
    CancelToken? cancelToken,
  }) async {
    final payload = <String, dynamic>{};
    if (email != null) {
      payload['email'] = email.trim();
    }
    if (displayName != null) {
      payload['display_name'] = displayName.trim();
    }
    if (avatarUrl != null) {
      payload['avatar_url'] = avatarUrl.trim();
    }

    final response = await _apiClient.patch<UserProfile>(
      ApiEndpoints.authMe,
      data: payload,
      cancelToken: cancelToken,
      decoder: (json) => UserProfile.fromJson(_requireMap(json)),
    );
    return response.data;
  }

  /// Changes the authenticated user's password (`POST /api/auth/change-password/`).
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
    CancelToken? cancelToken,
  }) async {
    await _apiClient.post<Map<String, dynamic>>(
      ApiEndpoints.authChangePassword,
      data: <String, dynamic>{
        'current_password': currentPassword,
        'new_password': newPassword,
      },
      cancelToken: cancelToken,
      decoder: _requireMap,
    );
  }

  static Map<String, dynamic> _requireMap(dynamic json) {
    if (json is Map<String, dynamic>) {
      return json;
    }
    if (json is Map) {
      return Map<String, dynamic>.from(json);
    }
    throw const UnexpectedFailure(
      message: 'Expected JSON object response from authentication endpoint.',
      code: 'INVALID_RESPONSE_FORMAT',
    );
  }
}
