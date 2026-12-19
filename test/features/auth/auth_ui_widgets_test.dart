import 'dart:async';
import 'dart:io';

import 'package:boycott_subscription/Bloc/bloc_model.dart';
import 'package:boycott_subscription/Downloads/song_pipeline_service.dart';
import 'package:boycott_subscription/Ui/account_page.dart';
import 'package:boycott_subscription/Ui/home.dart';
import 'package:boycott_subscription/Ui/login_page.dart';
import 'package:boycott_subscription/Ui/register_page.dart';
import 'package:boycott_subscription/app/app.dart';
import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/network/auth_api_service.dart';
import 'package:boycott_subscription/core/network/models/auth_models.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_cubit.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_state.dart';
import 'package:dio/dio.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:just_audio/just_audio.dart' as ja;
import 'package:material_ui/material_ui.dart';

class _AuthFakeAudioPlayer implements ja.AudioPlayer {
  final StreamController<ja.PlayerState> _state =
      StreamController<ja.PlayerState>.broadcast();
  final StreamController<int?> _index = StreamController<int?>.broadcast();
  final StreamController<Duration> _pos =
      StreamController<Duration>.broadcast();
  final StreamController<Duration?> _dur =
      StreamController<Duration?>.broadcast();
  final StreamController<bool> _playing = StreamController<bool>.broadcast();

