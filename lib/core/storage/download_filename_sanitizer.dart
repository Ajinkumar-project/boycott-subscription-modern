/// Pure-Dart filename sanitization utility for downloaded audio and `.lrc`
/// lyrics files across Android, iOS, desktop, and Web.
///
/// Cleans escaped quotes, HTML quote entities, filesystem-invalid characters,
/// excessive whitespace (including stray spaces inside parentheses), trailing
/// dots/spaces, and Windows/FAT32 reserved device names without modifying the
/// track title shown in the UI or stored in backend metadata.
abstract final class DownloadFilenameSanitizer {
  static const int defaultMaxLength = 120;

  static const Set<String> _reservedNames = <String>{
    'CON',
    'PRN',
    'AUX',
    'NUL',
    'COM1',
    'COM2',
    'COM3',
    'COM4',
    'COM5',
    'COM6',
    'COM7',
    'COM8',
    'COM9',
    'LPT1',
    'LPT2',
    'LPT3',
    'LPT4',
    'LPT5',
    'LPT6',
    'LPT7',
    'LPT8',
    'LPT9',
  };

  /// Produces a safe, readable base filename (without extension).
  ///
  /// Example: `Ala Bolelo (From "Jailer2 ")` -> `Ala Bolelo (From Jailer2)`.
  static String sanitizeBaseName(
    String raw, {
    String fallback = 'track',
    int maxLength = defaultMaxLength,
  }) {
    final safeFallback = _sanitizeCore(fallback).isNotEmpty
        ? _sanitizeCore(fallback)
        : 'track';

    var cleaned = _sanitizeCore(raw);
    if (cleaned.isEmpty || cleaned == '.' || cleaned == '..') {
      return _enforceMaxLength(safeFallback, maxLength);
    }

    if (_reservedNames.contains(cleaned.toUpperCase())) {
      cleaned = '${cleaned}_track';
    }

    return _enforceMaxLength(cleaned, maxLength, fallback: safeFallback);
  }

  /// Builds a sanitized audio filename preserving the normalized [extension].
  static String buildAudioFilename(
    String rawTitle,
    String extension, {
    String fallback = 'track',
    int maxLength = defaultMaxLength,
  }) {
    final cleanExt = extension
        .trim()
        .toLowerCase()
        .replaceFirst(RegExp(r'^\.+'), '')
        .replaceAll(RegExp(r'[^a-z0-9]+'), '');
    final resolvedExt = cleanExt.isEmpty ? 'm4a' : cleanExt;
    final base = sanitizeBaseName(
      rawTitle,
      fallback: fallback,
      maxLength: maxLength,
    );
    return '$base.$resolvedExt';
  }

  /// Builds a sanitized lyrics sidecar filename matching [buildAudioFilename].
  static String buildLyricsFilename(
    String rawTitle, {
    String extension = 'lrc',
    String fallback = 'track',
    int maxLength = defaultMaxLength,
  }) {
    final cleanExt = extension
        .trim()
        .toLowerCase()
        .replaceFirst(RegExp(r'^\.+'), '')
        .replaceAll(RegExp(r'[^a-z0-9]+'), '');
    final resolvedExt = cleanExt.isEmpty ? 'lrc' : cleanExt;
    final base = sanitizeBaseName(
      rawTitle,
      fallback: fallback,
      maxLength: maxLength,
    );
    return '$base.$resolvedExt';
  }

