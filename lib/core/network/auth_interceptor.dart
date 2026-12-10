import 'package:boycott_subscription/core/constants/api_constants.dart';
import 'package:boycott_subscription/core/errors/app_failure_mapper.dart';
import 'package:boycott_subscription/core/network/api_request_options.dart';
import 'package:boycott_subscription/core/network/auth_refresh_coordinator.dart';
import 'package:boycott_subscription/core/storage/auth_session_storage.dart';
import 'package:dio/dio.dart';

/// Attaches the in-memory SimpleJWT access token to authenticated requests and
/// performs at-most-once single-flight refresh + replay on eligible 401s.
class AuthInterceptor extends Interceptor {
  AuthInterceptor({
    required Dio dio,
    required AccessTokenStore accessTokenStore,
    required AuthRefreshCoordinator refreshCoordinator,
    String refreshPath = ApiEndpoints.authTokenRefresh,
  }) : _dio = dio,
       _accessTokenStore = accessTokenStore,
       _refreshCoordinator = refreshCoordinator,
       _refreshPath = refreshPath;

  final Dio _dio;
  final AccessTokenStore _accessTokenStore;
  final AuthRefreshCoordinator _refreshCoordinator;
  final String _refreshPath;

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    if (options.requiresAuth && !_hasAuthorizationHeader(options.headers)) {
      final token = _accessTokenStore.readAccessToken();
      if (token != null && token.isNotEmpty) {
        options.headers['Authorization'] = 'Bearer $token';
      }
    }
    handler.next(options);
  }

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    if (!_isEligibleForRefresh(err)) {
      handler.next(err);
      return;
    }

    try {
      final sentAuth = err.requestOptions.headers['Authorization']?.toString();
      final currentToken = _accessTokenStore.readAccessToken();

      final String freshToken;
      if (currentToken != null &&
          currentToken.isNotEmpty &&
          sentAuth != null &&
          sentAuth != 'Bearer $currentToken' &&
          !_refreshCoordinator.isRefreshing) {
        // Another concurrent request already refreshed the access token.
        freshToken = currentToken;
      } else {
        freshToken = await _refreshCoordinator.refreshAccessToken(
          cancelToken: err.requestOptions.cancelToken,
        );
      }

      if (err.requestOptions.cancelToken?.isCancelled ?? false) {
        handler.next(
          DioException.requestCancelled(
            requestOptions: err.requestOptions,
            reason: err.requestOptions.cancelToken?.cancelError,
          ),
        );
        return;
      }

      final retryOptions = _buildRetryRequestOptions(
        err.requestOptions,
        freshToken,
      );
      final response = await _dio.fetch<dynamic>(retryOptions);
      handler.resolve(response);
    } on DioException catch (retryError) {
      handler.next(retryError);
    } catch (error, stackTrace) {
      final failure = AppFailureMapper.mapError(error, stackTrace);
      handler.next(
        DioException(
          requestOptions: err.requestOptions,
          response: err.response,
          type: DioExceptionType.unknown,
          error: failure,
          message: failure.message,
        ),
      );
    }
  }

  bool _isEligibleForRefresh(DioException err) {
    if (err.type == DioExceptionType.cancel) {
      return false;
    }
    if (err.requestOptions.cancelToken?.isCancelled ?? false) {
      return false;
    }
    if (err.response?.statusCode != 401) {
      return false;
    }
    if (!err.requestOptions.requiresAuth) {
      return false;
    }
    if (err.requestOptions.retryAttempted) {
      return false;
    }
    if (_isAuthBypassEndpoint(err.requestOptions.path)) {
      return false;
    }
    return true;
  }

  bool _isAuthBypassEndpoint(String rawPath) {
    final normalized = _normalizePath(rawPath);
    return normalized == _normalizePath(_refreshPath) ||
        normalized == _normalizePath(ApiEndpoints.authLogin) ||
        normalized == _normalizePath(ApiEndpoints.authRegister) ||
        normalized == _normalizePath(ApiEndpoints.authLogout);
  }

  static String _normalizePath(String path) {
    final uri = Uri.tryParse(path);
    final extracted = uri?.path ?? path;
    return extracted.endsWith('/') ? extracted : '$extracted/';
  }

  static bool _hasAuthorizationHeader(Map<String, dynamic> headers) {
    for (final key in headers.keys) {
      if (key.toLowerCase() == 'authorization') {
        final value = headers[key]?.toString().trim();
        return value != null && value.isNotEmpty;
      }
    }
    return false;
  }

  static RequestOptions _buildRetryRequestOptions(
    RequestOptions original,
    String freshToken,
  ) {
    final updatedHeaders = Map<String, dynamic>.from(original.headers)
      ..removeWhere((key, _) => key.toLowerCase() == 'authorization');
    updatedHeaders['Authorization'] = 'Bearer $freshToken';

    final updatedExtra = Map<String, dynamic>.from(original.extra)
      ..[ApiRequestExtra.retryAttempted] = true;

    return original.copyWith(headers: updatedHeaders, extra: updatedExtra);
  }
}
