import 'dart:async';
import 'dart:io';

import 'package:boycott_subscription/Downloads/song_pipeline_service.dart';
import 'package:boycott_subscription/app/app.dart';
import 'package:boycott_subscription/app/bootstrap.dart';
import 'package:boycott_subscription/app/di/injection.dart';
import 'package:boycott_subscription/core/config/app_config.dart';
import 'package:boycott_subscription/core/network/api_client.dart';
import 'package:boycott_subscription/core/network/auth_api_service.dart';
import 'package:boycott_subscription/core/network/auth_refresh_coordinator.dart';
import 'package:boycott_subscription/core/network/models/auth_models.dart';
import 'package:boycott_subscription/core/platform/platform_capabilities.dart';
import 'package:boycott_subscription/core/storage/auth_session_storage.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_cubit.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_state.dart';
import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:just_audio/just_audio.dart';

class _BootstrapStubAuthApiService implements AuthApiService {
  _BootstrapStubAuthApiService(this.hydrateGate);

  final Completer<bool> hydrateGate;
  int hydrateCalls = 0;
  int getMeCalls = 0;

  @override
  Future<bool> hydrateSession({CancelToken? cancelToken}) {
    hydrateCalls++;
    return hydrateGate.future;
  }

  @override
  Future<UserProfile> getMe({CancelToken? cancelToken}) async {
    getMeCalls++;
    return const UserProfile(id: 7, email: 'boot@example.com');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoopAudioPlayer implements AudioPlayer {
  @override
  Future<void> dispose() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  tearDown(() async {
    await sl.reset();
  });

  group('ServiceLocator & configureDependencies', () {
    test(
      'registers core dependencies outside widgets and resolves singletons',
      () async {
        final config = AppConfig.validated(environmentRaw: 'development');
        final caps = PlatformCapabilities.forPlatform(
          AppTargetPlatform.android,
        );

        await configureDependencies(config: config, capabilities: caps);

        expect(sl.isRegistered<AppConfig>(), isTrue);
        expect(sl.isRegistered<PlatformCapabilities>(), isTrue);
        expect(sl.isRegistered<AccessTokenStore>(), isTrue);
        expect(sl.isRegistered<AuthCredentialStorage>(), isTrue);
        expect(sl.isRegistered<ApiClient>(), isTrue);
        expect(sl.isRegistered<AuthRefreshCoordinator>(), isTrue);
        expect(sl.isRegistered<AuthApiService>(), isTrue);
        expect(sl.isRegistered<AuthCubit>(), isTrue);
        expect(
          sl<AuthCredentialStorage>().persistsClientRefreshCredentials,
          isTrue,
        );
        expect(identical(sl<AppConfig>(), config), isTrue);
        expect(identical(sl<PlatformCapabilities>(), caps), isTrue);

        final registeredAuthCubit = sl<AuthCubit>();
        await sl.reset();
        expect(registeredAuthCubit.isClosed, isTrue);
      },
    );

    test('throws StateError when resolving unregistered type', () async {
      await sl.reset();
      expect(() => sl<AppConfig>(), throwsA(isA<StateError>()));
    });

    test('runs onDispose hooks during reset', () async {
      var disposed = false;
      sl.registerSingleton<String>(
        'resource',
        onDispose: (_) {
          disposed = true;
        },
      );

      expect(sl<String>(), 'resource');
      await sl.reset();

      expect(disposed, isTrue);
      expect(sl.isRegistered<String>(), isFalse);
    });

    test(
      'bootstrap triggers non-blocking startup session restoration without duplication',
      () async {
        final tempDir = Directory.systemTemp.createTempSync('boycott_boot_');
        final hydrateGate = Completer<bool>();
        final stubAuth = _BootstrapStubAuthApiService(hydrateGate);
        final noopPlayer = _NoopAudioPlayer();
        Widget? launchedApp;

        try {
          await bootstrap(
            config: AppConfig.validated(environmentRaw: 'development'),
            capabilities: PlatformCapabilities.forPlatform(
              AppTargetPlatform.web,
            ),
            authApiService: stubAuth,
            audioPlayer: noopPlayer,
            songPipelineService: SongPipelineService(),
            hiveDirectoryPath: tempDir.path,
            appRunner: (app) {
              launchedApp = app;
            },
          );

          // App renders immediately while hydration is still pending.
          expect(launchedApp, isA<BoycottAppScope>());
          expect(stubAuth.hydrateCalls, 1);
          expect(sl<AuthCubit>().state.isCheckingSession, isTrue);

          // Repeated startup call does not duplicate hydration.
          final duplicateCall = sl<AuthCubit>().restoreSessionOnStartup();
          expect(stubAuth.hydrateCalls, 1);

          hydrateGate.complete(true);
          await duplicateCall;

          expect(stubAuth.hydrateCalls, 1);
          expect(stubAuth.getMeCalls, 1);
          expect(sl<AuthCubit>().state, isA<AuthAuthenticated>());
          expect(sl<AuthCubit>().state.user?.email, 'boot@example.com');
        } finally {
          await sl.reset();
          await Hive.close();
          if (tempDir.existsSync()) {
            tempDir.deleteSync(recursive: true);
          }
        }
      },
    );
  });
}
