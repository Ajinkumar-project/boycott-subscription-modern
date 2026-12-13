/// Validates Web/non-IO local audio locations (such as `data:` URIs produced by
/// `WebOfflineMediaStorage`) without importing `dart:io`.
Future<bool> isLocalAudioReadable(String location) async {
  final trimmed = location.trim();
  if (trimmed.isEmpty) {
    return false;
  }
  final parsed = Uri.tryParse(trimmed);
  if (parsed == null) {
    return false;
  }
  if (parsed.scheme == 'data') {
    final commaIndex = trimmed.indexOf(',');
    return commaIndex >= 0 && commaIndex + 1 < trimmed.length;
  }
  return parsed.hasScheme &&
      (parsed.scheme == 'blob' ||
          parsed.scheme == 'http' ||
          parsed.scheme == 'https');
}

/// Converts a verified Web/non-IO local audio location into a playback [Uri].
Uri toPlayableLocalUri(String location) {
  return Uri.parse(location.trim());
}
