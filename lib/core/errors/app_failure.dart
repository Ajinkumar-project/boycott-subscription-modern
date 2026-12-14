/// Shared application failure hierarchy distinguishing configuration,
/// network, auth, authorization, validation, rate-limit, server, and
/// unexpected error categories.
sealed class AppFailure implements Exception {
  const AppFailure({
    required this.message,
    this.code,
    this.statusCode,
    this.cause,
  });

  final String message;
  final String? code;
  final int? statusCode;
  final Object? cause;

  @override
  String toString() {
    final codePart = code != null ? ' [$code]' : '';
    final statusPart = statusCode != null ? ' (HTTP $statusCode)' : '';
    return '$runtimeType$codePart$statusPart: $message';
  }
}

/// Connectivity, DNS, TLS, or request timeout errors.
final class NetworkFailure extends AppFailure {
  const NetworkFailure({
    required super.message,
    super.code,
    super.statusCode,
    super.cause,
    this.isTimeout = false,
  });

  final bool isTimeout;
}

/// 401 authentication errors (missing/expired JWT, invalid credentials/refresh).
final class AuthenticationFailure extends AppFailure {
  const AuthenticationFailure({
    required super.message,
    super.code,
    super.statusCode,
    super.cause,
  });
}

/// 403 authorization errors (forbidden origin, disabled playback/downloads).
final class AuthorizationFailure extends AppFailure {
  const AuthorizationFailure({
    required super.message,
    super.code,
    super.statusCode,
    super.cause,
  });
}

/// 400 input/parameter validation errors with optional field-level details.
final class ValidationFailure extends AppFailure {
  const ValidationFailure({
    required super.message,
    super.code,
    super.statusCode,
    super.cause,
    this.details,
  });

  final Map<String, dynamic>? details;
}

/// 404 missing local or upstream catalog/lyrics resources.
final class NotFoundFailure extends AppFailure {
  const NotFoundFailure({
    required super.message,
    super.code,
    super.statusCode,
    super.cause,
  });
}

/// 429 DRF throttle or upstream provider rate-limit errors.
final class RateLimitFailure extends AppFailure {
  const RateLimitFailure({
    required super.message,
    super.code,
    super.statusCode,
    super.cause,
    this.retryAfter,
  });

  final Duration? retryAfter;
}

/// 5xx backend, upstream provider, stream, or transfer errors.
final class ServerFailure extends AppFailure {
  const ServerFailure({
    required super.message,
    super.code,
    super.statusCode,
    super.cause,
  });
}

/// Missing or invalid build-time/runtime configuration.
final class ConfigurationFailure extends AppFailure {
  const ConfigurationFailure({required super.message, super.code, super.cause});
}

/// Local filesystem or browser IndexedDB read/write/quota failures.
final class StorageFailure extends AppFailure {
  const StorageFailure({
    required super.message,
    super.code,
    super.cause,
    this.isInsufficientSpace = false,
  });

  final bool isInsufficientSpace;
}

/// Catch-all failure for unhandled exceptions.
final class UnexpectedFailure extends AppFailure {
  const UnexpectedFailure({
    required super.message,
    super.code,
    super.statusCode,
    super.cause,
    this.stackTrace,
  });

  final StackTrace? stackTrace;
}
