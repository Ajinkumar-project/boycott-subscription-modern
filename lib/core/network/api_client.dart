import 'dart:convert';

import 'package:boycott_subscription/core/config/app_config.dart';
import 'package:boycott_subscription/core/constants/api_constants.dart';
import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/errors/app_failure_mapper.dart';
import 'package:boycott_subscription/core/network/api_request_options.dart';
import 'package:boycott_subscription/core/network/auth_interceptor.dart';
import 'package:boycott_subscription/core/network/auth_refresh_coordinator.dart';
import 'package:boycott_subscription/core/network/dio_adapter_factory.dart';
import 'package:boycott_subscription/core/network/models/api_response.dart';
import 'package:boycott_subscription/core/network/redacting_log_interceptor.dart';
import 'package:boycott_subscription/core/platform/platform_capabilities.dart';
import 'package:boycott_subscription/core/storage/auth_session_storage.dart';
import 'package:dio/dio.dart';

/// Centralized Dio API client for all Django REST backend requests.
///
/// Manages a single primary [Dio] instance paired with a dedicated
/// unintercepted refresh [Dio] instance so token refreshes never recurse.
class ApiClient {
  ApiClient({
    required this.config,
    required this.capabilities,
    required this.accessTokenStore,
    required this.credentialStorage,
    HttpClientAdapter? httpClientAdapter,
    HttpClientAdapter? refreshHttpClientAdapter,
    void Function(String message)? logPrinter,
    String refreshPath = ApiEndpoints.authTokenRefresh,
  }) : _dio = Dio(_createBaseOptions(config)),
       _refreshDio = Dio(_createBaseOptions(config)) {
    final primaryAdapter =
        httpClientAdapter ?? createPlatformHttpClientAdapter(capabilities);
    if (primaryAdapter != null) {
      _dio.httpClientAdapter = primaryAdapter;
    }

    final refreshAdapter =
        refreshHttpClientAdapter ??
        httpClientAdapter ??
        createPlatformHttpClientAdapter(capabilities);
    if (refreshAdapter != null) {
      _refreshDio.httpClientAdapter = refreshAdapter;
    }

    refreshCoordinator = AuthRefreshCoordinator(
      config: config,
      refreshDio: _refreshDio,
      accessTokenStore: accessTokenStore,
      credentialStorage: credentialStorage,
      refreshPath: refreshPath,
    );

    _dio.interceptors.add(
      AuthInterceptor(
        dio: _dio,
        accessTokenStore: accessTokenStore,
        refreshCoordinator: refreshCoordinator,
        refreshPath: refreshPath,
      ),
    );

    if (config.enableHttpLogging) {
      final logInterceptor = RedactingLogInterceptor(
        enabled: true,
        logPrinter: logPrinter,
      );
      _dio.interceptors.add(logInterceptor);
      _refreshDio.interceptors.add(logInterceptor);
    }
  }

  final AppConfig config;
  final PlatformCapabilities capabilities;
  final AccessTokenStore accessTokenStore;
  final AuthCredentialStorage credentialStorage;
  final Dio _dio;
  final Dio _refreshDio;

  late final AuthRefreshCoordinator refreshCoordinator;

  /// Resolves a backend relative path or URL against [AppConfig.apiBaseUrl].
  Uri resolveUrl(String pathOrUrl) => config.resolveUrl(pathOrUrl);

