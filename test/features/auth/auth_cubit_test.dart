import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:boycott_subscription/core/config/app_config.dart';
import 'package:boycott_subscription/core/constants/api_constants.dart';
import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/network/api_client.dart';
import 'package:boycott_subscription/core/network/auth_api_service.dart';
import 'package:boycott_subscription/core/network/models/auth_models.dart';
import 'package:boycott_subscription/core/platform/platform_capabilities.dart';
import 'package:boycott_subscription/core/storage/auth_session_storage.dart';
import 'package:boycott_subscription/features/account/models/user_preferences.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_cubit.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_state.dart';
import 'package:boycott_subscription/features/auth/models/auth_operation.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _MockHandler =
    Future<ResponseBody> Function(
      RequestOptions options,
      Stream<Uint8List>? requestStream,
      Future<void>? cancelFuture,
    );

class _MockDioAdapter implements HttpClientAdapter {
  _MockDioAdapter(this._handler);

  final _MockHandler _handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) => _handler(options, requestStream, cancelFuture);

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

class _FakeAuthApiService implements AuthApiService {
  int registerCalls = 0;
  int loginCalls = 0;
  int hydrateCalls = 0;
  int logoutCalls = 0;
  int getMeCalls = 0;
  int updateMeCalls = 0;
  int changePasswordCalls = 0;

  bool localSessionCleared = false;

  Future<AuthSessionResponse> Function({
    required String email,
    required String password,
    required String confirmPassword,
    String? displayName,
    CancelToken? cancelToken,
  })?
  onRegister;

  Future<AuthSessionResponse> Function({
    required String email,
    required String password,
    CancelToken? cancelToken,
  })?
  onLogin;

  Future<bool> Function({CancelToken? cancelToken})? onHydrate;
  Future<void> Function({CancelToken? cancelToken})? onLogout;
  Future<UserProfile> Function({CancelToken? cancelToken})? onGetMe;
  Future<UserProfile> Function({
    String? email,
    String? displayName,
    String? avatarUrl,
    CancelToken? cancelToken,
  })?
  onUpdateMe;
  Future<void> Function({
    required String currentPassword,
    required String newPassword,
    CancelToken? cancelToken,
  })?
  onChangePassword;

  @override
  Future<AuthSessionResponse> register({
    required String email,
    required String password,
    required String confirmPassword,
    String? displayName,
    CancelToken? cancelToken,
  }) {
    registerCalls++;
    return onRegister!(
      email: email,
      password: password,
      confirmPassword: confirmPassword,
      displayName: displayName,
      cancelToken: cancelToken,
    );
  }

  @override
  Future<AuthSessionResponse> login({
    required String email,
    required String password,
    CancelToken? cancelToken,
  }) {
    loginCalls++;
    return onLogin!(email: email, password: password, cancelToken: cancelToken);
  }

  @override
  Future<String> refreshToken({CancelToken? cancelToken}) async => 'access';

  @override
  Future<bool> hydrateSession({CancelToken? cancelToken}) {
    hydrateCalls++;
    return onHydrate!(cancelToken: cancelToken);
  }

  @override
  Future<void> logout({CancelToken? cancelToken}) async {
    logoutCalls++;
    try {
      if (onLogout != null) {
        await onLogout!(cancelToken: cancelToken);
      }
    } finally {
      localSessionCleared = true;
    }
  }

  @override
  Future<UserProfile> getMe({CancelToken? cancelToken}) {
    getMeCalls++;
    return onGetMe!(cancelToken: cancelToken);
  }

  @override
  Future<UserProfile> updateMe({
    String? email,
    String? displayName,
    String? avatarUrl,
    CancelToken? cancelToken,
  }) {
    updateMeCalls++;
    return onUpdateMe!(
      email: email,
      displayName: displayName,
      avatarUrl: avatarUrl,
      cancelToken: cancelToken,
    );
  }

  @override
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
    CancelToken? cancelToken,
  }) {
    changePasswordCalls++;
    return onChangePassword!(
      currentPassword: currentPassword,
      newPassword: newPassword,
      cancelToken: cancelToken,
    );
  }
}

