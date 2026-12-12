import 'dart:typed_data';

import 'package:boycott_subscription/core/storage/offline_media_storage.dart';
import 'package:boycott_subscription/core/storage/offline_media_storage_web.dart';
import 'package:dio/dio.dart';

class Picture {
  const Picture({required this.mimeType, required this.data});

  final String mimeType;
  final Uint8List data;
}

class SongPipelineService {
  SongPipelineService({OfflineMediaStorage? offlineStorage, Dio? dio})
    : _offlineStorage = offlineStorage ?? WebOfflineMediaStorage(),
      _dio = dio ?? Dio();

  final OfflineMediaStorage _offlineStorage;
  final Dio _dio;

  OfflineMediaStorage get offlineStorage => _offlineStorage;

  Never _unsupported() => throw UnsupportedError(
    'Native file paths and TagLib metadata tagging are not supported on Web.',
  );

  Future<String> downloadToTemp(
    String url,
    String filename, {
    CancelToken? cancelToken,
    ProgressCallback? onReceiveProgress,
  }) async => _unsupported();

  Future<Picture?> fetchArtworkBytes(
    String? imageurl, {
    CancelToken? cancelToken,
  }) async {
    if (imageurl == null || imageurl.isEmpty) {
      return null;
    }
    final response = await _dio.get<List<int>>(
      imageurl,
      cancelToken: cancelToken,
      options: Options(responseType: ResponseType.bytes),
    );
    final data = response.data;
    if (data == null || data.isEmpty) {
      return null;
    }
    return Picture(
      mimeType: 'image/jpeg',
      data: data is Uint8List ? data : Uint8List.fromList(data),
    );
  }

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
    String? providerId,
  }) async {
    final trimmed = lrcContent.trim();
    if (trimmed.isEmpty || trimmed == 'null') {
      return '';
    }
    final key = (providerId != null && providerId.trim().isNotEmpty)
        ? providerId.trim()
        : OfflinePathSanitizer.safeTrackId(title);
    await _offlineStorage.saveLyricsSidecar(
      key,
      OfflineLyricsPayload(
        content: trimmed,
        format: OfflineLyricsFormat.lrc,
        filename: '${OfflinePathSanitizer.sanitizeSegment(title)}.lrc',
      ),
    );
    return key;
  }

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
    String? providerId,
    CancelToken? cancelToken,
    ProgressCallback? onReceiveProgress,
  }) async {
    final key = (providerId != null && providerId.trim().isNotEmpty)
        ? providerId.trim()
        : OfflinePathSanitizer.safeTrackId(title);

    final existing = await _offlineStorage.resolveAudioLocation(key);
    if (existing != null) {
      return existing;
    }

    final stageHandle = await _offlineStorage.beginStagedAudio(
      key,
      extension: 'm4a',
    );
    try {
      final response = await _dio.get<List<int>>(
        audioUrl,
        cancelToken: cancelToken,
        onReceiveProgress: onReceiveProgress,
        options: Options(responseType: ResponseType.bytes),
      );
      final data = response.data ?? const <int>[];
      final bytes = data is Uint8List ? data : Uint8List.fromList(data);
      await _offlineStorage.writeStagedAudioBytes(stageHandle, bytes);

      final record = await _offlineStorage.commitStagedAudio(
        stageHandle,
        metadata: OfflineTrackMetadata(
          providerId: key,
          title: title,
          artist: artist,
          album: album,
          container: 'm4a',
          baseFilename: OfflinePathSanitizer.sanitizeSegment(filename),
          createdAt: DateTime.now().toUtc(),
        ),
      );
      return record.audioLocation;
    } catch (_) {
      await _offlineStorage.abortStagedAudio(stageHandle);
      rethrow;
    }
  }
}

int? parseYear(String? year) {
  if (year == null || year.isEmpty) return null;

  final match = RegExp(r'\d{4}').firstMatch(year);
  if (match == null) return null;

  return int.tryParse(match.group(0)!);
}
