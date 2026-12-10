import 'package:dio/dio.dart';

/// Custom `RequestOptions.extra` keys used by the networking layer.
abstract final class ApiRequestExtra {
  static const String requiresAuth = 'boycott_requires_auth';
  static const String retryAttempted = 'boycott_retry_attempted';
  static const String withCredentials = 'withCredentials';
}

/// Builds [Options] configured with explicit authentication behavior and
/// optional Web `withCredentials` support.
Options apiRequestOptions({
  bool requiresAuth = true,
  bool withCredentials = true,
  Map<String, dynamic>? headers,
  ResponseType? responseType,
  Map<String, dynamic>? extra,
}) {
  return Options(
    headers: headers,
    responseType: responseType,
    extra: <String, dynamic>{
      ...?extra,
      ApiRequestExtra.requiresAuth: requiresAuth,
      ApiRequestExtra.withCredentials: withCredentials,
    },
  );
}

extension ApiRequestOptionsExtension on RequestOptions {
  bool get requiresAuth => extra[ApiRequestExtra.requiresAuth] != false;

  bool get retryAttempted => extra[ApiRequestExtra.retryAttempted] == true;
}
