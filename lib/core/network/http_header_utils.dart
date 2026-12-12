import 'package:dio/dio.dart';

/// Shared HTTP header extraction helpers for attachment filenames and sizes.
abstract final class HttpHeaderUtils {
  /// Parses `filename=` or RFC 5987 `filename*=` from `Content-Disposition`.
  static String? parseAttachmentFilename(Headers headers) {
    final raw = headers.value('content-disposition');
    if (raw == null || raw.trim().isEmpty) {
      return null;
    }

    final extendedMatch = RegExp(
      r'''filename\*\s*=\s*(?:UTF-8|utf-8)?''([^;\r\n]+)''',
    ).firstMatch(raw);
    if (extendedMatch != null) {
      final encoded = extendedMatch.group(1)?.trim();
      if (encoded != null && encoded.isNotEmpty) {
        try {
          return Uri.decodeComponent(encoded);
        } catch (_) {
          return encoded;
        }
      }
    }

    final quotedMatch = RegExp(
      r'''filename\s*=\s*"([^"]+)"''',
      caseSensitive: false,
    ).firstMatch(raw);
    if (quotedMatch != null) {
      final value = quotedMatch.group(1)?.trim();
      if (value != null && value.isNotEmpty) {
        return value;
      }
    }

    final unquotedMatch = RegExp(
      r'''filename\s*=\s*([^;\r\n]+)''',
      caseSensitive: false,
    ).firstMatch(raw);
    if (unquotedMatch != null) {
      final value = unquotedMatch.group(1)?.trim();
      if (value != null && value.isNotEmpty) {
        return value;
      }
    }

    return null;
  }

  /// Parses integer `Content-Length` if present.
  static int? parseContentLength(Headers headers) {
    final raw = headers.value('content-length')?.trim();
    if (raw == null || raw.isEmpty) {
      return null;
    }
    return int.tryParse(raw);
  }
}
