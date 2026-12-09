import 'package:boycott_subscription/core/config/app_config.dart';
import 'package:boycott_subscription/core/config/environment.dart';
import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AppEnvironment.parse', () {
    test('parses development and production aliases', () {
      expect(AppEnvironment.parse('dev'), AppEnvironment.development);
      expect(AppEnvironment.parse('DEVELOPMENT'), AppEnvironment.development);
      expect(AppEnvironment.parse('prod'), AppEnvironment.production);
      expect(AppEnvironment.parse('production'), AppEnvironment.production);
    });

    test('throws ConfigurationFailure on unsupported environment', () {
      expect(
        () => AppEnvironment.parse('staging'),
        throwsA(isA<ConfigurationFailure>()),
      );
    });
  });

  group('AppConfig.validated', () {
    test('uses safe development default when API_BASE_URL is omitted', () {
      final config = AppConfig.validated(environmentRaw: 'development');

      expect(config.environment, AppEnvironment.development);
      expect(
        config.apiBaseUrl.toString(),
        AppConfig.defaultDevelopmentApiBaseUrl,
      );
      expect(config.enableHttpLogging, isTrue);
    });

    test(
      'throws ConfigurationFailure in production when API_BASE_URL is missing',
      () {
        expect(
          () => AppConfig.validated(environmentRaw: 'production'),
          throwsA(
            isA<ConfigurationFailure>().having(
              (e) => e.code,
              'code',
              'MISSING_API_BASE_URL',
            ),
          ),
        );
      },
    );

    test('rejects non-HTTPS and loopback URLs in production', () {
      expect(
        () => AppConfig.validated(
          environmentRaw: 'production',
          apiBaseUrlRaw: 'http://api.boycottsub.example',
        ),
        throwsA(
          isA<ConfigurationFailure>().having(
            (e) => e.code,
            'code',
            'INSECURE_PRODUCTION_BASE_URL',
          ),
        ),
      );

      expect(
        () => AppConfig.validated(
          environmentRaw: 'production',
          apiBaseUrlRaw: 'https://localhost:8000',
        ),
        throwsA(
          isA<ConfigurationFailure>().having(
            (e) => e.code,
            'code',
            'LOOPBACK_PRODUCTION_BASE_URL',
          ),
        ),
      );
    });

    test('rejects embedded credentials and malformed base URLs', () {
      expect(
        () => AppConfig.validated(
          environmentRaw: 'development',
          apiBaseUrlRaw: 'https://user:pass@api.example.com',
        ),
        throwsA(
          isA<ConfigurationFailure>().having(
            (e) => e.code,
            'code',
            'CREDENTIALS_IN_BASE_URL',
          ),
        ),
      );

      expect(
        () => AppConfig.validated(
          environmentRaw: 'development',
          apiBaseUrlRaw: 'not a url',
        ),
        throwsA(isA<ConfigurationFailure>()),
      );
    });

    test(
      'accepts valid HTTPS production URL and normalizes trailing slashes',
      () {
        final config = AppConfig.validated(
          environmentRaw: 'production',
          apiBaseUrlRaw: 'https://API.Example.com///',
        );

        expect(config.environment, AppEnvironment.production);
        expect(config.apiBaseUrl.toString(), 'https://api.example.com');
        expect(config.enableHttpLogging, isFalse);

        final loginUri = config.buildApiUri('auth/login');
        final streamUri = config.buildApiUri(
          '/api/playback/stream/dRAtNrGk',
          queryParameters: {'quality': '320', 'st': 'ticket'},
        );

        expect(loginUri.toString(), 'https://api.example.com/api/auth/login/');
        expect(
          streamUri.toString(),
          'https://api.example.com/api/playback/stream/dRAtNrGk/?quality=320&st=ticket',
        );
      },
    );
  });
}
