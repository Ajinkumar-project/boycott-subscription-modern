import 'dart:convert';

import 'package:boycott_subscription/core/constants/api_constants.dart';
import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/errors/network_error_classifier.dart';
import 'package:dio/dio.dart';

/// Maps raw exceptions, [DioException]s, and Django REST error payloads
/// (`{"error": {"code": "...", "message": "...", "details": ...}}`)
/// into typed [AppFailure] instances.
abstract final class AppFailureMapper {
  /// Converts any thrown [error] into an [AppFailure].
  static AppFailure mapError(Object error, [StackTrace? stackTrace]) {
    if (error is AppFailure) {
      return error;
    }
    if (error is DioException) {
      return fromDioException(error);
    }
    if (error is FormatException) {
      return UnexpectedFailure(
        message: 'Received an invalid or malformed response from the server.',
        code: 'INVALID_RESPONSE_FORMAT',
        cause: error,
        stackTrace: stackTrace,
      );
    }
    if (isNativeNetworkTransportError(error)) {
      return NetworkFailure(
        message: 'Unable to establish a network connection.',
        code: 'NETWORK_CONNECTION_ERROR',
        cause: error,
      );
    }
    return UnexpectedFailure(
      message: 'An unexpected error occurred.',
      cause: error,
      stackTrace: stackTrace,
    );
  }

  /// Maps a [DioException] to a category-specific [AppFailure].
  static AppFailure fromDioException(DioException error) {
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return NetworkFailure(
          message: 'The network request timed out.',
          code: 'NETWORK_TIMEOUT',
          isTimeout: true,
          cause: error,
        );
      case DioExceptionType.connectionError:
      case DioExceptionType.badCertificate:
        return NetworkFailure(
          message: 'Unable to establish a network connection.',
          code: 'NETWORK_CONNECTION_ERROR',
          cause: error,
        );
      case DioExceptionType.badResponse:
        return fromHttpResponse(
          statusCode: error.response?.statusCode,
          data: error.response?.data,
          headers: error.response?.headers,
          cause: error,
        );
      case DioExceptionType.cancel:
        return UnexpectedFailure(
          message: 'The request was cancelled.',
          code: 'REQUEST_CANCELLED',
          cause: error,
        );
      case DioExceptionType.unknown:
        final nested = error.error;
        if (nested is AppFailure) {
          return nested;
        }
        if (nested is FormatException) {
          return UnexpectedFailure(
            message:
                'Received an invalid or malformed response from the server.',
            code: 'INVALID_RESPONSE_FORMAT',
            cause: error,
          );
        }
        if (isNativeNetworkTransportError(nested)) {
          return NetworkFailure(
            message: 'Unable to establish a network connection.',
            code: 'NETWORK_CONNECTION_ERROR',
            cause: error,
          );
        }
        return UnexpectedFailure(
          message: error.message ?? 'An unexpected network error occurred.',
          cause: error,
        );
    }
  }

  /// Maps an HTTP status code and optional JSON error body into an [AppFailure].
  static AppFailure fromHttpResponse({
    int? statusCode,
    dynamic data,
    Headers? headers,
    Object? cause,
  }) {
    final parsed = _extractBackendEnvelope(data);
    final code = parsed.code;
    final message = parsed.message;
    final details = parsed.details;
    final retryAfter = _parseRetryAfter(headers);

    if (statusCode == 400) {
      return ValidationFailure(
        message: message ?? 'Request validation failed (HTTP 400).',
        code: code ?? ApiErrorCodes.validationError,
        statusCode: statusCode,
        details: details,
        cause: cause,
      );
    }

    if (statusCode == 401) {
      return AuthenticationFailure(
        message: message ?? 'Authentication is required or has expired.',
        code: code ?? ApiErrorCodes.unauthorized,
        statusCode: statusCode,
        cause: cause,
      );
    }

    if (statusCode == 403) {
      return AuthorizationFailure(
        message: message ?? 'You do not have permission for this operation.',
        code: code ?? ApiErrorCodes.forbidden,
        statusCode: statusCode,
        cause: cause,
      );
    }

    if (statusCode == 404) {
      return NotFoundFailure(
        message: message ?? 'The requested resource was not found.',
        code: code ?? ApiErrorCodes.notFound,
        statusCode: statusCode,
        cause: cause,
      );
    }

    if (statusCode == 429) {
      return RateLimitFailure(
        message: message ?? 'Rate limit exceeded. Please try again later.',
        code: code ?? ApiErrorCodes.rateLimited,
        statusCode: statusCode,
        retryAfter: retryAfter,
        cause: cause,
      );
    }

    if (statusCode != null && statusCode >= 500 && statusCode < 600) {
      return ServerFailure(
        message:
            message ?? 'The server encountered an error (HTTP $statusCode).',
        code: code ?? ApiErrorCodes.providerUpstreamError,
        statusCode: statusCode,
        cause: cause,
      );
    }

    return UnexpectedFailure(
      message:
          message ??
          (statusCode != null
              ? 'Unexpected HTTP response ($statusCode).'
              : 'Unexpected response received.'),
      code: code,
      statusCode: statusCode,
      cause: cause,
    );
  }

  static ({String? code, String? message, Map<String, dynamic>? details})
  _extractBackendEnvelope(dynamic data) {
    dynamic normalized = data;
    if (normalized is List<int>) {
      try {
        normalized = utf8.decode(normalized, allowMalformed: true);
      } catch (_) {
        return (code: null, message: null, details: null);
      }
    }
    if (normalized is String) {
      final trimmed = normalized.trim();
      if (trimmed.startsWith('{')) {
        try {
          normalized = jsonDecode(trimmed);
        } catch (_) {
          return (code: null, message: null, details: null);
        }
      }
    }
    if (normalized is! Map) {
      return (code: null, message: null, details: null);
    }

    final map = Map<String, dynamic>.from(normalized);
    final errorObj = map['error'];
    if (errorObj is Map) {
      final errMap = Map<String, dynamic>.from(errorObj);
      final rawDetails = errMap['details'];
      return (
        code: errMap['code']?.toString(),
        message: _nonEmpty(errMap['message']?.toString()),
        details: rawDetails is Map
            ? Map<String, dynamic>.from(rawDetails)
            : null,
      );
    }

    // Fallback for standard DRF detail payloads (e.g., {"detail": "..."}).
    return (
      code: map['code']?.toString(),
      message:
          _nonEmpty(map['message']?.toString()) ??
          _nonEmpty(map['detail']?.toString()),
      details: null,
    );
  }

  static Duration? _parseRetryAfter(Headers? headers) {
    final raw = headers?.value('retry-after')?.trim();
    if (raw == null || raw.isEmpty) {
      return null;
    }
    final seconds = int.tryParse(raw);
    if (seconds == null || seconds < 0) {
      return null;
    }
    return Duration(seconds: seconds);
  }

  static String? _nonEmpty(String? value) {
    if (value == null) return null;
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }
}
