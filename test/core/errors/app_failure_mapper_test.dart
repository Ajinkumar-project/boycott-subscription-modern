import 'dart:io';

import 'package:boycott_subscription/core/constants/api_constants.dart';
import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/errors/app_failure_mapper.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final requestOptions = RequestOptions(path: '/api/auth/login/');

  group('AppFailureMapper.fromDioException', () {
    test('maps timeout and connectivity errors to NetworkFailure', () {
      final timeoutError = DioException(
        requestOptions: requestOptions,
        type: DioExceptionType.connectionTimeout,
      );
      final receiveTimeout = DioException(
        requestOptions: requestOptions,
        type: DioExceptionType.receiveTimeout,
      );
      final connectionError = DioException(
        requestOptions: requestOptions,
        type: DioExceptionType.connectionError,
      );
      final dnsSocketError = DioException(
        requestOptions: requestOptions,
        type: DioExceptionType.unknown,
        error: const SocketException('Failed host lookup'),
      );

      final mappedTimeout = AppFailureMapper.fromDioException(timeoutError);
      final mappedReceive = AppFailureMapper.fromDioException(receiveTimeout);
      final mappedConn = AppFailureMapper.fromDioException(connectionError);
      final mappedDns = AppFailureMapper.fromDioException(dnsSocketError);

      expect(
        mappedTimeout,
        isA<NetworkFailure>().having((e) => e.isTimeout, 'isTimeout', isTrue),
      );
      expect(
        mappedReceive,
        isA<NetworkFailure>().having((e) => e.isTimeout, 'isTimeout', isTrue),
      );
      expect(
        mappedConn,
        isA<NetworkFailure>().having((e) => e.isTimeout, 'isTimeout', isFalse),
      );
      expect(
        mappedDns,
        isA<NetworkFailure>().having((e) => e.isTimeout, 'isTimeout', isFalse),
      );
    });

    test('maps 400 backend envelope to ValidationFailure with details', () {
      final error = DioException(
        requestOptions: requestOptions,
        type: DioExceptionType.badResponse,
        response: Response<dynamic>(
          requestOptions: requestOptions,
          statusCode: 400,
          data: {
            'error': {
              'code': ApiErrorCodes.validationError,
              'message': 'Invalid email format.',
              'details': {
                'email': ['Enter a valid email address.'],
              },
            },
          },
        ),
      );

      final failure = AppFailureMapper.fromDioException(error);

      expect(failure, isA<ValidationFailure>());
      final validation = failure as ValidationFailure;
      expect(validation.code, ApiErrorCodes.validationError);
      expect(validation.message, 'Invalid email format.');
      expect(validation.details, isNotNull);
    });

    test('maps 401 and 403 backend error envelopes cleanly', () {
      final unauth = AppFailureMapper.fromHttpResponse(
        statusCode: 401,
        data: {
          'error': {
            'code': ApiErrorCodes.invalidCredentials,
            'message': 'Bad credentials.',
          },
        },
      );
      final forbidden = AppFailureMapper.fromHttpResponse(
        statusCode: 403,
        data: {
          'error': {
            'code': ApiErrorCodes.forbiddenOrigin,
            'message': 'Origin is not trusted.',
          },
        },
      );

      expect(
        unauth,
        isA<AuthenticationFailure>().having(
          (e) => e.code,
          'code',
          ApiErrorCodes.invalidCredentials,
        ),
      );
      expect(
        forbidden,
        isA<AuthorizationFailure>().having(
          (e) => e.code,
          'code',
          ApiErrorCodes.forbiddenOrigin,
        ),
      );
    });

    test('maps 404, 429 with Retry-After, and 500/502 server errors', () {
      final notFound = AppFailureMapper.fromHttpResponse(
        statusCode: 404,
        data: {
          'error': {
            'code': ApiErrorCodes.lyricsNotFound,
            'message': 'No lyrics',
          },
        },
      );
      final rateLimit = AppFailureMapper.fromHttpResponse(
        statusCode: 429,
        headers: Headers.fromMap({
          'retry-after': ['45'],
        }),
        data: {
          'error': {'code': ApiErrorCodes.rateLimited, 'message': 'Slow down'},
        },
      );
      final serverErr = AppFailureMapper.fromHttpResponse(
        statusCode: 502,
        data: {
          'error': {
            'code': ApiErrorCodes.downloadTransferFailed,
            'message': 'Transfer failed.',
          },
        },
      );
      final internalErr = AppFailureMapper.fromHttpResponse(statusCode: 500);

      expect(notFound, isA<NotFoundFailure>());
      expect(
        rateLimit,
        isA<RateLimitFailure>().having(
          (e) => e.retryAfter,
          'retryAfter',
          const Duration(seconds: 45),
        ),
      );
      expect(serverErr, isA<ServerFailure>());
      expect(internalErr, isA<ServerFailure>());
    });

    test(
      'maps FormatException to INVALID_RESPONSE_FORMAT UnexpectedFailure',
      () {
        final failure = AppFailureMapper.mapError(const FormatException('bad'));
        expect(
          failure,
          isA<UnexpectedFailure>().having(
            (e) => e.code,
            'code',
            'INVALID_RESPONSE_FORMAT',
          ),
        );
      },
    );
  });
}
