import 'dart:convert';
import 'dart:typed_data';

/// Sanitizes HTTP headers, URLs, and request/response payloads before logging
/// so credentials, tokens, cookies, and signed stream tickets are never leaked.
abstract final class NetworkLogSanitizer {
  static const String redactedPlaceholder = '[REDACTED]';

  static const Set<String> _sensitiveHeaders = {
    'authorization',
    'cookie',
    'set-cookie',
    'x-csrftoken',
    'x-csrf-token',
    'proxy-authorization',
  };

  static const Set<String> _sensitiveKeys = {
    'password',
    'confirm_password',
    'current_password',
    'new_password',
    'access',
    'access_token',
    'refresh',
    'refresh_token',
    'token',
    'tokens',
    'secret',
    'boycott_refresh',
    'st',
  };

  static const Set<String> _sensitiveQueryParams = {
    'st',
    'token',
    'access',
    'refresh',
    'password',
    'key',
    'secret',
  };

  /// Returns a copy of [headers] with sensitive credential headers redacted.
  static Map<String, dynamic> sanitizeHeaders(Map<String, dynamic> headers) {
    final sanitized = <String, dynamic>{};
    headers.forEach((key, value) {
      if (_sensitiveHeaders.contains(key.toLowerCase())) {
        sanitized[key] = redactedPlaceholder;
      } else {
        sanitized[key] = value;
      }
    });
    return sanitized;
  }

  /// Masks sensitive query parameters (such as `?st=` stream tickets) and
  /// strips any embedded userinfo from [uri].
  static String sanitizeUri(Uri uri) {
    var effective = uri;
    if (effective.userInfo.isNotEmpty) {
      effective = effective.replace(userInfo: '');
    }

    if (effective.queryParametersAll.isEmpty) {
      return effective.toString();
    }

    final maskedParams = <String, dynamic>{};
    effective.queryParametersAll.forEach((key, values) {
      if (_sensitiveQueryParams.contains(key.toLowerCase())) {
        maskedParams[key] = values.map((_) => redactedPlaceholder).toList();
      } else {
        maskedParams[key] = values.length == 1 ? values.first : values;
      }
    });

    return effective.replace(queryParameters: maskedParams).toString();
  }

  /// Recursively redacts sensitive fields from JSON-like payloads or strings.
  static dynamic sanitizePayload(dynamic data) {
    if (data == null) {
      return null;
    }
    if (data is Map) {
      final result = <String, dynamic>{};
      data.forEach((rawKey, value) {
        final key = rawKey.toString();
        final lower = key.toLowerCase();
        if (_sensitiveKeys.contains(lower)) {
          result[key] = redactedPlaceholder;
        } else if (lower == 'stream_url' && value is String) {
          final parsed = Uri.tryParse(value);
          result[key] = parsed != null
              ? sanitizeUri(parsed)
              : redactedPlaceholder;
        } else {
          result[key] = sanitizePayload(value);
        }
      });
      return result;
    }
    if (data is Uint8List) {
      return '[BINARY ${data.length} bytes]';
    }
    if (data is List<int>) {
      return '[BINARY ${data.length} bytes]';
    }
    if (data is List) {
      return data.map(sanitizePayload).toList(growable: false);
    }
    if (data is String) {
      final trimmed = data.trim();
      if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
        try {
          final decoded = jsonDecode(trimmed);
          return jsonEncode(sanitizePayload(decoded));
        } catch (_) {
          // Fall through to query/bearer pattern redaction.
        }
      }
      return _redactRawString(data);
    }
    return data.toString();
  }

  static String _redactRawString(String raw) {
    var result = raw.replaceAll(
      RegExp(r'Bearer\s+[A-Za-z0-9\-._~+/]+=*', caseSensitive: false),
      'Bearer $redactedPlaceholder',
    );
    for (final param in _sensitiveQueryParams) {
      result = result.replaceAll(
        RegExp('([?&]$param=)[^&\\s]+', caseSensitive: false),
        '\$1$redactedPlaceholder',
      );
    }
    return result;
  }
}