  /// Returns a collision-free base name relative to [existingFilenames]
  /// (case-insensitive) so unrelated songs with identical sanitized titles
  /// never overwrite each other while audio and `.lrc` stay paired.
  static String resolveUniqueBaseName(
    String baseName,
    Iterable<String> existingFilenames, {
    required String audioExtension,
    String lyricsExtension = 'lrc',
    int maxLength = defaultMaxLength,
  }) {
    final normalizedBase = sanitizeBaseName(baseName, maxLength: maxLength);
    final existingLower = existingFilenames
        .map((name) => name.trim().toLowerCase())
        .where((name) => name.isNotEmpty)
        .toSet();

    final cleanAudioExt = audioExtension.trim().toLowerCase().replaceFirst(
      RegExp(r'^\.+'),
      '',
    );
    final cleanLyricsExt = lyricsExtension.trim().toLowerCase().replaceFirst(
      RegExp(r'^\.+'),
      '',
    );

    bool hasCollision(String candidate) {
      final lower = candidate.toLowerCase();
      return existingLower.contains('$lower.$cleanAudioExt') ||
          existingLower.contains('$lower.$cleanLyricsExt');
    }

    if (!hasCollision(normalizedBase)) {
      return normalizedBase;
    }

    for (var suffixIndex = 2; suffixIndex < 10000; suffixIndex++) {
      final suffix = ' ($suffixIndex)';
      final maxBase = maxLength - suffix.length;
      final truncated = _enforceMaxLength(
        normalizedBase,
        maxBase > 1 ? maxBase : 1,
      );
      final candidate = '$truncated$suffix';
      if (!hasCollision(candidate)) {
        return candidate;
      }
    }

    return '${_enforceMaxLength(normalizedBase, maxLength - 10)} (copy)';
  }

  static String _sanitizeCore(String input) {
    var value = input;

    // Decode common HTML quote/entity sequences without pulling in extra deps.
    value = value
        .replaceAll('&quot;', '')
        .replaceAll('&ldquo;', '')
        .replaceAll('&rdquo;', '')
        .replaceAll('&#34;', '')
        .replaceAll('&#x22;', '')
        .replaceAll('&apos;', "'")
        .replaceAll('&#39;', "'")
        .replaceAll('&#x27;', "'")
        .replaceAll('&amp;', '&');

    // Remove escaped quote sequences such as \" or \\" or \'.
    value = value.replaceAll(RegExp(r'\\+"+'), '');
    value = value.replaceAll(RegExp(r'"+'), '');
    value = value.replaceAll(RegExp('[“”„‟«»]'), '');
    value = value.replaceAll(RegExp(r"\\+'"), "'");
    value = value.replaceAll(RegExp('[‘’]'), "'");

    // Strip control characters and invisible formatting characters.
    value = value.replaceAll(RegExp(r'[\x00-\x1F\x7F]+'), ' ');

    // Replace filesystem-invalid characters with underscores so titles like
    // "Song: One/Demo" remain readable ("Song_ One_Demo").
    value = value.replaceAll(RegExp(r'[\\/:*?<>|]+'), '_');

    // Collapse traversal dot sequences.
    value = value.replaceAll(RegExp(r'\.{2,}'), '_');

    // Collapse repeated underscores and spaces.
    value = value.replaceAll(RegExp(r'_{2,}'), '_');
    value = value.replaceAll(RegExp(r'\s+'), ' ');

    // Remove stray whitespace immediately inside parentheses/brackets, e.g.
    // `(From Jailer2 )` -> `(From Jailer2)`.
    value = value.replaceAll(RegExp(r'\(\s+'), '(');
    value = value.replaceAll(RegExp(r'\s+\)'), ')');
    value = value.replaceAll(RegExp(r'\[\s+'), '[');
    value = value.replaceAll(RegExp(r'\s+\]'), ']');

    // Remove empty parentheses left behind if a quoted token was empty.
    value = value.replaceAll(RegExp(r'\(\s*\)'), '');
    value = value.replaceAll(RegExp(r'\[\s*\]'), '');

    // Normalize whitespace again and trim leading/trailing spaces, dots, and
    // stray replacement underscores.
    value = value.replaceAll(RegExp(r'\s+'), ' ').trim();
    value = value.replaceAll(RegExp(r'^[_\s.]+|[_\s.]+$'), '');

    return value;
  }

  static String _enforceMaxLength(
    String value,
    int maxLength, {
    String fallback = 'track',
  }) {
    final limit = maxLength < 1 ? 1 : maxLength;
    var trimmed = value;
    if (trimmed.length > limit) {
      trimmed = trimmed.substring(0, limit);
    }
    trimmed = trimmed.replaceAll(RegExp(r'^[_\s.]+|[_\s.]+$'), '');
    if (trimmed.isEmpty) {
      return fallback.length > limit ? fallback.substring(0, limit) : fallback;
    }
    return trimmed;
  }
}