  @override
  Stream<ja.PlayerState> get playerStateStream => _state.stream;
  @override
  Stream<int?> get currentIndexStream => _index.stream;
  @override
  Stream<Duration> get positionStream => _pos.stream;
  @override
  Stream<Duration?> get durationStream => _dur.stream;
  @override
  Stream<bool> get playingStream => _playing.stream;
  @override
  bool get playing => false;
  @override
  Future<void> seekToNext() async {}
  @override
  Future<void> dispose() async {
    await _state.close();
    await _index.close();
    await _pos.close();
    await _dur.close();
    await _playing.close();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubAuthApiService implements AuthApiService {
  int loginCalls = 0;
  int registerCalls = 0;

  Future<AuthSessionResponse> Function({
    required String email,
    required String password,
    CancelToken? cancelToken,
  })?
  onLogin;

  Future<AuthSessionResponse> Function({
    required String email,
    required String password,
    required String confirmPassword,
    String? displayName,
    CancelToken? cancelToken,
  })?
  onRegister;

  @override
  Future<AuthSessionResponse> login({
    required String email,
    required String password,
    CancelToken? cancelToken,
  }) async {
    loginCalls++;
    if (onLogin != null) {
      return onLogin!(
        email: email,
        password: password,
        cancelToken: cancelToken,
      );
    }
    return AuthSessionResponse(
      tokens: const AuthTokens(accessToken: 'acc', refreshToken: 'ref'),
      user: UserProfile(id: 1, email: email, displayName: 'Listener'),
    );
  }

  @override
  Future<AuthSessionResponse> register({
    required String email,
    required String password,
    required String confirmPassword,
    String? displayName,
    CancelToken? cancelToken,
  }) async {
    registerCalls++;
    if (onRegister != null) {
      return onRegister!(
        email: email,
        password: password,
        confirmPassword: confirmPassword,
        displayName: displayName,
        cancelToken: cancelToken,
      );
    }
    return AuthSessionResponse(
      tokens: const AuthTokens(accessToken: 'acc', refreshToken: 'ref'),
      user: UserProfile(
        id: 2,
        email: email,
        displayName: displayName ?? 'New Listener',
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late _StubAuthApiService api;
  late AuthCubit authCubit;
  late _AuthFakeAudioPlayer fakePlayer;

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('boycott_auth_ui_');
    Hive.init(tempDir.path);
    await Hive.openBox('favorite');
    await Hive.openBox('settings');
    api = _StubAuthApiService();
    authCubit = AuthCubit(authApiService: api);
    authCubit.emit(const AuthUnauthenticated());
    fakePlayer = _AuthFakeAudioPlayer();
  });

  tearDown(() async {
    await authCubit.close();
    await fakePlayer.dispose();
    await Hive.close();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  void setLargeViewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(1000, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }

  Widget wrapScreen(Widget child) {
    return MultiBlocProvider(
      providers: [
        BlocProvider<ActiveColor>(create: (_) => ActiveColor()),
        BlocProvider<Apptheam>(create: (_) => Apptheam()),
        BlocProvider<AuthCubit>.value(value: authCubit),
      ],
      child: MaterialApp(home: child),
    );
  }

  group('LoginPage', () {
    testWidgets(
      'validates client input via AuthInputValidator, toggles password visibility, and omits Forgot Password UI',
      (tester) async {
        setLargeViewport(tester);
        await tester.pumpWidget(wrapScreen(LoginPage(authCubit: authCubit)));
        await tester.pumpAndSettle();

        expect(find.textContaining('Forgot'), findsNothing);

        // Submit empty fields -> inline field errors, zero API calls.
        await tester.tap(find.byKey(const ValueKey('login_submit_button')));
        await tester.pumpAndSettle();

        expect(find.text('Email is required.'), findsOneWidget);
        expect(find.text('Password is required.'), findsOneWidget);
        expect(api.loginCalls, 0);

        // Toggle password obscureText.
        final pwBefore = tester.widget<TextField>(
          find.byKey(const ValueKey('login_password_field')),
        );
        expect(pwBefore.obscureText, isTrue);

        await tester.tap(find.byKey(const ValueKey('login_toggle_password')));
        await tester.pumpAndSettle();

        final pwAfter = tester.widget<TextField>(
          find.byKey(const ValueKey('login_password_field')),
        );
        expect(pwAfter.obscureText, isFalse);
      },
    );

    testWidgets(
      'guards against duplicate submissions, handles 429 countdown, and maps server field/banner errors',
      (tester) async {
        setLargeViewport(tester);
        final gate = Completer<AuthSessionResponse>();
        api.onLogin = ({required email, required password, cancelToken}) =>
            gate.future;

        await tester.pumpWidget(wrapScreen(LoginPage(authCubit: authCubit)));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey('login_email_field')),
          'user@example.com',
        );
        await tester.enterText(
          find.byKey(const ValueKey('login_password_field')),
          'secret123',
        );

        await tester.tap(find.byKey(const ValueKey('login_submit_button')));
        await tester.pump();
        // Second tap while busy must be ignored.
        await tester.tap(
          find.byKey(const ValueKey('login_submit_button')),
          warnIfMissed: false,
        );
        await tester.pump();
        expect(api.loginCalls, 1);

        // Complete with 429 rate-limit failure.
        gate.completeError(
          const RateLimitFailure(
            message: 'Too many login attempts.',
            statusCode: 429,
            retryAfter: Duration(seconds: 2),
          ),
        );
        await tester.pump();
        await tester.pump();

        expect(find.byKey(const ValueKey('auth_error_banner')), findsOneWidget);
        expect(find.text('Wait 2s'), findsOneWidget);
        final disabledBtn = tester.widget<ElevatedButton>(
          find.byKey(const ValueKey('login_submit_button')),
        );
        expect(disabledBtn.onPressed, isNull);

        await tester.pump(const Duration(seconds: 1));
        expect(find.text('Wait 1s'), findsOneWidget);
        await tester.pump(const Duration(seconds: 1));
        expect(find.text('Sign In'), findsWidgets);

        // Next submission returns server validation details.
        api.onLogin = ({required email, required password, cancelToken}) async {
          throw const ValidationFailure(
            message: 'Validation failed',
            statusCode: 400,
            details: <String, List<String>>{
              'password': <String>['Invalid password.'],
              'non_field_errors': <String>['Account check failed.'],
            },
          );
        };
        await tester.tap(find.byKey(const ValueKey('login_submit_button')));
        await tester.pumpAndSettle();

        expect(find.text('Invalid password.'), findsOneWidget);
        expect(find.text('Account check failed.'), findsOneWidget);
      },
    );

    testWidgets(
      'pops route on AuthAuthenticated and switches cleanly to RegisterPage',
      (tester) async {
        setLargeViewport(tester);
        await tester.pumpWidget(
          wrapScreen(
            Builder(
              builder: (context) => Scaffold(
                body: ElevatedButton(
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => LoginPage(authCubit: authCubit),
                      ),
                    );
                  },
                  child: const Text('Go Login'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Go Login'));
        await tester.pumpAndSettle();
        expect(find.byType(LoginPage), findsOneWidget);

        // Switch via pushReplacement to RegisterPage and back to LoginPage.
        await tester.tap(
          find.byKey(const ValueKey('login_switch_to_register')),
        );
        await tester.pumpAndSettle();
        expect(find.byType(RegisterPage), findsOneWidget);
        expect(find.byType(LoginPage), findsNothing);

        await tester.tap(
          find.byKey(const ValueKey('register_switch_to_login')),
        );
        await tester.pumpAndSettle();
        expect(find.byType(LoginPage), findsOneWidget);

        await tester.enterText(
          find.byKey(const ValueKey('login_email_field')),
          'listener@example.com',
        );
        await tester.enterText(
          find.byKey(const ValueKey('login_password_field')),
          'password123',
        );
        await tester.tap(find.byKey(const ValueKey('login_submit_button')));
        await tester.pumpAndSettle();

        expect(authCubit.state, isA<AuthAuthenticated>());
        expect(find.byType(LoginPage), findsNothing);
        expect(find.text('Go Login'), findsOneWidget);
      },
    );
  });

  group('RegisterPage', () {
    testWidgets(
      'validates matching passwords, displays backend field errors, and pops on success',
      (tester) async {
        setLargeViewport(tester);
        await tester.pumpWidget(
          wrapScreen(
            Builder(
              builder: (context) => Scaffold(
                body: ElevatedButton(
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => RegisterPage(authCubit: authCubit),
                      ),
                    );
                  },
                  child: const Text('Go Register'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Go Register'));
        await tester.pumpAndSettle();

        expect(find.textContaining('Forgot'), findsNothing);

        await tester.enterText(
          find.byKey(const ValueKey('register_display_name_field')),
          'Ajin',
        );
        await tester.enterText(
          find.byKey(const ValueKey('register_email_field')),
          'ajin@example.com',
        );
        await tester.enterText(
          find.byKey(const ValueKey('register_password_field')),
          'Password123!',
        );
        await tester.enterText(
          find.byKey(const ValueKey('register_confirm_password_field')),
          'Mismatch123!',
        );

        await tester.tap(find.byKey(const ValueKey('register_submit_button')));
        await tester.pumpAndSettle();

        expect(find.text('Passwords do not match.'), findsOneWidget);
        expect(api.registerCalls, 0);

        // Toggle confirm password visibility.
        await tester.tap(
          find.byKey(const ValueKey('register_toggle_confirm_password')),
        );
        await tester.pumpAndSettle();
        final confirmField = tester.widget<TextField>(
          find.byKey(const ValueKey('register_confirm_password_field')),
        );
        expect(confirmField.obscureText, isFalse);

        // Fix confirm password and test backend field error surfacing.
        api.onRegister =
            ({
              required email,
              required password,
              required confirmPassword,
              displayName,
              cancelToken,
            }) async {
              throw const ValidationFailure(
                message: 'Registration failed',
                statusCode: 400,
                details: <String, List<String>>{
                  'email': <String>['Email already registered.'],
                },
              );
            };
        await tester.enterText(
          find.byKey(const ValueKey('register_confirm_password_field')),
          'Password123!',
        );
        await tester.tap(find.byKey(const ValueKey('register_submit_button')));
        await tester.pumpAndSettle();

        expect(find.text('Email already registered.'), findsOneWidget);

        // Next submit succeeds and pops RegisterPage.
        api.onRegister = null;
        await tester.tap(find.byKey(const ValueKey('register_submit_button')));
        await tester.pumpAndSettle();

        expect(authCubit.state, isA<AuthAuthenticated>());
        expect(authCubit.state.user?.displayName, 'Ajin');
        expect(find.byType(RegisterPage), findsNothing);
      },
    );
  });

  group('Signed-out entry points', () {
    testWidgets(
      'AccountPage navigates to LoginPage and RegisterPage when signed out',
      (tester) async {
        setLargeViewport(tester);
        await tester.pumpWidget(wrapScreen(AccountPage(authCubit: authCubit)));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('account_sign_in_button')));
        await tester.pumpAndSettle();
        expect(find.byType(LoginPage), findsOneWidget);

        Navigator.pop(tester.element(find.byType(LoginPage)));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('account_create_account_button')),
        );
        await tester.pumpAndSettle();
        expect(find.byType(RegisterPage), findsOneWidget);
      },
    );

    testWidgets(
      'Home signed-out CTA card and drawer open LoginPage and RegisterPage',
      (tester) async {
        setLargeViewport(tester);
        await tester.pumpWidget(
          BoycottAppScope(
            songPipelineService: SongPipelineService(),
            authCubit: authCubit,
            child: MaterialApp(home: Home(player: fakePlayer)),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('home_signed_out_cta_card')),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const ValueKey('home_sign_in_button')));
        await tester.pumpAndSettle();
        expect(find.byType(LoginPage), findsOneWidget);
        Navigator.pop(tester.element(find.byType(LoginPage)));
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey('home_create_account_button')),
        );
        await tester.pumpAndSettle();
        expect(find.byType(RegisterPage), findsOneWidget);
        Navigator.pop(tester.element(find.byType(RegisterPage)));
        await tester.pumpAndSettle();

        await tester.tap(find.byIcon(Icons.menu_rounded));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('drawer_sign_in_tile')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('drawer_create_account_tile')),
          findsOneWidget,
        );
      },
    );
  });
}