  Future<ApiResponse<T>> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    T Function(dynamic json)? decoder,
    bool requiresAuth = true,
    Map<String, dynamic>? headers,
    CancelToken? cancelToken,
    Options? options,
  }) {
    return _send<T>(
      method: 'GET',
      path: path,
      queryParameters: queryParameters,
      decoder: decoder,
      requiresAuth: requiresAuth,
      headers: headers,
      cancelToken: cancelToken,
      options: options,
    );
  }

  Future<ApiResponse<T>> post<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    T Function(dynamic json)? decoder,
    bool requiresAuth = true,
    Map<String, dynamic>? headers,
    CancelToken? cancelToken,
    Options? options,
  }) {
    return _send<T>(
      method: 'POST',
      path: path,
      data: data,
      queryParameters: queryParameters,
      decoder: decoder,
      requiresAuth: requiresAuth,
      headers: headers,
      cancelToken: cancelToken,
      options: options,
    );
  }

  Future<ApiResponse<T>> patch<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    T Function(dynamic json)? decoder,
    bool requiresAuth = true,
    Map<String, dynamic>? headers,
    CancelToken? cancelToken,
    Options? options,
  }) {
    return _send<T>(
      method: 'PATCH',
      path: path,
      data: data,
      queryParameters: queryParameters,
      decoder: decoder,
      requiresAuth: requiresAuth,
      headers: headers,
      cancelToken: cancelToken,
      options: options,
    );
  }

  Future<ApiResponse<T>> put<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    T Function(dynamic json)? decoder,
    bool requiresAuth = true,
    Map<String, dynamic>? headers,
    CancelToken? cancelToken,
    Options? options,
  }) {
    return _send<T>(
      method: 'PUT',
      path: path,
      data: data,
      queryParameters: queryParameters,
      decoder: decoder,
      requiresAuth: requiresAuth,
      headers: headers,
      cancelToken: cancelToken,
      options: options,
    );
  }

  Future<ApiResponse<T>> delete<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    T Function(dynamic json)? decoder,
    bool requiresAuth = true,
    Map<String, dynamic>? headers,
    CancelToken? cancelToken,
    Options? options,
  }) {
    return _send<T>(
      method: 'DELETE',
      path: path,
      data: data,
      queryParameters: queryParameters,
      decoder: decoder,
      requiresAuth: requiresAuth,
      headers: headers,
      cancelToken: cancelToken,
      options: options,
    );
  }

  /// Executes a raw request (useful when callers need direct [Response] access
  /// without automatic JSON decoding).
  Future<Response<T>> requestRaw<T>(
    String method,
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    bool requiresAuth = true,
    Map<String, dynamic>? headers,
    ResponseType responseType = ResponseType.json,
    CancelToken? cancelToken,
    ProgressCallback? onReceiveProgress,
    Options? options,
  }) async {
    try {
      final uri = config.buildApiUri(path);
      final effectiveOptions = _mergeOptions(
        options: options,
        method: method,
        requiresAuth: requiresAuth,
        headers: headers,
        responseType: responseType,
      );

      return await _dio.request<T>(
        uri.toString(),
        data: data,
        queryParameters: queryParameters,
        options: effectiveOptions,
        cancelToken: cancelToken,
        onReceiveProgress: onReceiveProgress,
      );
    } catch (error, stackTrace) {
      throw AppFailureMapper.mapError(error, stackTrace);
    }
  }

  /// Executes a raw request against a pre-resolved [uri] (such as a signed
  /// playback stream URL returned by `POST /api/playback/resolve/`) without
  /// rewriting path or query parameters.
  Future<Response<T>> requestRawUri<T>(
    String method,
    Uri uri, {
    dynamic data,
    bool requiresAuth = true,
    Map<String, dynamic>? headers,
    ResponseType responseType = ResponseType.json,
    CancelToken? cancelToken,
    ProgressCallback? onReceiveProgress,
    Options? options,
  }) async {
    try {
      final effectiveOptions = _mergeOptions(
        options: options,
        method: method,
        requiresAuth: requiresAuth,
        headers: headers,
        responseType: responseType,
      );

      return await _dio.requestUri<T>(
        uri,
        data: data,
        options: effectiveOptions,
        cancelToken: cancelToken,
        onReceiveProgress: onReceiveProgress,
      );
    } catch (error, stackTrace) {
      throw AppFailureMapper.mapError(error, stackTrace);
    }
  }

  Future<ApiResponse<T>> _send<T>({
    required String method,
    required String path,
    dynamic data,
    Map<String, dynamic>? queryParameters,
    T Function(dynamic json)? decoder,
    required bool requiresAuth,
    Map<String, dynamic>? headers,
    CancelToken? cancelToken,
    Options? options,
  }) async {
    try {
      final endpointUri = config.buildApiUri(path);
      final effectiveOptions = _mergeOptions(
        options: options,
        method: method,
        requiresAuth: requiresAuth,
        headers: headers,
      );

      final response = await _dio.request<dynamic>(
        endpointUri.toString(),
        data: data,
        queryParameters: queryParameters,
        options: effectiveOptions,
        cancelToken: cancelToken,
      );

      final normalizedBody = _normalizeResponseData(response.data);
      final T decodedData;
      try {
        decodedData = decoder != null
            ? decoder(normalizedBody)
            : normalizedBody as T;
      } on AppFailure {
        rethrow;
      } catch (parseError, parseTrace) {
        throw UnexpectedFailure(
          message: 'Failed to parse server response.',
          code: 'INVALID_RESPONSE_FORMAT',
          statusCode: response.statusCode,
          cause: parseError,
          stackTrace: parseTrace,
        );
      }

      return ApiResponse<T>(
        data: decodedData,
        statusCode: response.statusCode ?? 200,
        headers: response.headers.map,
      );
    } catch (error, stackTrace) {
      throw AppFailureMapper.mapError(error, stackTrace);
    }
  }

  Options _mergeOptions({
    Options? options,
    required String method,
    required bool requiresAuth,
    Map<String, dynamic>? headers,
    ResponseType? responseType,
  }) {
    final mergedHeaders = <String, dynamic>{...?options?.headers, ...?headers};
    final mergedExtra = <String, dynamic>{
      ...?options?.extra,
      ApiRequestExtra.requiresAuth:
          options?.extra?[ApiRequestExtra.requiresAuth] ?? requiresAuth,
      ApiRequestExtra.withCredentials:
          options?.extra?[ApiRequestExtra.withCredentials] ??
          capabilities.usesHttpOnlyBrowserRefreshCookie,
    };

    return (options ?? Options()).copyWith(
      method: method,
      headers: mergedHeaders.isEmpty ? null : mergedHeaders,
      responseType: responseType ?? options?.responseType,
      extra: mergedExtra,
    );
  }

  static dynamic _normalizeResponseData(dynamic data) {
    if (data is String) {
      final trimmed = data.trim();
      if (trimmed.isEmpty) {
        return const <String, dynamic>{};
      }
      try {
        return jsonDecode(trimmed);
      } on FormatException catch (e, st) {
        throw UnexpectedFailure(
          message: 'Received invalid JSON from server.',
          code: 'INVALID_RESPONSE_FORMAT',
          cause: e,
          stackTrace: st,
        );
      }
    }
    return data;
  }

  void close({bool force = false}) {
    _dio.close(force: force);
    _refreshDio.close(force: force);
  }

  static BaseOptions _createBaseOptions(AppConfig config) {
    return BaseOptions(
      baseUrl: config.apiBaseUrl.toString(),
      connectTimeout: config.connectTimeout,
      receiveTimeout: config.receiveTimeout,
      sendTimeout: config.sendTimeout,
      responseType: ResponseType.json,
      headers: const <String, dynamic>{
        'Accept': 'application/json',
        'Content-Type': 'application/json',
      },
    );
  }
}
