import 'package:boycott_subscription/core/config/environment.dart';
import 'package:boycott_subscription/core/constants/api_constants.dart';
import 'package:boycott_subscription/core/errors/app_failure.dart';

/// Centralized, validated application configuration.
///
/// Values are supplied at build time via `--dart-define` /
/// `--dart-define-from-file`:
/// - `APP_ENV`: `development` (default) or `production`
/// - `API_BASE_URL`: Base origin for the Django backend (no trailing `/api/`).
///   In `development`, defaults safely to `http://localhost:8000` when omitted.
///   In `production`, `API_BASE_URL` is strictly required and must use HTTPS.
class AppConfig {
  const AppConfig._({
    required this.environment,
    required this.apiBaseUrl,
    required this.apiPrefix,
    required this.connectTimeout,
    required this.receiveTimeout,
    required this.sendTimeout,
    required this.enableHttpLogging,
  });

  /// Safe local development default matching Django `manage.py runserver`.
  /// For Android emulators, pass `--dart-define=API_BASE_URL=http://10.0.2.2:8000`.
  static const String defaultDevelopmentApiBaseUrl = 'http://localhost:8000';

  static const Set<String> _loopbackHosts = {
    'localhost',
    '127.0.0.1',
    '0.0.0.0',
    '::1',
    '10.0.2.2',
  };

  final AppEnvironment environment;
  final Uri apiBaseUrl;
  final String apiPrefix;
  final Duration connectTimeout;
  final Duration receiveTimeout;
  final Duration sendTimeout;
  final bool enableHttpLogging;

  /// Loads and validates configuration from `--dart-define` environment values.
  factory AppConfig.fromEnvironment() {
    const rawEnv = String.fromEnvironment(
      'APP_ENV',
      defaultValue: 'development',
    );
    const rawBaseUrl = String.fromEnvironment('API_BASE_URL');

    return AppConfig.validated(
      environmentRaw: rawEnv,
      apiBaseUrlRaw: rawBaseUrl,
    );
  }

  /// Constructs and validates configuration from explicit inputs.
  ///
  /// Throws [ConfigurationFailure] when [environmentRaw] or [apiBaseUrlRaw]
  /// is missing or invalid.
  factory AppConfig.validated({
    required String environmentRaw,
    String? apiBaseUrlRaw,
    String apiPrefix = ApiConstants.apiPrefix,
    Duration connectTimeout = const Duration(seconds: 15),
    Duration receiveTimeout = const Duration(seconds: 30),
    Duration sendTimeout = const Duration(seconds: 30),
    bool? enableHttpLogging,
  }) {
    final env = AppEnvironment.parse(environmentRaw);
    final trimmedUrl = apiBaseUrlRaw?.trim() ?? '';

    if ((env.isProduction || env.isStaging) && trimmedUrl.isEmpty) {
      throw ConfigurationFailure(
        message:
            'Missing API_BASE_URL for ${env.name} build. Supply a confirmed HTTPS origin via --dart-define=API_BASE_URL=https://<your-domain>.',
        code: 'MISSING_API_BASE_URL',
      );
    }

    final effectiveUrl = trimmedUrl.isNotEmpty
        ? trimmedUrl
        : defaultDevelopmentApiBaseUrl;

    final normalizedPrefix = _normalizeApiPrefix(apiPrefix);

    final parsedUri = _validateAndNormalizeBaseUrl(
      rawUrl: effectiveUrl,
      environment: env,
      apiPrefix: normalizedPrefix,
    );

    return AppConfig._(
      environment: env,
      apiBaseUrl: parsedUri,
      apiPrefix: normalizedPrefix,
      connectTimeout: connectTimeout,
      receiveTimeout: receiveTimeout,
      sendTimeout: sendTimeout,
      enableHttpLogging: enableHttpLogging ?? !env.isProduction,
    );
  }

  /// Resolves an API endpoint path against [apiBaseUrl] and [apiPrefix],
  /// enforcing the backend trailing-slash requirement on path endpoints.
  Uri buildApiUri(String endpointPath, {Map<String, String>? queryParameters}) {
    var cleanPath = endpointPath.trim();
    if (cleanPath.isEmpty) {
      throw const ConfigurationFailure(
        message: 'API endpoint path must not be empty.',
        code: 'INVALID_ENDPOINT_PATH',
      );
    }

    if (!cleanPath.startsWith('/')) {
      cleanPath = '/$cleanPath';
    }

    final prefixWithoutTrailing = apiPrefix.endsWith('/')
        ? apiPrefix.substring(0, apiPrefix.length - 1)
        : apiPrefix;

    if (!cleanPath.startsWith('$prefixWithoutTrailing/') &&
        cleanPath != prefixWithoutTrailing) {
      cleanPath = '$prefixWithoutTrailing$cleanPath';
    }

    if (!cleanPath.endsWith('/')) {
      cleanPath = '$cleanPath/';
    }

    final basePath = apiBaseUrl.path == '/' ? '' : apiBaseUrl.path;
    return apiBaseUrl.replace(
      path: '$basePath$cleanPath',
      queryParameters: (queryParameters == null || queryParameters.isEmpty)
          ? null
          : queryParameters,
    );
  }