UserProfile _sampleUser({
  int id = 12,
  String email = 'fan@example.com',
  String? displayName = 'Music Fan',
}) {
  return UserProfile(
    id: id,
    email: email,
    username: 'musicfan',
    displayName: displayName,
    preferences: const <String, dynamic>{'theme': 'dark'},
    dateJoined: DateTime.utc(2026, 12, 7, 18, 30),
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

  group('Registration and login', () {
    test(
      'successful registration works with Set-Cookie refresh only and no JSON refresh field',
      () async {
        final tokenStore = InMemoryAccessTokenStore();
        final credStorage = InMemoryAuthCredentialStorage();
        final adapter = _MockDioAdapter((options, _, _) async {
          expect(options.path.endsWith(ApiEndpoints.authRegister), isTrue);
          expect(options.data, <String, dynamic>{
            'email': 'fan@example.com',
            'password': 'StrongPassword123!',
            'confirm_password': 'StrongPassword123!',
            'display_name': 'Music Fan',
          });
          return _jsonResponse(
            <String, dynamic>{
              'tokens': <String, dynamic>{'access': 'reg-access-jwt'},
              'user': <String, dynamic>{
                'id': 12,
                'username': 'musicfan',
                'email': 'fan@example.com',
                'display_name': 'Music Fan',
                'preferences': <String, dynamic>{'theme': 'dark'},
              },
            },
            statusCode: 201,
            headers: const <String, List<String>>{
              'set-cookie': <String>[
                'boycott_refresh=cookie-refresh-reg; HttpOnly; Path=/api/auth/',
              ],
            },
          );
        });

        final client = ApiClient(
          config: config,
          capabilities: nativeCaps,
          accessTokenStore: tokenStore,
          credentialStorage: credStorage,
          httpClientAdapter: adapter,
        );
        final service = AuthApiService(apiClient: client);
        final cubit = AuthCubit(
          authApiService: service,
          clearLocalSession: client.refreshCoordinator.clearLocalSession,
        );

        final emitted = <AuthState>[];
        final sub = cubit.stream.listen(emitted.add);

        await cubit.register(
          email: ' fan@example.com ',
          password: 'StrongPassword123!',
          confirmPassword: 'StrongPassword123!',
          displayName: ' Music Fan ',
        );
        await pumpEventQueue();

        expect(emitted, hasLength(2));
        expect(emitted.first, isA<AuthOperationInProgress>());
        expect(
          (emitted.first as AuthOperationInProgress).operation,
          AuthOperationType.register,
        );
        expect(emitted.last, isA<AuthAuthenticated>());
        expect(cubit.state, isA<AuthAuthenticated>());
        expect(cubit.state.user?.email, 'fan@example.com');
        expect(tokenStore.readAccessToken(), 'reg-access-jwt');
        expect(await credStorage.readRefreshCredential(), 'cookie-refresh-reg');

        await sub.cancel();
        await cubit.close();
        client.close();
      },
    );

    test(
      'successful login publishes authenticated user only after session credentials persist',
      () async {
        final fake = _FakeAuthApiService();
        var credentialPersisted = false;
        fake.onLogin =
            ({required email, required password, cancelToken}) async {
              credentialPersisted = true;
              return AuthSessionResponse(
                tokens: const AuthTokens(accessToken: 'jwt-1'),
                user: _sampleUser(email: email),
              );
            };

        final cubit = AuthCubit(authApiService: fake);
        var sawCredentialBeforeAuthenticatedEmit = false;
        final sub = cubit.stream.listen((state) {
          if (state is AuthAuthenticated) {
            sawCredentialBeforeAuthenticatedEmit = credentialPersisted;
          }
        });

        await cubit.login(email: 'fan@example.com', password: 'Password123!');
        await pumpEventQueue();

        expect(sawCredentialBeforeAuthenticatedEmit, isTrue);
        expect(cubit.state, isA<AuthAuthenticated>());
        expect(cubit.state.user?.id, 12);
        expect(cubit.state.toString(), isNot(contains('jwt-1')));
        expect(cubit.state.toString(), isNot(contains('Password123!')));

        await sub.cancel();
        await cubit.close();
      },
    );

    test(
      'validates required inputs locally before sending registration or login requests',
      () async {
        final fake = _FakeAuthApiService();
        final cubit = AuthCubit(authApiService: fake);

        await cubit.register(
          email: 'invalid-email',
          password: 'abc',
          confirmPassword: 'xyz',
        );
        expect(fake.registerCalls, 0);
        expect(cubit.state, isA<AuthUnauthenticated>());
        expect(cubit.state.failure, isA<ValidationFailure>());

        await cubit.login(email: '', password: '');
        expect(fake.loginCalls, 0);
        expect(cubit.state, isA<AuthUnauthenticated>());
        expect(cubit.state.failure, isA<ValidationFailure>());

        await cubit.close();
      },
    );

    test(
      'preserves invalid credentials and backend field-validation errors',
      () async {
        final fake = _FakeAuthApiService()
          ..onLogin = ({required email, required password, cancelToken}) async {
            throw const AuthenticationFailure(
              message: 'Invalid email or password.',
              code: ApiErrorCodes.invalidCredentials,
              statusCode: 401,
            );
          }
          ..onRegister =
              ({
                required email,
                required password,
                required confirmPassword,
                displayName,
                cancelToken,
              }) async {
                throw const ValidationFailure(
                  message: 'Registration failed.',
                  code: ApiErrorCodes.validationError,
                  statusCode: 400,
                  details: <String, dynamic>{
                    'email': <String>['Email is already registered.'],
                    'password': <String>['This password is too common.'],
                  },
                );
              };

        final cubit = AuthCubit(authApiService: fake);

        await cubit.login(email: 'fan@example.com', password: 'wrong');
        expect(cubit.state, isA<AuthUnauthenticated>());
        expect(cubit.state.failure, isA<AuthenticationFailure>());
        expect(cubit.state.failure?.code, ApiErrorCodes.invalidCredentials);

        await cubit.register(
          email: 'fan@example.com',
          password: 'password123',
          confirmPassword: 'password123',
        );
        expect(cubit.state, isA<AuthUnauthenticated>());
        final failure = cubit.state.failure as ValidationFailure;
        expect(failure.code, ApiErrorCodes.validationError);
        expect(failure.details?['email'], <String>[
          'Email is already registered.',
        ]);
        expect(failure.details?['password'], <String>[
          'This password is too common.',
        ]);

        await cubit.close();
      },
    );

    test(
      'maps network and server failures cleanly on login and register',
      () async {
        final fake = _FakeAuthApiService()
          ..onLogin = ({required email, required password, cancelToken}) async {
            throw const NetworkFailure(
              message: 'No internet connection.',
              code: 'NETWORK_CONNECTION_ERROR',
            );
          }
          ..onRegister =
              ({
                required email,
                required password,
                required confirmPassword,
                displayName,
                cancelToken,
              }) async {
                throw const ServerFailure(
                  message: 'Internal server error.',
                  code: ApiErrorCodes.providerUpstreamError,
                  statusCode: 502,
                );
              };

        final cubit = AuthCubit(authApiService: fake);

        await cubit.login(email: 'fan@example.com', password: 'Password123!');
        expect(cubit.state, isA<AuthUnauthenticated>());
        expect(cubit.state.failure, isA<NetworkFailure>());

        await cubit.register(
          email: 'fan@example.com',
          password: 'Password123!',
          confirmPassword: 'Password123!',
        );
        expect(cubit.state, isA<AuthUnauthenticated>());
        expect(cubit.state.failure, isA<ServerFailure>());

        await cubit.close();
      },
    );

    test(
      'deduplicates duplicate concurrent login and registration submissions',
      () async {
        final loginGate = Completer<AuthSessionResponse>();
        final registerGate = Completer<AuthSessionResponse>();

        final fake = _FakeAuthApiService()
          ..onLogin = ({required email, required password, cancelToken}) {
            return loginGate.future;
          }
          ..onRegister =
              ({
                required email,
                required password,
                required confirmPassword,
                displayName,
                cancelToken,
              }) {
                return registerGate.future;
              };

        final cubit = AuthCubit(authApiService: fake);

        final login1 = cubit.login(
          email: 'fan@example.com',
          password: 'Password123!',
        );
        final login2 = cubit.login(
          email: 'fan@example.com',
          password: 'Password123!',
        );
        // Conflicting register while login is running is ignored safely.
        final blockedRegister = cubit.register(
          email: 'fan@example.com',
          password: 'Password123!',
          confirmPassword: 'Password123!',
        );

        expect(fake.loginCalls, 1);
        expect(fake.registerCalls, 0);

        loginGate.complete(
          AuthSessionResponse(
            tokens: const AuthTokens(accessToken: 'jwt-login'),
            user: _sampleUser(),
          ),
        );
        await Future.wait<void>([login1, login2, blockedRegister]);
        expect(cubit.state, isA<AuthAuthenticated>());

        final reg1 = cubit.register(
          email: 'new@example.com',
          password: 'Password123!',
          confirmPassword: 'Password123!',
        );
        final reg2 = cubit.register(
          email: 'new@example.com',
          password: 'Password123!',
          confirmPassword: 'Password123!',
        );
        expect(fake.registerCalls, 1);

        registerGate.complete(
          AuthSessionResponse(
            tokens: const AuthTokens(accessToken: 'jwt-reg'),
            user: _sampleUser(email: 'new@example.com'),
          ),
        );
        await Future.wait<void>([reg1, reg2]);
        expect(cubit.state.user?.email, 'new@example.com');

        await cubit.close();
      },
    );
  });

  group('Logout', () {
    test(
      'successful logout clears remote and local session and removes user from state',
      () async {
        final tokenStore = InMemoryAccessTokenStore()
          ..writeAccessToken('active-jwt');
        final credStorage = InMemoryAuthCredentialStorage();
        await credStorage.writeRefreshCredential('native-refresh');

        var logoutRequested = false;
        final adapter = _MockDioAdapter((options, _, _) async {
          if (options.path.endsWith(ApiEndpoints.authLogin)) {
            return _jsonResponse(<String, dynamic>{
              'tokens': <String, dynamic>{
                'access': 'active-jwt',
                'refresh': 'native-refresh',
              },
              'user': <String, dynamic>{'id': 12, 'email': 'fan@example.com'},
            });
          }
          if (options.path.endsWith(ApiEndpoints.authLogout)) {
            logoutRequested = true;
            expect(options.data, <String, dynamic>{
              'refresh': 'native-refresh',
            });
            return _jsonResponse(<String, dynamic>{'status': 'logged_out'});
          }
          return _jsonResponse(<String, dynamic>{});
        });

        final client = ApiClient(
          config: config,
          capabilities: nativeCaps,
          accessTokenStore: tokenStore,
          credentialStorage: credStorage,
          httpClientAdapter: adapter,
        );
        final cubit = AuthCubit(
          authApiService: AuthApiService(apiClient: client),
          clearLocalSession: client.refreshCoordinator.clearLocalSession,
        );

        await cubit.login(email: 'fan@example.com', password: 'Password123!');
        expect(cubit.state, isA<AuthAuthenticated>());

        await cubit.logout();

        expect(logoutRequested, isTrue);
        expect(cubit.state, isA<AuthUnauthenticated>());
        expect(cubit.state.user, isNull);
        expect(cubit.state.failure, isNull);
        expect(tokenStore.readAccessToken(), isNull);
        expect(await credStorage.readRefreshCredential(), isNull);

        await cubit.close();
        client.close();
      },
    );

    test(
      'logout still clears local session and signs user out when backend is unreachable',
      () async {
        final tokenStore = InMemoryAccessTokenStore()
          ..writeAccessToken('active-jwt');
        final credStorage = InMemoryAuthCredentialStorage();
        await credStorage.writeRefreshCredential('native-refresh');

        final adapter = _MockDioAdapter((options, _, _) async {
          if (options.path.endsWith(ApiEndpoints.authLogin)) {
            return _jsonResponse(<String, dynamic>{
              'tokens': <String, dynamic>{
                'access': 'active-jwt',
                'refresh': 'native-refresh',
              },
              'user': <String, dynamic>{'id': 12, 'email': 'fan@example.com'},
            });
          }
          throw DioException(
            requestOptions: options,
            type: DioExceptionType.connectionError,
          );
        });

        final client = ApiClient(
          config: config,
          capabilities: nativeCaps,
          accessTokenStore: tokenStore,
          credentialStorage: credStorage,
          httpClientAdapter: adapter,
        );
        final cubit = AuthCubit(
          authApiService: AuthApiService(apiClient: client),
          clearLocalSession: client.refreshCoordinator.clearLocalSession,
        );

        await cubit.login(email: 'fan@example.com', password: 'Password123!');
        await cubit.logout();

        expect(cubit.state, isA<AuthUnauthenticated>());
        expect(cubit.state.user, isNull);
        expect(cubit.state.failure, isA<NetworkFailure>());
        expect(tokenStore.readAccessToken(), isNull);
        expect(await credStorage.readRefreshCredential(), isNull);

        await cubit.close();
        client.close();
      },
    );
  });

  group('Session restoration and offline startup handling', () {
    test(
      'restores valid native refresh credential and fetches /api/auth/me/',
      () async {
        final tokenStore = InMemoryAccessTokenStore();
        final credStorage = InMemoryAuthCredentialStorage();
        await credStorage.writeRefreshCredential('native-refresh-v1');

        final adapter = _MockDioAdapter((options, _, _) async {
          if (options.path.endsWith(ApiEndpoints.authTokenRefresh)) {
            expect(options.data, <String, dynamic>{
              'refresh': 'native-refresh-v1',
            });
            return _jsonResponse(<String, dynamic>{
              'access': 'fresh-native-jwt',
              'refresh': 'native-refresh-v2',
            });
          }
          if (options.path.endsWith(ApiEndpoints.authMe)) {
            expect(options.headers['Authorization'], 'Bearer fresh-native-jwt');
            return _jsonResponse(<String, dynamic>{
              'user': <String, dynamic>{
                'id': 12,
                'email': 'native@example.com',
                'display_name': 'Native Listener',
              },
            });
          }
          return _jsonResponse(<String, dynamic>{});
        });

        final client = ApiClient(
          config: config,
          capabilities: nativeCaps,
          accessTokenStore: tokenStore,
          credentialStorage: credStorage,
          httpClientAdapter: adapter,
        );
        final cubit = AuthCubit(
          authApiService: AuthApiService(apiClient: client),
          clearLocalSession: client.refreshCoordinator.clearLocalSession,
        );

        await cubit.restoreSession();

        expect(cubit.state, isA<AuthAuthenticated>());
        expect(cubit.state.user?.email, 'native@example.com');
        expect(tokenStore.readAccessToken(), 'fresh-native-jwt');
        expect(await credStorage.readRefreshCredential(), 'native-refresh-v2');

        await cubit.close();
        client.close();
      },
    );

    test(
      'restores valid Web HttpOnly cookie session via withCredentials and fetches /api/auth/me/',
      () async {
        final tokenStore = InMemoryAccessTokenStore();
        const webStorage = WebAuthCredentialStorage();

        final adapter = _MockDioAdapter((options, _, _) async {
          if (options.path.endsWith(ApiEndpoints.authTokenRefresh)) {
            expect(options.extra['withCredentials'], isTrue);
            expect(options.data, isNull);
            return _jsonResponse(<String, dynamic>{'access': 'web-jwt-1'});
          }
          if (options.path.endsWith(ApiEndpoints.authMe)) {
            expect(options.headers['Authorization'], 'Bearer web-jwt-1');
            return _jsonResponse(<String, dynamic>{
              'user': <String, dynamic>{'id': 99, 'email': 'web@example.com'},
            });
          }
          return _jsonResponse(<String, dynamic>{});
        });

        final client = ApiClient(
          config: config,
          capabilities: webCaps,
          accessTokenStore: tokenStore,
          credentialStorage: webStorage,
          httpClientAdapter: adapter,
        );
        final cubit = AuthCubit(
          authApiService: AuthApiService(apiClient: client),
          clearLocalSession: client.refreshCoordinator.clearLocalSession,
        );

        await cubit.restoreSession();

        expect(cubit.state, isA<AuthAuthenticated>());
        expect(cubit.state.user?.id, 99);
        expect(await webStorage.readRefreshCredential(), isNull);

        await cubit.close();
        client.close();
      },
    );

    test(
      'transitions to AuthUnauthenticated when no refresh credential exists or token is rejected',
      () async {
        final tokenStore = InMemoryAccessTokenStore();
        final credStorage = InMemoryAuthCredentialStorage();

        // Case 1: no stored native credential
        final clientNoCred = ApiClient(
          config: config,
          capabilities: nativeCaps,
          accessTokenStore: tokenStore,
          credentialStorage: credStorage,
          httpClientAdapter: _MockDioAdapter(
            (_, _, _) async => _jsonResponse(<String, dynamic>{}),
          ),
        );
        final cubit1 = AuthCubit(
          authApiService: AuthApiService(apiClient: clientNoCred),
          clearLocalSession: clientNoCred.refreshCoordinator.clearLocalSession,
        );

        await cubit1.restoreSession();
        expect(cubit1.state, isA<AuthUnauthenticated>());
        expect(cubit1.state.user, isNull);
        await cubit1.close();
        clientNoCred.close();

        // Case 2: expired/invalid refresh token rejected with 401
        await credStorage.writeRefreshCredential('expired-refresh');
        final clientInvalid = ApiClient(
          config: config,
          capabilities: nativeCaps,
          accessTokenStore: tokenStore,
          credentialStorage: credStorage,
          httpClientAdapter: _MockDioAdapter((options, _, _) async {
            return _jsonResponse(<String, dynamic>{
              'error': <String, dynamic>{
                'code': ApiErrorCodes.invalidToken,
                'message': 'Refresh token is expired or blacklisted.',
              },
            }, statusCode: 401);
          }),
        );
        final cubit2 = AuthCubit(
          authApiService: AuthApiService(apiClient: clientInvalid),
          clearLocalSession: clientInvalid.refreshCoordinator.clearLocalSession,
        );

        await cubit2.restoreSession();
        expect(cubit2.state, isA<AuthUnauthenticated>());
        expect(await credStorage.readRefreshCredential(), isNull);
        await cubit2.close();
        clientInvalid.close();
      },
    );

    test(
      'offline startup, timeout, and 5xx preserve native refresh credential and allow retry recovery',
      () async {
        final tokenStore = InMemoryAccessTokenStore();
        final credStorage = InMemoryAuthCredentialStorage();
        await credStorage.writeRefreshCredential('offline-safe-refresh');

        var scenario = 'offline';
        final adapter = _MockDioAdapter((options, _, _) async {
          if (options.path.endsWith(ApiEndpoints.authTokenRefresh)) {
            switch (scenario) {
              case 'offline':
                throw DioException(
                  requestOptions: options,
                  type: DioExceptionType.connectionError,
                );
              case 'timeout':
                throw DioException(
                  requestOptions: options,
                  type: DioExceptionType.connectionTimeout,
                );
              case 'server_503':
                return _jsonResponse(<String, dynamic>{
                  'error': <String, dynamic>{
                    'code': ApiErrorCodes.providerUpstreamError,
                    'message': 'Service temporarily unavailable',
                  },
                }, statusCode: 503);
              case 'ok':
                return _jsonResponse(<String, dynamic>{
                  'access': 'recovered-jwt',
                  'refresh': 'rotated-refresh',
                });
            }
          }

          if (options.path.endsWith(ApiEndpoints.authMe)) {
            return _jsonResponse(<String, dynamic>{
              'user': <String, dynamic>{
                'id': 12,
                'email': 'recovered@example.com',
              },
            });
          }

          return _jsonResponse(<String, dynamic>{});
        });

        final client = ApiClient(
          config: config,
          capabilities: nativeCaps,
          accessTokenStore: tokenStore,
          credentialStorage: credStorage,
          httpClientAdapter: adapter,
        );
        final cubit = AuthCubit(
          authApiService: AuthApiService(apiClient: client),
          clearLocalSession: client.refreshCoordinator.clearLocalSession,
        );

        // Offline startup
        await cubit.restoreSession();
        expect(cubit.state, isA<AuthSessionUnavailable>());
        expect(cubit.state.failure, isA<NetworkFailure>());
        expect(
          await credStorage.readRefreshCredential(),
          'offline-safe-refresh',
        );

        // Timeout retry
        scenario = 'timeout';
        await cubit.restoreSession();
        expect(cubit.state, isA<AuthSessionUnavailable>());
        expect((cubit.state.failure as NetworkFailure).isTimeout, isTrue);
        expect(
          await credStorage.readRefreshCredential(),
          'offline-safe-refresh',
        );

        // Backend 5xx retry
        scenario = 'server_503';
        await cubit.restoreSession();
        expect(cubit.state, isA<AuthSessionUnavailable>());
        expect(cubit.state.failure, isA<ServerFailure>());
        expect(
          await credStorage.readRefreshCredential(),
          'offline-safe-refresh',
        );

        // Connectivity restored -> retry succeeds
        scenario = 'ok';
        await cubit.restoreSession();
        expect(cubit.state, isA<AuthAuthenticated>());
        expect(cubit.state.user?.email, 'recovered@example.com');
        expect(await credStorage.readRefreshCredential(), 'rotated-refresh');

        await cubit.close();
        client.close();
      },
    );

    test(
      'handles failure to fetch /api/auth/me/ after successful refresh without wiping native credentials on transient failure',
      () async {
        final tokenStore = InMemoryAccessTokenStore();
        final credStorage = InMemoryAuthCredentialStorage();
        await credStorage.writeRefreshCredential('keep-refresh-token');

        var meMode = 'server_error';
        final adapter = _MockDioAdapter((options, _, _) async {
          if (options.path.endsWith(ApiEndpoints.authTokenRefresh)) {
            return _jsonResponse(<String, dynamic>{'access': 'jwt-after-ok'});
          }
          if (options.path.endsWith(ApiEndpoints.authMe)) {
            if (meMode == 'server_error') {
              return _jsonResponse(<String, dynamic>{
                'error': <String, dynamic>{
                  'code': ApiErrorCodes.providerUpstreamError,
                  'message': 'Upstream down',
                },
              }, statusCode: 502);
            }
            return _jsonResponse(<String, dynamic>{
              'error': <String, dynamic>{
                'code': ApiErrorCodes.unauthorized,
                'message': 'Token rejected',
              },
            }, statusCode: 401);
          }
          return _jsonResponse(<String, dynamic>{});
        });

        final client = ApiClient(
          config: config,
          capabilities: nativeCaps,
          accessTokenStore: tokenStore,
          credentialStorage: credStorage,
          httpClientAdapter: adapter,
        );
        final cubit = AuthCubit(
          authApiService: AuthApiService(apiClient: client),
          clearLocalSession: client.refreshCoordinator.clearLocalSession,
        );

        await cubit.restoreSession();
        expect(cubit.state, isA<AuthSessionUnavailable>());
        expect(cubit.state.failure, isA<ServerFailure>());
        expect(await credStorage.readRefreshCredential(), 'keep-refresh-token');

        // Definitive 401 rejection on /me/ clears local session and signs out
        meMode = 'unauthorized';
        await cubit.restoreSession();
        expect(cubit.state, isA<AuthUnauthenticated>());
        expect(cubit.state.failure, isA<AuthenticationFailure>());
        expect(await credStorage.readRefreshCredential(), isNull);

        await cubit.close();
        client.close();
      },
    );

    test(
      'startup hydration is deduplicated across repeated and concurrent restoreSessionOnStartup calls',
      () async {
        final hydrateGate = Completer<bool>();
        final fake = _FakeAuthApiService()
          ..onHydrate = ({cancelToken}) {
            return hydrateGate.future;
          }
          ..onGetMe = ({cancelToken}) async => _sampleUser();

        final cubit = AuthCubit(authApiService: fake);

        final f1 = cubit.restoreSessionOnStartup();
        final f2 = cubit.restoreSessionOnStartup();

        hydrateGate.complete(true);
        await Future.wait<void>([f1, f2]);
        await cubit.restoreSessionOnStartup();

        expect(fake.hydrateCalls, 1);
        expect(fake.getMeCalls, 1);
        expect(cubit.state, isA<AuthAuthenticated>());

        await cubit.close();
      },
    );
  });

  group('Profile retrieval and password change', () {
    test(
      'refreshes profile transparently when access token is expired via single-flight refresh',
      () async {
        final tokenStore = InMemoryAccessTokenStore()
          ..writeAccessToken('expired-jwt');
        final credStorage = InMemoryAuthCredentialStorage();
        await credStorage.writeRefreshCredential('valid-refresh');

        var refreshCount = 0;
        final adapter = _MockDioAdapter((options, _, _) async {
          if (options.path.endsWith(ApiEndpoints.authTokenRefresh)) {
            refreshCount++;
            return _jsonResponse(<String, dynamic>{
              'access': 'new-access-jwt',
              'refresh': 'new-refresh-token',
            });
          }
          if (options.path.endsWith(ApiEndpoints.authMe)) {
            if (options.headers['Authorization'] == 'Bearer expired-jwt') {
              return _jsonResponse(<String, dynamic>{
                'error': <String, dynamic>{'code': ApiErrorCodes.unauthorized},
              }, statusCode: 401);
            }
            expect(options.headers['Authorization'], 'Bearer new-access-jwt');
            return _jsonResponse(<String, dynamic>{
              'user': <String, dynamic>{
                'id': 12,
                'email': 'updated@example.com',
                'display_name': 'Refreshed User',
              },
            });
          }
          return _jsonResponse(<String, dynamic>{});
        });

        final client = ApiClient(
          config: config,
          capabilities: nativeCaps,
          accessTokenStore: tokenStore,
          credentialStorage: credStorage,
          httpClientAdapter: adapter,
        );
        final cubit = AuthCubit(
          authApiService: AuthApiService(apiClient: client),
          clearLocalSession: client.refreshCoordinator.clearLocalSession,
        );

        await cubit.refreshCurrentUser();

        expect(refreshCount, 1);
        expect(cubit.state, isA<AuthAuthenticated>());
        expect(cubit.state.user?.displayName, 'Refreshed User');
        expect(await credStorage.readRefreshCredential(), 'new-refresh-token');

        await cubit.close();
        client.close();
      },
    );

    test(
      'preserves authenticated user when profile refresh fails due to network error',
      () async {
        final fake = _FakeAuthApiService()
          ..onLogin = ({required email, required password, cancelToken}) async {
            return AuthSessionResponse(
              tokens: const AuthTokens(accessToken: 'jwt'),
              user: _sampleUser(),
            );
          }
          ..onGetMe = ({cancelToken}) async {
            throw const NetworkFailure(
              message: 'Offline',
              code: 'NETWORK_CONNECTION_ERROR',
            );
          };

        final cubit = AuthCubit(authApiService: fake);
        await cubit.login(email: 'fan@example.com', password: 'Password123!');

        await cubit.refreshCurrentUser();

        expect(cubit.state, isA<AuthAuthenticated>());
        expect(cubit.state.user?.id, 12);
        expect(cubit.state.failure, isA<NetworkFailure>());

        await cubit.close();
      },
    );

    test(
      'changePassword succeeds, preserves invalid current password and backend validation errors, and blocks unauthenticated calls',
      () async {
        var mode = 'success';
        final fake = _FakeAuthApiService()
          ..onLogin = ({required email, required password, cancelToken}) async {
            return AuthSessionResponse(
              tokens: const AuthTokens(accessToken: 'jwt'),
              user: _sampleUser(),
            );
          }
          ..onChangePassword =
              ({
                required currentPassword,
                required newPassword,
                cancelToken,
              }) async {
                if (mode == 'invalid_current') {
                  throw const ValidationFailure(
                    message: 'Current password is incorrect.',
                    code: ApiErrorCodes.invalidPassword,
                    statusCode: 400,
                    details: <String, dynamic>{
                      'current_password': <String>['Incorrect password.'],
                    },
                  );
                }
                if (mode == 'validation') {
                  throw const ValidationFailure(
                    message: 'Password does not meet complexity requirements.',
                    code: ApiErrorCodes.validationError,
                    statusCode: 400,
                    details: <String, dynamic>{
                      'new_password': <String>[
                        'Must be at least 8 characters.',
                      ],
                    },
                  );
                }
              };

        final cubit = AuthCubit(authApiService: fake);

        // Unauthenticated guard
        await cubit.changePassword(
          currentPassword: 'old-password',
          newPassword: 'new-password-123',
        );
        expect(fake.changePasswordCalls, 0);
        expect(cubit.state, isA<AuthUnauthenticated>());
        expect(cubit.state.failure, isA<AuthenticationFailure>());

        // Sign in first
        await cubit.login(email: 'fan@example.com', password: 'Password123!');

        // Success
        await cubit.changePassword(
          currentPassword: 'old-password',
          newPassword: 'new-password-123',
        );
        expect(fake.changePasswordCalls, 1);
        expect(cubit.state, isA<AuthAuthenticated>());
        expect(cubit.state.failure, isNull);
        expect(
          (cubit.state as AuthAuthenticated).lastCompletedOperation,
          AuthOperationType.changePassword,
        );

        // Invalid current password keeps user authenticated with ValidationFailure
        mode = 'invalid_current';
        await cubit.changePassword(
          currentPassword: 'wrong-password',
          newPassword: 'new-password-123',
        );
        expect(cubit.state, isA<AuthAuthenticated>());
        expect(cubit.state.failure, isA<ValidationFailure>());
        expect(cubit.state.failure?.code, ApiErrorCodes.invalidPassword);

        // Backend validation error preserves details
        mode = 'validation';
        await cubit.changePassword(
          currentPassword: 'old-password',
          newPassword: 'weak',
        );
        expect(cubit.state, isA<AuthAuthenticated>());
        final valFailure = cubit.state.failure as ValidationFailure;
        expect(valFailure.code, ApiErrorCodes.validationError);
        expect(valFailure.details?['new_password'], <String>[
          'Must be at least 8 characters.',
        ]);

        await cubit.close();
      },
    );

    test('disposed AuthCubit ignores late async completions safely', () async {
      final gate = Completer<AuthSessionResponse>();
      final fake = _FakeAuthApiService()
        ..onLogin = ({required email, required password, cancelToken}) {
          return gate.future;
        };

      final cubit = AuthCubit(authApiService: fake);
      final future = cubit.login(
        email: 'fan@example.com',
        password: 'Password123!',
      );
      await cubit.close();

      gate.complete(
        AuthSessionResponse(
          tokens: const AuthTokens(accessToken: 'late-jwt'),
          user: _sampleUser(),
        ),
      );
      await future;

      expect(cubit.isClosed, isTrue);
      expect(cubit.state, isNot(isA<AuthAuthenticated>()));
    });

    test('updateProfile validates email and updates user profile', () async {
      final fake = _FakeAuthApiService();
      fake.onLogin = ({required email, required password, cancelToken}) async =>
          AuthSessionResponse(
            tokens: const AuthTokens(accessToken: 'jwt'),
            user: _sampleUser(),
          );
      fake.onUpdateMe = ({email, displayName, avatarUrl, cancelToken}) async =>
          _sampleUser(
            email: email ?? 'fan@example.com',
            displayName: displayName ?? 'Music Fan',
          );

      final cubit = AuthCubit(authApiService: fake);

      // Unauthenticated guard
      await cubit.updateProfile(displayName: 'New Name');
      expect(fake.updateMeCalls, 0);
      expect(cubit.state, isA<AuthUnauthenticated>());

      // Sign in
      await cubit.login(email: 'fan@example.com', password: 'Password123!');

      // Invalid email validation
      await cubit.updateProfile(email: 'not-an-email');
      expect(fake.updateMeCalls, 0);
      expect(cubit.state, isA<AuthAuthenticated>());
      expect(cubit.state.failure, isA<ValidationFailure>());

      // Success
      await cubit.updateProfile(
        displayName: 'Updated Fan',
        email: 'updated@example.com',
      );
      expect(fake.updateMeCalls, 1);
      expect(cubit.state, isA<AuthAuthenticated>());
      expect(cubit.state.user?.displayName, 'Updated Fan');
      expect(cubit.state.user?.email, 'updated@example.com');
      expect(
        (cubit.state as AuthAuthenticated).lastCompletedOperation,
        AuthOperationType.updateProfile,
      );

      await cubit.close();
    });

    test(
      'deleteAccount keeps session on invalid password and clears session on success',
      () async {
        final fake = _FakeAuthApiService()
          ..onLogin =
              ({required email, required password, cancelToken}) async =>
                  AuthSessionResponse(
                    tokens: const AuthTokens(accessToken: 'jwt'),
                    user: _sampleUser(),
                  );

        var clearCalls = 0;
        var deleteMode = 'wrong_password';
        final cubit = AuthCubit(
          authApiService: fake,
          clearLocalSession: () async {
            clearCalls++;
          },
          deleteAccountHandler: ({required password, cancelToken}) async {
            if (deleteMode == 'wrong_password') {
              throw const ValidationFailure(
                message: 'Current password is incorrect.',
                code: ApiErrorCodes.invalidPassword,
                statusCode: 400,
              );
            }
            return const DeleteAccountResponse(deleted: true);
          },
        );

        await cubit.login(email: 'fan@example.com', password: 'Password123!');

        // Wrong password keeps authenticated state and surfaces failure
        await cubit.deleteAccount(password: 'wrong-pw');
        expect(cubit.state, isA<AuthAuthenticated>());
        expect(cubit.state.failure?.code, ApiErrorCodes.invalidPassword);
        expect(clearCalls, 0);

        // Correct password deletes account and transitions to unauthenticated
        deleteMode = 'success';
        await cubit.deleteAccount(password: 'Password123!');
        expect(cubit.state, isA<AuthUnauthenticated>());
        expect(
          (cubit.state as AuthUnauthenticated).lastCompletedOperation,
          AuthOperationType.deleteAccount,
        );
        expect(clearCalls, 1);

        await cubit.close();
      },
    );
  });
}
