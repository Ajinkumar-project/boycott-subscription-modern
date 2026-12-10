import 'package:boycott_subscription/core/errors/app_failure.dart';

/// Build-time runtime environment selection for the application.
enum AppEnvironment {
  development,
  staging,
  production;

  bool get isDevelopment => this == AppEnvironment.development;
  bool get isStaging => this == AppEnvironment.staging;
  bool get isProduction => this == AppEnvironment.production;

  /// Parses an environment identifier from `--dart-define=APP_ENV=...`.
  ///
  /// Accepts `development` (`dev`), `staging` (`stage`), and `production` (`prod`).
  static AppEnvironment parse(String raw) {
    final normalized = raw.trim().toLowerCase();
    switch (normalized) {
      case 'dev':
      case 'development':
        return AppEnvironment.development;
      case 'stage':
      case 'staging':
        return AppEnvironment.staging;
      case 'prod':
      case 'production':
        return AppEnvironment.production;
      default:
        throw ConfigurationFailure(
          message:
              'Unsupported APP_ENV "$raw". Expected "development" (or "dev"), "staging" (or "stage"), or "production" (or "prod").',
          code: 'INVALID_APP_ENV',
        );
    }
  }
}