  /// Resolves a backend-supplied relative path (e.g., `/api/playback/stream/...?st=...`)
  /// or absolute HTTP(S) URL against [apiBaseUrl] without altering query parameters.
  Uri resolveUrl(String pathOrUrl) {
    final trimmed = pathOrUrl.trim();
    if (trimmed.isEmpty) {
      throw const ConfigurationFailure(
        message: 'URL path must not be empty.',
        code: 'INVALID_ENDPOINT_PATH',
      );
    }

    final parsed = Uri.tryParse(trimmed);
    if (parsed == null) {
      throw ConfigurationFailure(
        message: 'Malformed URL "$pathOrUrl".',
        code: 'INVALID_ENDPOINT_PATH',
      );
    }

    if (parsed.hasScheme) {
      final scheme = parsed.scheme.toLowerCase();
      if (scheme != 'http' && scheme != 'https') {
        throw ConfigurationFailure(
          message: 'Unsupported URL scheme "$scheme".',
          code: 'INVALID_API_BASE_URL_SCHEME',
        );
      }
      return parsed;
    }

    final origin = apiBaseUrl.replace(path: '');
    return origin.resolveUri(parsed);
  }

  static Uri _validateAndNormalizeBaseUrl({
    required String rawUrl,
    required AppEnvironment environment,
    required String apiPrefix,
  }) {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null || !uri.hasScheme || uri.host.trim().isEmpty) {
      throw ConfigurationFailure(
        message:
            'Invalid API_BASE_URL "$rawUrl". Expected an absolute URL such as "https://api.example.com".',
        code: 'INVALID_API_BASE_URL',
      );
    }

    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https') {
      throw ConfigurationFailure(
        message:
            'Invalid API_BASE_URL scheme "$scheme". Only http and https are supported.',
        code: 'INVALID_API_BASE_URL_SCHEME',
      );
    }

    if (uri.userInfo.isNotEmpty) {
      throw const ConfigurationFailure(
        message:
            'API_BASE_URL must not embed username or password credentials.',
        code: 'CREDENTIALS_IN_BASE_URL',
      );
    }

    if (uri.hasQuery || uri.hasFragment) {
      throw const ConfigurationFailure(
        message: 'API_BASE_URL must not include query parameters or fragments.',
        code: 'INVALID_API_BASE_URL_COMPONENTS',
      );
    }

    if (environment.isProduction) {
      if (scheme != 'https') {
        throw ConfigurationFailure(
          message:
              'Production builds require an HTTPS API_BASE_URL (received "$rawUrl").',
          code: 'INSECURE_PRODUCTION_BASE_URL',
        );
      }

      if (_loopbackHosts.contains(uri.host.toLowerCase())) {
        throw ConfigurationFailure(
          message:
              'Production API_BASE_URL cannot point to a local/loopback host ("${uri.host}").',
          code: 'LOOPBACK_PRODUCTION_BASE_URL',
        );
      }
    } else if (environment.isStaging) {
      if (scheme != 'https') {
        throw ConfigurationFailure(
          message:
              'Staging builds require an HTTPS API_BASE_URL (received "$rawUrl").',
          code: 'INSECURE_STAGING_BASE_URL',
        );
      }
    }

    var normalizedPath = uri.path;
    while (normalizedPath.endsWith('/')) {
      normalizedPath = normalizedPath.substring(0, normalizedPath.length - 1);
    }

    final prefixWithoutTrailing = apiPrefix.endsWith('/')
        ? apiPrefix.substring(0, apiPrefix.length - 1)
        : apiPrefix;
    if (prefixWithoutTrailing.isNotEmpty &&
        normalizedPath.endsWith(prefixWithoutTrailing)) {
      normalizedPath = normalizedPath.substring(
        0,
        normalizedPath.length - prefixWithoutTrailing.length,
      );
    }

    return uri.replace(
      scheme: scheme,
      host: uri.host.toLowerCase(),
      path: normalizedPath,
    );
  }

  static String _normalizeApiPrefix(String prefix) {
    var value = prefix.trim();
    if (value.isEmpty) {
      return '/';
    }
    if (!value.startsWith('/')) {
      value = '/$value';
    }
    if (!value.endsWith('/')) {
      value = '$value/';
    }
    return value;
  }
}
