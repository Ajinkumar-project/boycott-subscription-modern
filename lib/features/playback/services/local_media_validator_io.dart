import 'dart:io';

/// Verifies whether [location] points to a readable, non-empty local audio file
/// on native filesystems without throwing or modifying the file.
Future<bool> isLocalAudioReadable(String location) async {
  final trimmed = location.trim();
  if (trimmed.isEmpty) {
    return false;
  }

  final parsed = Uri.tryParse(trimmed);
  if (parsed != null && parsed.scheme == 'data') {
    return trimmed.contains(',');
  }

  final filePath = (parsed != null && parsed.scheme == 'file')
      ? parsed.toFilePath()
      : trimmed;

  final file = File(filePath);
  try {
    if (!await file.exists()) {
      return false;
    }
    final length = await file.length();
    if (length <= 0) {
      return false;
    }
    final raf = await file.open(mode: FileMode.read);
    try {
      final header = await raf.read(16);
      return header.isNotEmpty;
    } finally {
      await raf.close();
    }
  } catch (_) {
    return false;
  }
}

/// Converts a verified local audio file path or URI into a playback [Uri].
Uri toPlayableLocalUri(String location) {
  final trimmed = location.trim();
  final parsed = Uri.tryParse(trimmed);
  if (parsed != null &&
      (parsed.scheme == 'file' ||
          parsed.scheme == 'data' ||
          parsed.scheme == 'http' ||
          parsed.scheme == 'https')) {
    return parsed;
  }
  return Uri.file(trimmed);
}
