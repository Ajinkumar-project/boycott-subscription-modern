import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:boycott_subscription/core/config/app_config.dart';
import 'package:boycott_subscription/core/constants/api_constants.dart';
import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/network/api_client.dart';
import 'package:boycott_subscription/core/network/models/api_error_response.dart';
import 'package:boycott_subscription/core/network/models/api_response.dart';
import 'package:boycott_subscription/core/network/network_log_sanitizer.dart';
import 'package:boycott_subscription/core/platform/platform_capabilities.dart';
import 'package:boycott_subscription/core/storage/auth_session_storage.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

typedef MockHandler =
    Future<ResponseBody> Function(
      RequestOptions options,
      Stream<Uint8List>? requestStream,
      Future<void>? cancelFuture,
    );

class _MockDioAdapter implements HttpClientAdapter {
  _MockDioAdapter(this._handler);

  final MockHandler _handler;
  final List<RequestOptions> recordedRequests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    recordedRequests.add(options);
    return _handler(options, requestStream, cancelFuture);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonResponse(
  Object body, {
  int statusCode = 200,
  Map<String, List<String>>? headers,
}) {
  return ResponseBody.fromString(
    jsonEncode(body),
    statusCode,
    headers: <String, List<String>>{
      Headers.contentTypeHeader: <String>[Headers.jsonContentType],
      ...?headers,
    },
  );
}

void main() {
  late AppConfig devConfig;
  late PlatformCapabilities nativeCaps;
  late PlatformCapabilities webCaps;

  setUp(() {
    devConfig = AppConfig.validated(
      environmentRaw: 'development',
      apiBaseUrlRaw: 'https://api.boycottsub.example',
      enableHttpLogging: true,
    );
    nativeCaps = PlatformCapabilities.forPlatform(AppTargetPlatform.android);
    webCaps = PlatformCapabilities.forPlatform(AppTargetPlatform.web);
  });

  group('ApiClient requests, headers, and error mapping', () {
    test('attaches standard headers, Bearer token, and parses JSON', () async {
      final tokenStore = InMemoryAccessTokenStore()
        ..writeAccessToken('access-123');
      final adapter = _MockDioAdapter((options, _, _) async {
        expect(options.baseUrl, 'https://api.boycottsub.example');
        expect(options.path, 'https://api.boycottsub.example/api/auth/me/');
        expect(options.headers['Accept'], 'application/json');
        expect(options.headers['Content-Type'], 'application/json');
        expect(options.headers['Authorization'], 'Bearer access-123');
        expect(options.headers['X-Client-Platform'], 'flutter');
        return _jsonResponse(<String, dynamic>{
          'user': <String, dynamic>{'id': 12, 'email': 'fan@example.com'},
        });
      });

      final client = ApiClient(
        config: devConfig,
        capabilities: nativeCaps,
        accessTokenStore: tokenStore,
        credentialStorage: InMemoryAuthCredentialStorage(),
        httpClientAdapter: adapter,
      );

      final response = await client.get<Map<String, dynamic>>(
        ApiEndpoints.authMe,
        headers: const <String, dynamic>{'X-Client-Platform': 'flutter'},
        decoder: (json) => Map<String, dynamic>.from(json as Map),
      );

      expect(response.statusCode, 200);
      expect(response.data['user']['id'], 12);
      client.close();
    });

    test('parses PaginatedResponse with flexible result keys', () {
      final searchPage = PaginatedResponse<String>.fromJson(<String, dynamic>{
        'query': 'arijit',
        'page': 1,
        'page_size': 20,
        'total': 45,
        'results': <Map<String, dynamic>>[
          <String, dynamic>{'title': 'Song A'},
          <String, dynamic>{'title': 'Song B'},
        ],
      }, (item) => item['title'] as String);

      expect(searchPage.query, 'arijit');
      expect(searchPage.page, 1);
      expect(searchPage.pageSize, 20);
      expect(searchPage.total, 45);
      expect(searchPage.hasMore, isTrue);
      expect(searchPage.items, <String>['Song A', 'Song B']);

      final artistPage = PaginatedResponse<String>.fromJson(
        <String, dynamic>{
          'artist_id': '456323',
          'page': 0,
          'total': 2,
          'songs': <Map<String, dynamic>>[
            <String, dynamic>{'title': 'Track 1'},
            <String, dynamic>{'title': 'Track 2'},
          ],
        },
        (item) => item['title'] as String,
        itemsKey: 'songs',
        oneIndexedPage: false,
      );

      expect(artistPage.page, 1);
      expect(artistPage.hasMore, isFalse);
      expect(artistPage.rawMetadata['artist_id'], '456323');
    });

    test(
      'maps Django error codes, invalid JSON, and connection timeouts',
      () async {
        var mode = 'django_429';
        final adapter = _MockDioAdapter((options, _, _) async {
          switch (mode) {
            case 'django_429':
              return _jsonResponse(
                <String, dynamic>{
                  'error': <String, dynamic>{
                    'code': ApiErrorCodes.rateLimited,
                    'message': 'Too many requests.',
                  },
                },
                statusCode: 429,
                headers: const <String, List<String>>{
                  'retry-after': <String>['30'],
                },
              );
            case 'bad_json':
              return ResponseBody.fromString(
                '{not valid json',
                200,
                headers: const <String, List<String>>{
                  Headers.contentTypeHeader: <String>['text/plain'],
                },
              );
            case 'timeout':
              throw DioException(
                requestOptions: options,
                type: DioExceptionType.connectionTimeout,
              );
            default:
              return _jsonResponse(<String, dynamic>{});
          }
        });

        final client = ApiClient(
          config: devConfig,
          capabilities: nativeCaps,
          accessTokenStore: InMemoryAccessTokenStore(),
          credentialStorage: InMemoryAuthCredentialStorage(),
          httpClientAdapter: adapter,
        );

        await expectLater(
          () => client.get<dynamic>(ApiEndpoints.health, requiresAuth: false),
          throwsA(
            isA<RateLimitFailure>()
                .having((e) => e.code, 'code', ApiErrorCodes.rateLimited)
                .having(
                  (e) => e.retryAfter,
                  'retryAfter',
                  const Duration(seconds: 30),
                ),
          ),
        );

        mode = 'bad_json';
        await expectLater(
          () => client.get<dynamic>(ApiEndpoints.health, requiresAuth: false),
          throwsA(
            isA<UnexpectedFailure>().having(
              (e) => e.code,
              'code',
              'INVALID_RESPONSE_FORMAT',
            ),
          ),
        );

        mode = 'timeout';
        await expectLater(
          () => client.get<dynamic>(ApiEndpoints.health, requiresAuth: false),
          throwsA(
            isA<NetworkFailure>().having((e) => e.isTimeout, 'isTimeout', true),
          ),
        );

        final parsedErr = ApiErrorResponse.fromHttp(
          statusCode: 400,
          data: const <String, dynamic>{
            'error': <String, dynamic>{
              'code': ApiErrorCodes.validationError,
              'message': 'Bad input',
              'details': <String, dynamic>{'email': 'Invalid'},
            },
          },
        );
        expect(parsedErr.toAppFailure(), isA<ValidationFailure>());
        client.close();
      },
    );

    test(
      'omits Authorization header and skips refresh when requiresAuth is false',
      () async {
        var refreshCalls = 0;
        final tokenStore = InMemoryAccessTokenStore()
          ..writeAccessToken('access-token');
        final adapter = _MockDioAdapter((options, _, _) async {
          if (options.path.contains('/token/refresh/')) {
            refreshCalls++;
          }
          expect(options.headers.containsKey('Authorization'), isFalse);
          return _jsonResponse(<String, dynamic>{
            'error': <String, dynamic>{
              'code': ApiErrorCodes.invalidCredentials,
              'message': 'Invalid email or password.',
            },
          }, statusCode: 401);
        });

        final client = ApiClient(
          config: devConfig,
          capabilities: nativeCaps,
          accessTokenStore: tokenStore,
          credentialStorage: InMemoryAuthCredentialStorage(),
          httpClientAdapter: adapter,
        );

        await expectLater(
          () => client.post<dynamic>(
            ApiEndpoints.authLogin,
            data: const <String, dynamic>{
              'email': 'a@b.com',
              'password': 'wrong',
            },
            requiresAuth: false,
          ),
          throwsA(
            isA<AuthenticationFailure>().having(
              (e) => e.code,
              'code',
              ApiErrorCodes.invalidCredentials,
            ),
          ),
        );

        expect(refreshCalls, 0);
        expect(tokenStore.readAccessToken(), 'access-token');
        client.close();
      },
    );

    test('supports request cancellation via CancelToken', () async {
      final token = CancelToken();
      final adapter = _MockDioAdapter((options, _, cancelFuture) async {
        token.cancel('User navigated away');
        await cancelFuture;
        throw DioException.requestCancelled(
          requestOptions: options,
          reason: 'User navigated away',
        );
      });

      final client = ApiClient(
        config: devConfig,
        capabilities: nativeCaps,
        accessTokenStore: InMemoryAccessTokenStore(),
        credentialStorage: InMemoryAuthCredentialStorage(),
        httpClientAdapter: adapter,
      );

      await expectLater(
        () => client.get<dynamic>(
          ApiEndpoints.health,
          requiresAuth: false,
          cancelToken: token,
        ),
        throwsA(
          isA<UnexpectedFailure>().having(
            (e) => e.code,
            'code',
            'REQUEST_CANCELLED',
          ),
        ),
      );
      client.close();
    });
  });

  group('Token refresh, single-flight concurrency, and platform behavior', () {
    test(
      'native refresh sends JSON refresh body, rotates credential, and retries once',
      () async {
        final tokenStore = InMemoryAccessTokenStore()
          ..writeAccessToken('expired-access');
        final credStorage = InMemoryAuthCredentialStorage();
        await credStorage.writeRefreshCredential('refresh-v1');

        var refreshCount = 0;
        final adapter = _MockDioAdapter((options, stream, _) async {
          if (options.path.endsWith(ApiEndpoints.authTokenRefresh)) {
            refreshCount++;
            expect(options.data, <String, dynamic>{'refresh': 'refresh-v1'});
            expect(options.headers.containsKey('Authorization'), isFalse);
            return _jsonResponse(
              <String, dynamic>{
                'access': 'fresh-access-2',
                'refresh': 'refresh-v2',
              },
              headers: const <String, List<String>>{
                'set-cookie': <String>[
                  'boycott_refresh=refresh-v2; HttpOnly; Path=/api/auth/',
                ],
              },
            );
          }

          if (options.headers['Authorization'] == 'Bearer expired-access') {
            return _jsonResponse(<String, dynamic>{
              'error': <String, dynamic>{
                'code': ApiErrorCodes.unauthorized,
                'message': 'Token expired',
              },
            }, statusCode: 401);
          }

          expect(options.headers['Authorization'], 'Bearer fresh-access-2');
          expect(options.queryParameters['page'], '2');
          return _jsonResponse(<String, dynamic>{'ok': true});
        });

        final client = ApiClient(
          config: devConfig,
          capabilities: nativeCaps,
          accessTokenStore: tokenStore,
          credentialStorage: credStorage,
          httpClientAdapter: adapter,
        );

        final response = await client.get<Map<String, dynamic>>(
          '/api/playlists/',
          queryParameters: const <String, dynamic>{'page': '2'},
          decoder: (json) => Map<String, dynamic>.from(json as Map),
        );

        expect(response.data['ok'], isTrue);
        expect(refreshCount, 1);
        expect(tokenStore.readAccessToken(), 'fresh-access-2');
        expect(await credStorage.readRefreshCredential(), 'refresh-v2');
        client.close();
      },
    );

    test(
      'Web refresh uses withCredentials without sending JSON refresh body',
      () async {
        final tokenStore = InMemoryAccessTokenStore();
        const webStorage = WebAuthCredentialStorage();

        var refreshCalls = 0;
        final adapter = _MockDioAdapter((options, _, _) async {
          if (options.path.endsWith(ApiEndpoints.authTokenRefresh)) {
            refreshCalls++;
            expect(options.data, isNull);
            expect(options.extra['withCredentials'], isTrue);
            return _jsonResponse(<String, dynamic>{'access': 'web-access-1'});
          }

          if (options.headers['Authorization'] == 'Bearer web-access-1') {
            return _jsonResponse(<String, dynamic>{
              'user': <String, dynamic>{'id': 5, 'email': 'web@example.com'},
            });
          }

          return _jsonResponse(<String, dynamic>{
            'error': <String, dynamic>{'code': ApiErrorCodes.unauthorized},
          }, statusCode: 401);
        });

        final client = ApiClient(
          config: devConfig,
          capabilities: webCaps,
          accessTokenStore: tokenStore,
          credentialStorage: webStorage,
          httpClientAdapter: adapter,
        );

        // Simulate Web page reload recovery via cookie-based refresh.
        final newToken = await client.refreshCoordinator.refreshAccessToken();
        expect(newToken, 'web-access-1');
        expect(refreshCalls, 1);
        expect(await webStorage.readRefreshCredential(), isNull);

        final me = await client.get<Map<String, dynamic>>(
          ApiEndpoints.authMe,
          decoder: (json) => Map<String, dynamic>.from(json as Map),
        );
        expect(me.data['user']['id'], 5);
        client.close();
      },
    );

    test(
      'concurrent 401 responses share a single refresh operation and all retry once',
      () async {
        final tokenStore = InMemoryAccessTokenStore()
          ..writeAccessToken('stale-token');
        final credStorage = InMemoryAuthCredentialStorage();
        await credStorage.writeRefreshCredential('refresh-1');

        var refreshCalls = 0;
        final refreshGate = Completer<void>();
        final seen401 = Completer<void>();
        var current401Count = 0;

        final adapter = _MockDioAdapter((options, _, _) async {
          if (options.path.endsWith(ApiEndpoints.authTokenRefresh)) {
            refreshCalls++;
            await refreshGate.future;
            return _jsonResponse(<String, dynamic>{
              'access': 'refreshed-token',
              'refresh': 'refresh-2',
            });
          }

          if (options.headers['Authorization'] == 'Bearer stale-token') {
            current401Count++;
            if (current401Count == 3 && !seen401.isCompleted) {
              seen401.complete();
            }
            return _jsonResponse(<String, dynamic>{
              'error': <String, dynamic>{'code': ApiErrorCodes.unauthorized},
            }, statusCode: 401);
          }

          expect(options.headers['Authorization'], 'Bearer refreshed-token');
          return _jsonResponse(<String, dynamic>{'path': options.path});
        });

        final client = ApiClient(
          config: devConfig,
          capabilities: nativeCaps,
          accessTokenStore: tokenStore,
          credentialStorage: credStorage,
          httpClientAdapter: adapter,
        );

        final futures = Future.wait<ApiResponse<Map<String, dynamic>>>([
          client.get<Map<String, dynamic>>(
            '/api/home/',
            decoder: (json) => Map<String, dynamic>.from(json as Map),
          ),
          client.get<Map<String, dynamic>>(
            '/api/library/',
            decoder: (json) => Map<String, dynamic>.from(json as Map),
          ),
          client.get<Map<String, dynamic>>(
            ApiEndpoints.authMe,
            decoder: (json) => Map<String, dynamic>.from(json as Map),
          ),
        ]);

        await seen401.future;
        refreshGate.complete();
        final results = await futures;

        expect(refreshCalls, 1);
        expect(results, hasLength(3));
        expect(tokenStore.readAccessToken(), 'refreshed-token');
        expect(await credStorage.readRefreshCredential(), 'refresh-2');
        client.close();
      },
    );

    test(
      'failed refresh clears tokens without infinite retry loop, and repeated 401 after retry stops',
      () async {
        final tokenStore = InMemoryAccessTokenStore()
          ..writeAccessToken('expired-1');
        final credStorage = InMemoryAuthCredentialStorage();
        await credStorage.writeRefreshCredential('bad-refresh');

        var refreshCalls = 0;
        var protectedCalls = 0;
        final failingAdapter = _MockDioAdapter((options, _, _) async {
          if (options.path.endsWith(ApiEndpoints.authTokenRefresh)) {
            refreshCalls++;
            return _jsonResponse(<String, dynamic>{
              'error': <String, dynamic>{
                'code': ApiErrorCodes.invalidToken,
                'message': 'Refresh token expired',
              },
            }, statusCode: 401);
          }
          protectedCalls++;
          return _jsonResponse(<String, dynamic>{
            'error': <String, dynamic>{'code': ApiErrorCodes.unauthorized},
          }, statusCode: 401);
        });

        final client = ApiClient(
          config: devConfig,
          capabilities: nativeCaps,
          accessTokenStore: tokenStore,
          credentialStorage: credStorage,
          httpClientAdapter: failingAdapter,
        );

        await expectLater(
          () => client.get<dynamic>(ApiEndpoints.authMe),
          throwsA(
            isA<AuthenticationFailure>().having(
              (e) => e.code,
              'code',
              ApiErrorCodes.invalidToken,
            ),
          ),
        );

        expect(refreshCalls, 1);
        expect(protectedCalls, 1);
        expect(tokenStore.readAccessToken(), isNull);
        expect(await credStorage.readRefreshCredential(), isNull);
        client.close();

        // Now verify that when refresh succeeds once, a second 401 on retry does NOT loop.
        final tokenStore2 = InMemoryAccessTokenStore()
          ..writeAccessToken('expired-2');
        final credStorage2 = InMemoryAuthCredentialStorage();
        await credStorage2.writeRefreshCredential('valid-refresh');
        var refreshCalls2 = 0;
        var protectedCalls2 = 0;

        final still401Adapter = _MockDioAdapter((options, _, _) async {
          if (options.path.endsWith(ApiEndpoints.authTokenRefresh)) {
            refreshCalls2++;
            return _jsonResponse(<String, dynamic>{'access': 'new-but-401'});
          }
          protectedCalls2++;
          return _jsonResponse(<String, dynamic>{
            'error': <String, dynamic>{'code': ApiErrorCodes.unauthorized},
          }, statusCode: 401);
        });

        final client2 = ApiClient(
          config: devConfig,
          capabilities: nativeCaps,
          accessTokenStore: tokenStore2,
          credentialStorage: credStorage2,
          httpClientAdapter: still401Adapter,
        );

        await expectLater(
          () => client2.get<dynamic>(ApiEndpoints.authMe),
          throwsA(isA<AuthenticationFailure>()),
        );

        expect(refreshCalls2, 1);
        expect(protectedCalls2, 2); // initial + 1 retry only
        client2.close();
      },
    );

    test(
      'network timeout during refresh does not wipe native refresh credential',
      () async {
        final tokenStore = InMemoryAccessTokenStore()
          ..writeAccessToken('expired-access');
        final credStorage = InMemoryAuthCredentialStorage();
        await credStorage.writeRefreshCredential('keep-me-offline');

        final adapter = _MockDioAdapter((options, _, _) async {
          if (options.path.endsWith(ApiEndpoints.authTokenRefresh)) {
            throw DioException(
              requestOptions: options,
              type: DioExceptionType.connectionTimeout,
            );
          }
          return _jsonResponse(<String, dynamic>{
            'error': <String, dynamic>{'code': ApiErrorCodes.unauthorized},
          }, statusCode: 401);
        });

        final client = ApiClient(
          config: devConfig,
          capabilities: nativeCaps,
          accessTokenStore: tokenStore,
          credentialStorage: credStorage,
          httpClientAdapter: adapter,
        );

        await expectLater(
          () => client.get<dynamic>(ApiEndpoints.authMe),
          throwsA(
            isA<NetworkFailure>().having((e) => e.isTimeout, 'isTimeout', true),
          ),
        );

        expect(await credStorage.readRefreshCredential(), 'keep-me-offline');
        client.close();
      },
    );
  });

  group('Credential-safe logging redaction', () {
    test(
      'never exposes passwords, access/refresh tokens, cookies, or ?st= tickets',
      () async {
        final logLines = <String>[];
        final tokenStore = InMemoryAccessTokenStore()
          ..writeAccessToken('super-secret-jwt-access');

        final adapter = _MockDioAdapter((options, _, _) async {
          return _jsonResponse(<String, dynamic>{
            'tokens': <String, dynamic>{
              'access': 'returned-access-secret',
              'refresh': 'returned-refresh-secret',
            },
            'stream_url':
                '/api/playback/stream/dRAtNrGk/?quality=320&st=signed-ticket-secret',
          });
        });

        final client = ApiClient(
          config: devConfig,
          capabilities: nativeCaps,
          accessTokenStore: tokenStore,
          credentialStorage: InMemoryAuthCredentialStorage(),
          httpClientAdapter: adapter,
          logPrinter: logLines.add,
        );

        await client.post<dynamic>(
          '/api/auth/login/',
          data: const <String, dynamic>{
            'email': 'fan@example.com',
            'password': 'my-plain-password-123',
          },
          queryParameters: const <String, dynamic>{'st': 'query-ticket-secret'},
          headers: const <String, dynamic>{
            'Cookie': 'boycott_refresh=cookie-secret',
          },
        );

        final combinedLogs = logLines.join('\n');
        expect(combinedLogs, isNotEmpty);
        expect(combinedLogs, isNot(contains('super-secret-jwt-access')));
        expect(combinedLogs, isNot(contains('my-plain-password-123')));
        expect(combinedLogs, isNot(contains('returned-access-secret')));
        expect(combinedLogs, isNot(contains('returned-refresh-secret')));
        expect(combinedLogs, isNot(contains('signed-ticket-secret')));
        expect(combinedLogs, isNot(contains('query-ticket-secret')));
        expect(combinedLogs, isNot(contains('cookie-secret')));
        expect(combinedLogs, contains(NetworkLogSanitizer.redactedPlaceholder));
        client.close();
      },
    );
  });
}
