import 'package:boycott_subscription/core/storage/offline_media_storage.dart';
import 'package:boycott_subscription/core/storage/offline_media_storage_io.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_taglib/flutter_taglib.dart' as taglib;
import 'package:media_store_plus/media_store_plus.dart';
import 'package:path_provider/path_provider.dart';

class Picture {
  const Picture({required this.mimeType, required this.data});

  final String mimeType;
  final Uint8List data;
}

class SongPipelineService {
  SongPipelineService({
    OfflineMediaStorage? offlineStorage,
    Dio? dio,
    MediaStore? mediaStore,
  }) : _offlineStorage = offlineStorage ?? NativeOfflineMediaStorage(),
       _dio = dio ?? Dio(),
       _mediaStore = mediaStore;

  final OfflineMediaStorage _offlineStorage;
  final Dio _dio;
  MediaStore? _mediaStore;

  OfflineMediaStorage get offlineStorage => _offlineStorage;
  MediaStore get _resolvedMediaStore => _mediaStore ??= MediaStore();

  Future<String> downloadToTemp(
    String url,
    String filename, {
    CancelToken? cancelToken,
    ProgressCallback? onReceiveProgress,
  }) async {
    final tempDir = await getTemporaryDirectory();
    final safeName = OfflinePathSanitizer.sanitizeSegment(filename);
    final path = '${tempDir.path}/$safeName.m4a';

    await _dio.download(
      url,
      path,
      cancelToken: cancelToken,
      onReceiveProgress: onReceiveProgress,
      options: Options(
        followRedirects: true,
        receiveTimeout: const Duration(minutes: 5),
        sendTimeout: const Duration(minutes: 5),
      ),
    );

    return path;
  }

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
    final bytes = data is Uint8List ? data : Uint8List.fromList(data);
    return Picture(mimeType: _detectImageMimeType(bytes), data: bytes);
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
  }) async {
    final file = taglib.TagLibFile.open(filePath);
    if (file == null) {
      throw StateError('Failed to open audio file for tagging: $filePath');
    }
    try {
      final properties = Map<String, List<String>>.from(file.properties);
      if (albumartist.isNotEmpty) {
        properties[taglib.TagProperties.albumArtist] = <String>[albumartist];
      }
      if (totaltrack != null && totaltrack > 0) {
        properties[taglib.TagProperties.trackTotal] = <String>['$totaltrack'];
      }
      if (properties.isNotEmpty) {
        file.setProperties(properties);
      }

      file.title = title;
      file.artist = artist;
      file.album = album;
      file.genre = genre;
      if (track != null && track > 0) {
        file.track = track;
      }
      if (year != null && year > 0) {
        file.year = year;
      }
      if (artworkBytes != null && artworkBytes.data.isNotEmpty) {
        file.setCover(data: artworkBytes.data, mimeType: artworkBytes.mimeType);
      }

      if (!file.save()) {
        throw StateError(
          taglib.TagLibFile.lastError ??
              'Failed to save metadata tags for $filePath',
        );
      }
    } finally {
      file.close();
    }
  }

  Future<String> saveToDownloads(String filePath) async {
    final uri = await _resolvedMediaStore.saveFile(
      tempFilePath: filePath,
      dirType: DirType.download,
      dirName: DirName.download,
    );

    return uri.toString();
  }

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
    final record = await _offlineStorage.getTrack(key);
    return record?.lyricsLocation ?? key;
  }

  Future<String> saveLrcToMusicFolder(String tempLrcPath) async {
    final uri = await _resolvedMediaStore.saveFile(
      tempFilePath: tempLrcPath,
      dirType: DirType.download,
      dirName: DirName.download,
      relativePath: 'Boycott Music',
    );

    return uri.toString();
  }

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
    final existingByTitle = await _offlineStorage.resolveAudioLocationByTitle(
      title,
    );
    if (existingByTitle != null) {
      return existingByTitle;
    }

    final stageHandle = await _offlineStorage.beginStagedAudio(
      key,
      extension: 'm4a',
    );
    try {
      await _dio.download(
        audioUrl,
        stageHandle.stagingLocation,
        cancelToken: cancelToken,
        onReceiveProgress: onReceiveProgress,
        options: Options(
          followRedirects: true,
          receiveTimeout: const Duration(minutes: 5),
          sendTimeout: const Duration(minutes: 5),
        ),
      );

      Picture? artwork;
      try {
        artwork = await fetchArtworkBytes(artworkUrl, cancelToken: cancelToken);
      } on DioException catch (e) {
        if (e.type == DioExceptionType.cancel) {
          rethrow;
        }
        // Cover art failure should not block offline audio persistence.
      }

      if (taglib.TagLibFile.isSupported) {
        await tagfile(
          title: title,
          artist: artist,
          album: album,
          albumartist: albumArtist,
          filePath: stageHandle.stagingLocation,
          genre: genre,
          track: track,
          totaltrack: totalTrack,
          artworkBytes: artwork,
          year: year,
        );
      }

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

String _detectImageMimeType(Uint8List bytes) {
  if (bytes.length >= 8 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47) {
    return 'image/png';
  }
  if (bytes.length >= 12 &&
      bytes[0] == 0x52 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46 &&
      bytes[3] == 0x46 &&
      bytes[8] == 0x57 &&
      bytes[9] == 0x45 &&
      bytes[10] == 0x42 &&
      bytes[11] == 0x50) {
    return 'image/webp';
  }
  return 'image/jpeg';
}

int? parseYear(String? year) {
  if (year == null || year.isEmpty) return null;

  final match = RegExp(r'\d{4}').firstMatch(year);
  if (match == null) return null;

  return int.tryParse(match.group(0)!);
}
