import 'package:boycott_subscription/app/di/injection.dart';
import 'package:boycott_subscription/core/config/app_config.dart';
import 'package:boycott_subscription/core/network/api_client.dart';
import 'package:boycott_subscription/core/network/auth_api_service.dart';
import 'package:boycott_subscription/core/network/auth_refresh_coordinator.dart';
import 'package:boycott_subscription/core/platform/platform_capabilities.dart';
import 'package:boycott_subscription/core/storage/auth_session_storage.dart';
import 'package:flutter_test/flutter_test.dart';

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
        expect(
          sl<AuthCredentialStorage>().persistsClientRefreshCredentials,
          isTrue,
        );
        expect(identical(sl<AppConfig>(), config), isTrue);
        expect(identical(sl<PlatformCapabilities>(), caps), isTrue);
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
  });
}
