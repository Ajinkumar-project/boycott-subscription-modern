import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/errors/app_failure_mapper.dart';
import 'package:dio/dio.dart';

/// Typed representation of the backend error envelope
/// `{"error": {"code": "...", "message": "...", "details": ...}}`.
class ApiErrorResponse {
  const ApiErrorResponse({
    this.code,
    this.message,
    this.details,
    this.statusCode,
    this.retryAfter,
    this.rawData,
  });

  final String? code;
  final String? message;
  final Map<String, dynamic>? details;
  final int? statusCode;
  final Duration? retryAfter;
  final dynamic rawData;

  factory ApiErrorResponse.fromHttp({
    int? statusCode,
    dynamic data,
    Headers? headers,
  }) {
    final failure = AppFailureMapper.fromHttpResponse(
      statusCode: statusCode,
      data: data,
      headers: headers,
    );

    return ApiErrorResponse(
      code: failure.code,
      message: failure.message,
      details: failure is ValidationFailure ? failure.details : null,
      statusCode: failure.statusCode ?? statusCode,
      retryAfter: failure is RateLimitFailure ? failure.retryAfter : null,
      rawData: data,
    );
  }

  factory ApiErrorResponse.fromDioResponse(Response<dynamic> response) {
    return ApiErrorResponse.fromHttp(
      statusCode: response.statusCode,
      data: response.data,
      headers: response.headers,
    );
  }

  AppFailure toAppFailure({Object? cause}) {
    return AppFailureMapper.fromHttpResponse(
      statusCode: statusCode,
      data: rawData,
      headers: retryAfter != null
          ? Headers.fromMap({
              'retry-after': [retryAfter!.inSeconds.toString()],
            })
          : null,
      cause: cause,
    );
  }
}
