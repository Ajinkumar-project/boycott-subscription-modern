import 'package:boycott_subscription/core/config/app_config.dart';
import 'package:boycott_subscription/core/config/environment.dart';
import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AppEnvironment.parse', () {
    test('parses development, staging, and production aliases', () {
      expect(AppEnvironment.parse('dev'), AppEnvironment.development);
      expect(AppEnvironment.parse('DEVELOPMENT'), AppEnvironment.development);
      expect(AppEnvironment.parse('stage'), AppEnvironment.staging);
      expect(AppEnvironment.parse('STAGING'), AppEnvironment.staging);
      expect(AppEnvironment.parse('prod'), AppEnvironment.production);
      expect(AppEnvironment.parse('production'), AppEnvironment.production);
    });

    test('throws ConfigurationFailure on unsupported environment', () {
      expect(
        () => AppEnvironment.parse('qa'),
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
      'requires confirmed HTTPS API_BASE_URL for staging and production',
      () {
        expect(
          () => AppConfig.validated(environmentRaw: 'staging'),
          throwsA(
            isA<ConfigurationFailure>().having(
              (e) => e.code,
              'code',
              'MISSING_API_BASE_URL',
            ),
          ),
        );
        expect(
          () => AppConfig.validated(
            environmentRaw: 'staging',
            apiBaseUrlRaw: 'http://staging.boycottsub.example',
          ),
          throwsA(
            isA<ConfigurationFailure>().having(
              (e) => e.code,
              'code',
              'INSECURE_STAGING_BASE_URL',
            ),
          ),
        );
        final staging = AppConfig.validated(
          environmentRaw: 'staging',
          apiBaseUrlRaw: 'https://staging.boycottsub.example/',
        );
        expect(staging.environment, AppEnvironment.staging);
        expect(
          staging.apiBaseUrl.toString(),
          'https://staging.boycottsub.example',
        );
        expect(staging.enableHttpLogging, isTrue);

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
      'accepts valid HTTPS production URL, normalizes /api suffix, and resolves paths',
      () {
        final config = AppConfig.validated(
          environmentRaw: 'production',
          apiBaseUrlRaw: 'https://API.Example.com/api///',
        );

        expect(config.environment, AppEnvironment.production);
        expect(config.apiBaseUrl.toString(), 'https://api.example.com');
        expect(config.enableHttpLogging, isFalse);

        final loginUri = config.buildApiUri('auth/login');
        final streamUri = config.buildApiUri(
          '/api/playback/stream/dRAtNrGk',
          queryParameters: {'quality': '320', 'st': 'ticket'},
        );
        final resolvedRelative = config.resolveUrl(
          '/api/playback/stream/dRAtNrGk/?quality=320&st=ticket',
        );

        expect(loginUri.toString(), 'https://api.example.com/api/auth/login/');
        expect(
          streamUri.toString(),
          'https://api.example.com/api/playback/stream/dRAtNrGk/?quality=320&st=ticket',
        );
        expect(
          resolvedRelative.toString(),
          'https://api.example.com/api/playback/stream/dRAtNrGk/?quality=320&st=ticket',
        );
      },
    );
  });
}
