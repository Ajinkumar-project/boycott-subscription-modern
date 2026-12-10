import 'package:boycott_subscription/core/network/network_log_sanitizer.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

/// Debug-safe HTTP logger that redacts credentials, cookies, tokens,
/// passwords, and signed stream URLs before writing output.
class RedactingLogInterceptor extends Interceptor {
  RedactingLogInterceptor({
    required this.enabled,
    void Function(String message)? logPrinter,
  }) : _logPrinter = logPrinter ?? debugPrint;

  final bool enabled;
  final void Function(String message) _logPrinter;

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    if (enabled) {
      final uri = NetworkLogSanitizer.sanitizeUri(options.uri);
      final headers = NetworkLogSanitizer.sanitizeHeaders(options.headers);
      final body = NetworkLogSanitizer.sanitizePayload(options.data);
      _logPrinter('--> ${options.method} $uri headers=$headers body=$body');
    }
    handler.next(options);
  }

  @override
  void onResponse(
    Response<dynamic> response,
    ResponseInterceptorHandler handler,
  ) {
    if (enabled) {
      final uri = NetworkLogSanitizer.sanitizeUri(response.requestOptions.uri);
      final body = NetworkLogSanitizer.sanitizePayload(response.data);
      _logPrinter('<-- ${response.statusCode} $uri body=$body');
    }
    handler.next(response);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    if (enabled) {
      final uri = NetworkLogSanitizer.sanitizeUri(err.requestOptions.uri);
      final body = NetworkLogSanitizer.sanitizePayload(err.response?.data);
      _logPrinter(
        '<-- ERROR ${err.response?.statusCode ?? err.type.name} $uri body=$body',
      );
    }
    handler.next(err);
  }
}
