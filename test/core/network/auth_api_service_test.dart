import 'dart:convert';
import 'dart:typed_data';

import 'package:boycott_subscription/core/config/app_config.dart';
import 'package:boycott_subscription/core/constants/api_constants.dart';
import 'package:boycott_subscription/core/network/api_client.dart';
import 'package:boycott_subscription/core/network/auth_api_service.dart';
import 'package:boycott_subscription/core/platform/platform_capabilities.dart';
import 'package:boycott_subscription/core/storage/auth_session_storage.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _Handler =
    Future<ResponseBody> Function(
      RequestOptions options,
      Stream<Uint8List>? requestStream,
      Future<void>? cancelFuture,
    );

class _AuthMockAdapter implements HttpClientAdapter {
  _AuthMockAdapter(this._handler);

  final _Handler _handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) => _handler(options, requestStream, cancelFuture);

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(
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
  late AppConfig config;
  late PlatformCapabilities nativeCaps;
  late PlatformCapabilities webCaps;

  setUp(() {
    config = AppConfig.validated(
      environmentRaw: 'production',
      apiBaseUrlRaw: 'https://music.boycottsub.example',
    );
    nativeCaps = PlatformCapabilities.forPlatform(AppTargetPlatform.android);
    webCaps = PlatformCapabilities.forPlatform(AppTargetPlatform.web);
  });

  group('AuthApiService contract', () {
    test(
      'register and login persist access token and native Set-Cookie refresh credential',
      () async {
        final tokenStore = InMemoryAccessTokenStore();
        final credStorage = InMemoryAuthCredentialStorage();

        final adapter = _AuthMockAdapter((options, _, _) async {
          expect(options.headers.containsKey('Authorization'), isFalse);
          if (options.path.endsWith(ApiEndpoints.authRegister)) {
            expect(options.data, <String, dynamic>{
              'email': 'fan@example.com',
              'password': 'Password123!',
              'confirm_password': 'Password123!',
              'display_name': 'Music Fan',
            });
            return _json(
              <String, dynamic>{
                'tokens': <String, dynamic>{'access': 'reg-access-jwt'},
                'user': <String, dynamic>{
                  'id': 12,
                  'username': 'musicfan',
                  'email': 'fan@example.com',
                  'display_name': 'Music Fan',
                  'preferences': <String, dynamic>{'theme': 'dark'},
                  'date_joined': '2026-12-07T18:30:00Z',
                },
              },
              statusCode: 201,
              headers: const <String, List<String>>{
                'set-cookie': <String>[
                  'boycott_refresh=cookie-refresh-reg; HttpOnly; Path=/api/auth/',
                ],
              },
            );
          }

          if (options.path.endsWith(ApiEndpoints.authLogin)) {
            return _json(<String, dynamic>{
              'tokens': <String, dynamic>{
                'access': 'login-access-jwt',
                'refresh': 'json-refresh-login',
              },
              'user': <String, dynamic>{
                'id': 12,
                'username': 'musicfan',
                'email': 'fan@example.com',
                'display_name': 'Music Fan',
                'preferences': <String, dynamic>{},
              },
            });
          }

          return _json(<String, dynamic>{});
        });

        final client = ApiClient(
          config: config,
          capabilities: nativeCaps,
          accessTokenStore: tokenStore,
          credentialStorage: credStorage,
          httpClientAdapter: adapter,
        );
        final service = AuthApiService(apiClient: client);

        final registered = await service.register(
          email: ' fan@example.com ',
          password: 'Password123!',
          confirmPassword: 'Password123!',
          displayName: ' Music Fan ',
        );
        expect(registered.user.id, 12);
        expect(registered.user.dateJoined?.isUtc, isTrue);
        expect(tokenStore.readAccessToken(), 'reg-access-jwt');
        expect(await credStorage.readRefreshCredential(), 'cookie-refresh-reg');

        final loggedIn = await service.login(
          email: 'fan@example.com',
          password: 'Password123!',
        );
        expect(loggedIn.tokens.accessToken, 'login-access-jwt');
        expect(tokenStore.readAccessToken(), 'login-access-jwt');
        expect(await credStorage.readRefreshCredential(), 'json-refresh-login');
        client.close();
      },
    );

    test(
      'native logout sends JSON refresh token and clears memory + secure storage',
      () async {
        final tokenStore = InMemoryAccessTokenStore()
          ..writeAccessToken('active-jwt');
        final credStorage = InMemoryAuthCredentialStorage();
        await credStorage.writeRefreshCredential('native-refresh-token');

        var logoutCalled = false;
        final adapter = _AuthMockAdapter((options, _, _) async {
          expect(options.path.endsWith(ApiEndpoints.authLogout), isTrue);
          expect(options.data, <String, dynamic>{
            'refresh': 'native-refresh-token',
          });
          logoutCalled = true;
          return _json(<String, dynamic>{'status': 'logged_out'});
        });

        final client = ApiClient(
          config: config,
          capabilities: nativeCaps,
          accessTokenStore: tokenStore,
          credentialStorage: credStorage,
          httpClientAdapter: adapter,
        );
        final service = AuthApiService(apiClient: client);

        await service.logout();

        expect(logoutCalled, isTrue);
        expect(tokenStore.readAccessToken(), isNull);
        expect(await credStorage.readRefreshCredential(), isNull);
        client.close();
      },
    );

    test(
      'Web logout delegates cookie via withCredentials and hydrateSession handles reload',
      () async {
        final tokenStore = InMemoryAccessTokenStore();
        const webStorage = WebAuthCredentialStorage();

        var loggedOut = false;
        var hasCookie = true;
        final adapter = _AuthMockAdapter((options, _, _) async {
          if (options.path.endsWith(ApiEndpoints.authTokenRefresh)) {
            expect(options.extra['withCredentials'], isTrue);
            expect(options.data, isNull);
            if (!hasCookie) {
              return _json(<String, dynamic>{
                'error': <String, dynamic>{
                  'code': ApiErrorCodes.noRefreshToken,
                },
              }, statusCode: 401);
            }
            return _json(<String, dynamic>{'access': 'hydrated-web-jwt'});
          }
          if (options.path.endsWith(ApiEndpoints.authLogout)) {
            expect(options.extra['withCredentials'], isTrue);
            expect(options.data, isNull);
            loggedOut = true;
            hasCookie = false;
            return _json(<String, dynamic>{'status': 'logged_out'});
          }
          return _json(<String, dynamic>{});
        });

        final client = ApiClient(
          config: config,
          capabilities: webCaps,
          accessTokenStore: tokenStore,
          credentialStorage: webStorage,
          httpClientAdapter: adapter,
        );
        final service = AuthApiService(apiClient: client);

        expect(await service.hydrateSession(), isTrue);
        expect(tokenStore.readAccessToken(), 'hydrated-web-jwt');

        await service.logout();
        expect(loggedOut, isTrue);
        expect(tokenStore.readAccessToken(), isNull);
        expect(await service.hydrateSession(), isFalse);
        client.close();
      },
    );

    test(
      'getMe, updateMe, and changePassword follow documented contract',
      () async {
        final tokenStore = InMemoryAccessTokenStore()
          ..writeAccessToken('valid-jwt');

        final adapter = _AuthMockAdapter((options, _, _) async {
          expect(options.headers['Authorization'], 'Bearer valid-jwt');

          if (options.path.endsWith(ApiEndpoints.authMe) &&
              options.method == 'GET') {
            return _json(<String, dynamic>{
              'user': <String, dynamic>{
                'id': 12,
                'username': 'musicfan',
                'email': 'fan@example.com',
                'display_name': 'Music Fan',
                'preferences': <String, dynamic>{'theme': 'dark'},
                'date_joined': '2026-12-07T18:30:00Z',
              },
            });
          }

          if (options.path.endsWith(ApiEndpoints.authMe) &&
              options.method == 'PATCH') {
            expect(options.data, <String, dynamic>{
              'display_name': 'Updated Name',
            });
            // Mirrors PDF Page 6 PATCH example where username & date_joined are omitted.
            return _json(<String, dynamic>{
              'user': <String, dynamic>{
                'id': 12,
                'email': 'fan@example.com',
                'display_name': 'Updated Name',
                'preferences': <String, dynamic>{},
              },
            });
          }

          if (options.path.endsWith(ApiEndpoints.authChangePassword)) {
            expect(options.data, <String, dynamic>{
              'current_password': 'old-password',
              'new_password': 'new-password-123',
            });
            return _json(<String, dynamic>{'status': 'password_updated'});
          }

          return _json(<String, dynamic>{});
        });

        final client = ApiClient(
          config: config,
          capabilities: nativeCaps,
          accessTokenStore: tokenStore,
          credentialStorage: InMemoryAuthCredentialStorage(),
          httpClientAdapter: adapter,
        );
        final service = AuthApiService(apiClient: client);

        final me = await service.getMe();
        expect(me.username, 'musicfan');
        expect(me.preferences['theme'], 'dark');

        final updated = await service.updateMe(displayName: ' Updated Name ');
        expect(updated.displayName, 'Updated Name');
        expect(updated.username, isNull);

        await service.changePassword(
          currentPassword: 'old-password',
          newPassword: 'new-password-123',
        );
        client.close();
      },
    );
  });
}
