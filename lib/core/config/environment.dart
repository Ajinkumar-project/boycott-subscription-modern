import 'package:boycott_subscription/core/errors/app_failure.dart';

/// Build-time runtime environment selection for the application.
enum AppEnvironment {
  development,
  production;

  bool get isDevelopment => this == AppEnvironment.development;
  bool get isProduction => this == AppEnvironment.production;

  /// Parses an environment identifier from `--dart-define=APP_ENV=...`.
  ///
  /// Accepts `development` (`dev`) and `production` (`prod`).
  static AppEnvironment parse(String raw) {
    final normalized = raw.trim().toLowerCase();
    switch (normalized) {
      case 'dev':
      case 'development':
        return AppEnvironment.development;
      case 'prod':
      case 'production':
        return AppEnvironment.production;
      default:
        throw ConfigurationFailure(
          message:
              'Unsupported APP_ENV "$raw". Expected "development" (or "dev") or "production" (or "prod").',
          code: 'INVALID_APP_ENV',
        );
    }
  }
}
