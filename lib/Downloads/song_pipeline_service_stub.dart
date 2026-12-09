import 'package:flutter/foundation.dart';

class Picture {
  const Picture({required this.mimeType, required this.data});

  final String mimeType;
  final Uint8List data;
}

class SongPipelineService {
  Never _unsupported() => throw UnsupportedError(
    'Native file download and metadata tagging are not supported on Web.',
  );

  Future<String> downloadToTemp(String url, String filename) async =>
      _unsupported();

  Future<Picture?> fetchArtworkBytes(String? imageurl) async => _unsupported();

  Future<void> tagfile({
    required String title,
    required String artist,
    required String album,
    required String albumartist,
    required String filePath,
    required String genre,
    int? track,
    int? totaltrack,
    required Picture? artworkBytes,
    int? year,
  }) async => _unsupported();

  Future<String> saveToDownloads(String filePath) async => _unsupported();

  Future<String> writeLrcToTemp({
    required String title,
    required String lrcContent,
  }) async => _unsupported();

  Future<String> saveLrcToMusicFolder(String tempLrcPath) async =>
      _unsupported();

  Future<String> processSong({
    required String audioUrl,
    required String filename,
    required String title,
    required String artist,
    required String album,
    required String albumArtist,
    required String genre,
    int? year,
    int? track,
    int? totalTrack,
    required String artworkUrl,
  }) async => _unsupported();
}

int? parseYear(String? year) {
  if (year == null || year.isEmpty) return null;

  final match = RegExp(r'\d{4}').firstMatch(year);
  if (match == null) return null;

  return int.tryParse(match.group(0)!);
}
