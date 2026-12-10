import 'dart:async';

import 'package:boycott_subscription/core/config/app_config.dart';
import 'package:boycott_subscription/core/constants/api_constants.dart';
import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/errors/app_failure_mapper.dart';
import 'package:boycott_subscription/core/network/api_request_options.dart';
import 'package:boycott_subscription/core/network/models/auth_models.dart';
import 'package:boycott_subscription/core/storage/auth_session_storage.dart';
import 'package:dio/dio.dart';

/// Coordinates single-flight SimpleJWT access-token refreshes across native
/// secure credential storage and Web `HttpOnly` cookie sessions.
class AuthRefreshCoordinator {
  AuthRefreshCoordinator({
    required AppConfig config,
    required Dio refreshDio,
    required AccessTokenStore accessTokenStore,
    required AuthCredentialStorage credentialStorage,
    String refreshPath = ApiEndpoints.authTokenRefresh,
  }) : _config = config,
       _refreshDio = refreshDio,
       _accessTokenStore = accessTokenStore,
       _credentialStorage = credentialStorage,
       _refreshPath = refreshPath;

  final AppConfig _config;
  final Dio _refreshDio;
  final AccessTokenStore _accessTokenStore;
  final AuthCredentialStorage _credentialStorage;
  final String _refreshPath;

  Future<String>? _inFlightRefresh;

  bool get isRefreshing => _inFlightRefresh != null;

  /// Refreshes the access token using a single-flight lock so concurrent 401
  /// responses share one `/api/auth/token/refresh/` request.
  Future<String> refreshAccessToken({CancelToken? cancelToken}) {
    final existing = _inFlightRefresh;
    if (existing != null) {
      return existing;
    }

    late final Future<String> future;
    future = () async {
      try {
        return await _performRefresh(cancelToken: cancelToken);
      } finally {
        if (identical(_inFlightRefresh, future)) {
          _inFlightRefresh = null;
        }
      }
    }();
    _inFlightRefresh = future;
    return future;
  }

  /// Clears in-memory access token and (on native) persisted refresh credentials.
  Future<void> clearLocalSession() async {
    _accessTokenStore.clear();
    await _credentialStorage.clearSession();
  }

  /// Persists session credentials returned from login/register/refresh responses.
  Future<void> persistSessionFromResponse(
    AuthTokens tokens,
    Headers headers,
  ) async {
    _accessTokenStore.writeAccessToken(tokens.accessToken);
    if (_credentialStorage.persistsClientRefreshCredentials) {
      final refreshValue =
          tokens.refreshToken ?? extractRefreshCookieValue(headers);
      if (refreshValue != null && refreshValue.isNotEmpty) {
        await _credentialStorage.writeRefreshCredential(refreshValue);
      }
    }
  }

  /// Extracts `boycott_refresh` value from HTTP `Set-Cookie` headers for native
  /// clients when the backend rotates tokens via cookie headers.
  static String? extractRefreshCookieValue(Headers headers) {
    final setCookies = headers['set-cookie'];
    if (setCookies == null || setCookies.isEmpty) {
      return null;
    }

    const prefix = '${ApiConstants.refreshCookieName}=';
    for (final rawHeader in setCookies) {
      final parts = rawHeader.split(';');
      if (parts.isEmpty) continue;
      final cookiePair = parts.first.trim();
      if (cookiePair.startsWith(prefix)) {
        final value = cookiePair.substring(prefix.length).trim();
        if (value.isNotEmpty) {
          return value;
        }
      }
    }
    return null;
  }

  Future<String> _performRefresh({CancelToken? cancelToken}) async {
    try {
      final refreshUri = _config.buildApiUri(_refreshPath);
      final isNativeStorage =
          _credentialStorage.persistsClientRefreshCredentials;

      Map<String, dynamic>? body;
      if (isNativeStorage) {
        final storedRefresh = await _credentialStorage.readRefreshCredential();
        if (storedRefresh == null || storedRefresh.isEmpty) {
          _accessTokenStore.clear();
          throw const AuthenticationFailure(
            message: 'No refresh token is available for this session.',
            code: ApiErrorCodes.noRefreshToken,
            statusCode: 401,
          );
        }
        body = <String, dynamic>{'refresh': storedRefresh};
      }

      final response = await _refreshDio.post<dynamic>(
        refreshUri.toString(),
        data: body,
        cancelToken: cancelToken,
        options: apiRequestOptions(
          requiresAuth: false,
          withCredentials: !isNativeStorage,
        ),
      );

      final rawData = response.data;
      if (rawData is! Map) {
        throw const UnexpectedFailure(
          message: 'Refresh endpoint returned an unexpected response format.',
          code: 'INVALID_RESPONSE_FORMAT',
        );
      }

      final tokens = AuthTokens.fromJson(Map<String, dynamic>.from(rawData));
      await persistSessionFromResponse(tokens, response.headers);
      return tokens.accessToken;
    } catch (error, stackTrace) {
      final failure = AppFailureMapper.mapError(error, stackTrace);
      if (failure is AuthenticationFailure) {
        await clearLocalSession();
      } else if (failure is AuthorizationFailure) {
        _accessTokenStore.clear();
      }
      throw failure;
    }
  }
}
