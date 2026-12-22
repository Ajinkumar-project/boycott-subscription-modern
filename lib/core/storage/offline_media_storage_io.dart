import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/storage/offline_media_storage.dart';
import 'package:path_provider/path_provider.dart';

/// Native OS filesystem implementation of [OfflineMediaStorage].
///
/// Stores audio, `.lrc`/`.txt` lyrics sidecars, `.metadata.json` manifests, and
/// `.part` staging files inside `<app_support>/offline_media/` while also
/// performing non-destructive read-only discovery against legacy external
/// `/storage/emulated/0/Download/Boycott Music` tracks.
class NativeOfflineMediaStorage implements OfflineMediaStorage {
  NativeOfflineMediaStorage({
    String? baseDirectoryPath,
    List<String> legacyDirectories = const <String>[
      '/storage/emulated/0/Download/Boycott Music',
    ],
  }) : _explicitBaseDirectoryPath = baseDirectoryPath,
       _legacyDirectories = List<String>.unmodifiable(legacyDirectories);

  final String? _explicitBaseDirectoryPath;
  final List<String> _legacyDirectories;
  Directory? _cachedBaseDir;

  @override
  bool get isSupported => true;

  @override
  bool get hasNativeFilesystemGuarantees => true;

  Future<Directory> _baseDir() async {
    if (_cachedBaseDir != null) {
      return _cachedBaseDir!;
    }
    final Directory dir;
    if (_explicitBaseDirectoryPath != null &&
        _explicitBaseDirectoryPath.trim().isNotEmpty) {
      dir = Directory(_explicitBaseDirectoryPath);
    } else {
      final supportDir = await getApplicationSupportDirectory();
      dir = Directory('${supportDir.path}/offline_media');
    }
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    _cachedBaseDir = dir;
    return dir;
  }

  Future<Directory> _subDir(String name) async {
    final base = await _baseDir();
    final sub = Directory('${base.path}/$name');
    if (!await sub.exists()) {
      await sub.create(recursive: true);
    }
    return sub;
  }

  Future<File> _metadataFile(String providerId) async {
    final metaDir = await _subDir('metadata');
    final safeId = OfflinePathSanitizer.safeTrackId(providerId);
    return File('${metaDir.path}/$safeId.metadata.json');
  }

  @override
  Future<OfflineTrackRecord?> getTrack(String providerId) async {
    final file = await _metadataFile(providerId);
    if (!await file.exists()) {
      return null;
    }
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) {
        return null;
      }
      final record = OfflineTrackRecord.fromJson(
        Map<String, dynamic>.from(decoded),
      );
      if (record.audioLocation.isEmpty ||
          !await File(record.audioLocation).exists()) {
        return null;
      }
      return record;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<bool> hasAudio(String providerId) async {
    final record = await getTrack(providerId);
    if (record == null) {
      return false;
    }
    return File(record.audioLocation).exists();
  }

  @override
  Future<bool> hasTrackByTitle(String title) async {
    return (await resolveAudioLocationByTitle(title)) != null;
  }

  @override
  Future<String?> resolveAudioLocation(String providerId) async {
    final record = await getTrack(providerId);
    if (record == null) {
      return null;
    }
    final file = File(record.audioLocation);
    return await file.exists() ? file.path : null;
  }

  @override
  Future<String?> resolveAudioLocationByTitle(String title) async {
    final normalizedTitle = title.trim().toLowerCase();
    if (normalizedTitle.isEmpty) {
      return null;
    }

    final tracks = await listTracks();
    for (final track in tracks) {
      if (track.title.trim().toLowerCase() == normalizedTitle ||
          (track.baseFilename?.trim().toLowerCase() == normalizedTitle)) {
        if (await File(track.audioLocation).exists()) {
          return track.audioLocation;
        }
      }
    }

    // Non-destructive read-only fallback discovery for legacy Boycott Music downloads.
    final safeTitle = OfflinePathSanitizer.sanitizeSegment(title).toLowerCase();
    for (final legacyPath in _legacyDirectories) {
      final dir = Directory(legacyPath);
      try {
        if (!await dir.exists()) {
          continue;
        }
        await for (final entity in dir.list(followLinks: false)) {
          if (entity is! File) continue;
          final name = _basename(entity.path).toLowerCase();
          if (name == '$normalizedTitle.m4a' || name == '$safeTitle.m4a') {
            return entity.path;
          }
        }
      } catch (_) {
        // Ignore permission/OS errors on legacy external folders gracefully.
      }
    }

    return null;
  }

  @override
  Future<String?> readLyrics(String providerId) async {
    final record = await getTrack(providerId);
    if (record?.lyricsLocation != null) {
      final file = File(record!.lyricsLocation!);
      if (await file.exists()) {
        return file.readAsString();
      }
    }

    final lyricsDir = await _subDir('lyrics');
    final safeId = OfflinePathSanitizer.safeTrackId(providerId);
    for (final format in OfflineLyricsFormat.values) {
      final candidate = File('${lyricsDir.path}/$safeId.${format.extension}');
      if (await candidate.exists()) {
        return candidate.readAsString();
      }
    }
    return null;
  }

  @override
  Future<List<OfflineTrackRecord>> listTracks() async {
    final metaDir = await _subDir('metadata');
    final records = <OfflineTrackRecord>[];
    await for (final entity in metaDir.list(followLinks: false)) {
      if (entity is! File || !entity.path.endsWith('.metadata.json')) {
        continue;
      }
      try {
        final decoded = jsonDecode(await entity.readAsString());
        if (decoded is! Map) continue;
        final record = OfflineTrackRecord.fromJson(
          Map<String, dynamic>.from(decoded),
        );
        if (record.audioLocation.isNotEmpty &&
            await File(record.audioLocation).exists()) {
          records.add(record);
        }
      } catch (_) {
        // Skip corrupt metadata manifest without crashing listing.
      }
    }
    records.sort((a, b) {
      final bTime = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      final aTime = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      return bTime.compareTo(aTime);
    });
    return List<OfflineTrackRecord>.unmodifiable(records);
  }

  @override
  Future<OfflineStageHandle> beginStagedAudio(
    String providerId, {
    String extension = 'm4a',
  }) async {
    final stagingDir = await _subDir('staging');
    final safeId = OfflinePathSanitizer.safeTrackId(providerId);
    final cleanExt = OfflinePathSanitizer.sanitizeSegment(
      extension,
      fallback: 'm4a',
    );
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final stagePath = '${stagingDir.path}/${safeId}_$stamp.part';
    return OfflineStageHandle(
      providerId: providerId,
      stagingLocation: stagePath,
      extension: cleanExt,
    );
  }

  @override
  Future<void> writeStagedAudioBytes(
    OfflineStageHandle handle,
    Uint8List bytes,
  ) async {
    try {
      final stageFile = File(handle.stagingLocation);
      if (!await stageFile.parent.exists()) {
        await stageFile.parent.create(recursive: true);
      }
      await stageFile.writeAsBytes(bytes, flush: true);
    } on FileSystemException catch (error) {
      await _safeDeletePath(handle.stagingLocation);
      throw _mapFileSystemException(
        error,
        fallbackMessage: 'Failed to write offline audio bytes to disk.',
      );
    }
  }

  @override
  Future<OfflineTrackRecord> commitStagedAudio(
    OfflineStageHandle handle, {
    required OfflineTrackMetadata metadata,
    OfflineLyricsPayload? lyrics,
  }) async {
    final stageFile = File(handle.stagingLocation);
    if (!await stageFile.exists()) {
      throw const StorageFailure(
        message: 'Staged offline audio file does not exist.',
        code: 'OFFLINE_STAGE_MISSING',
      );
    }

    final sizeBytes = await stageFile.length();
    if (sizeBytes <= 0) {
      await abortStagedAudio(handle);
      throw const StorageFailure(
        message: 'Staged offline audio file is empty.',
        code: 'OFFLINE_STAGE_EMPTY',
      );
    }

    final audioDir = await _subDir('audio');
    final safeId = OfflinePathSanitizer.safeTrackId(metadata.providerId);
    final ext = OfflinePathSanitizer.sanitizeSegment(
      metadata.container,
      fallback: handle.extension,
    );
    final finalAudioFile = File('${audioDir.path}/$safeId.$ext');

    try {
      if (await finalAudioFile.exists()) {
        await finalAudioFile.delete();
      }
      try {
        await stageFile.rename(finalAudioFile.path);
      } on FileSystemException {
        // Cross-device rename fallback: copy then delete .part atomically.
        await stageFile.copy(finalAudioFile.path);
        await stageFile.delete();
      }

      String? lyricsPath;
      OfflineLyricsFormat? lyricsFormat;
      if (lyrics != null && lyrics.content.isNotEmpty) {
        final savedLyrics = await _writeLyricsSidecarInternal(
          metadata.providerId,
          lyrics,
        );
        lyricsPath = savedLyrics.path;
        lyricsFormat = lyrics.format;
      }

      final now = DateTime.now().toUtc();
      final record = OfflineTrackRecord(
        providerId: metadata.providerId,
        title: metadata.title,
        audioLocation: finalAudioFile.path,
        lyricsLocation: lyricsPath,
        lyricsFormat: lyricsFormat,
        quality: metadata.quality,
        fileSizeBytes: await finalAudioFile.length(),
        artist: metadata.artist,
        album: metadata.album,
        artworkUrl: metadata.artworkUrl,
        durationSeconds: metadata.durationSeconds,
        ownerUserId: metadata.ownerUserId,
        container: ext,
        codec: metadata.codec,
        baseFilename: metadata.baseFilename ?? metadata.title,
        createdAt: metadata.createdAt ?? now,
        updatedAt: metadata.updatedAt ?? now,
        isPersistentFile: true,
      );

      final metaFile = await _metadataFile(metadata.providerId);
      await metaFile.writeAsString(jsonEncode(record.toJson()), flush: true);
      return record;
    } on FileSystemException catch (error) {
      await _safeDeletePath(handle.stagingLocation);
      throw _mapFileSystemException(
        error,
        fallbackMessage: 'Failed to finalize offline track on disk.',
      );
    }
  }

  @override
  Future<void> abortStagedAudio(OfflineStageHandle handle) async {
    final stageFile = File(handle.stagingLocation);
    if (await stageFile.exists()) {
      await stageFile.delete();
    }
  }

  @override
  Future<void> saveLyricsSidecar(
    String providerId,
    OfflineLyricsPayload lyrics,
  ) async {
    final lyricsFile = await _writeLyricsSidecarInternal(providerId, lyrics);
    final existing = await getTrack(providerId);
    if (existing != null) {
      final updated = existing.copyWith(
        lyricsLocation: lyricsFile.path,
        lyricsFormat: lyrics.format,
        updatedAt: DateTime.now().toUtc(),
      );
      final metaFile = await _metadataFile(providerId);
      await metaFile.writeAsString(jsonEncode(updated.toJson()), flush: true);
    }
  }

  Future<File> _writeLyricsSidecarInternal(
    String providerId,
    OfflineLyricsPayload lyrics,
  ) async {
    final lyricsDir = await _subDir('lyrics');
    final safeId = OfflinePathSanitizer.safeTrackId(providerId);
    for (final candidateFormat in OfflineLyricsFormat.values) {
      if (candidateFormat != lyrics.format) {
        final oldFile = File(
          '${lyricsDir.path}/$safeId.${candidateFormat.extension}',
        );
        if (await oldFile.exists()) {
          await oldFile.delete();
        }
      }
    }
    final target = File('${lyricsDir.path}/$safeId.${lyrics.format.extension}');
    await target.writeAsString(lyrics.content, flush: true);
    return target;
  }

  @override
  Future<OfflineTrackRecord> renameTrack(
    String providerId,
    String newTitle,
  ) async {
    final cleanedTitle = newTitle.trim();
    if (cleanedTitle.isEmpty) {
      throw const ValidationFailure(
        message: 'Track title must not be empty.',
        code: 'VALIDATION_ERROR',
        statusCode: 400,
      );
    }

    final existing = await getTrack(providerId);
    if (existing == null) {
      throw NotFoundFailure(
        message: 'Offline track "$providerId" was not found.',
        code: 'NOT_FOUND',
        statusCode: 404,
      );
    }

    final updated = existing.copyWith(
      title: cleanedTitle,
      baseFilename: cleanedTitle,
      updatedAt: DateTime.now().toUtc(),
    );
    final metaFile = await _metadataFile(providerId);
    await metaFile.writeAsString(jsonEncode(updated.toJson()), flush: true);
    return updated;
  }

  /// Persists public MediaStore export URIs and filename on the local track
  /// manifest so subsequent exports verify and skip duplicates cleanly.
  Future<OfflineTrackRecord?> updateExportMetadata(
    String providerId, {
    required String exportedAudioUri,
    String? exportedLyricsUri,
    String? exportedFilename,
    String? exportedLyricsRelativePath,
  }) async {
    final existing = await getTrack(providerId);
    if (existing == null) {
      return null;
    }
    final updated = existing.copyWith(
      exportedAudioUri: exportedAudioUri,
      exportedLyricsUri: exportedLyricsUri,
      exportedFilename: exportedFilename,
      exportedLyricsRelativePath: exportedLyricsRelativePath,
      updatedAt: DateTime.now().toUtc(),
    );
    final metaFile = await _metadataFile(providerId);
    await metaFile.writeAsString(jsonEncode(updated.toJson()), flush: true);
    return updated;
  }

  @override
  Future<void> deleteTrackMedia(String providerId) async {
    final existing = await getTrack(providerId);
    if (existing != null) {
      final audioFile = File(existing.audioLocation);
      if (await audioFile.exists()) {
        await audioFile.delete();
      }
      if (existing.lyricsLocation != null) {
        final lyricsFile = File(existing.lyricsLocation!);
        if (await lyricsFile.exists()) {
          await lyricsFile.delete();
        }
      }
    }

    final safeId = OfflinePathSanitizer.safeTrackId(providerId);
    final audioDir = await _subDir('audio');
    await for (final entity in audioDir.list(followLinks: false)) {
      if (entity is File && _basename(entity.path).startsWith('$safeId.')) {
        await entity.delete();
      }
    }

    final lyricsDir = await _subDir('lyrics');
    for (final format in OfflineLyricsFormat.values) {
      final candidate = File('${lyricsDir.path}/$safeId.${format.extension}');
      if (await candidate.exists()) {
        await candidate.delete();
      }
    }

    final metaFile = await _metadataFile(providerId);
    if (await metaFile.exists()) {
      await metaFile.delete();
    }
  }

  @override
  Future<int> computeTotalSizeBytes() async {
    var total = 0;
    for (final folder in const <String>['audio', 'lyrics']) {
      final dir = await _subDir(folder);
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is File) {
          total += await entity.length();
        }
      }
    }
    return total;
  }

  @override
  Future<int> cleanupOrphanedStagingFiles() async {
    final stagingDir = await _subDir('staging');
    var removed = 0;
    await for (final entity in stagingDir.list(followLinks: false)) {
      if (entity is File) {
        await entity.delete();
        removed++;
      }
    }
    return removed;
  }

  static Future<void> _safeDeletePath(String path) async {
    try {
      final file = File(path);
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {
      // Best-effort staging cleanup.
    }
  }

  static StorageFailure _mapFileSystemException(
    FileSystemException error, {
    required String fallbackMessage,
  }) {
    final osCode = error.osError?.errorCode;
    final combined = '${error.message} ${error.osError?.message ?? ''}'
        .toLowerCase();
    final isNoSpace =
        osCode == 28 ||
        osCode == 112 ||
        combined.contains('no space') ||
        combined.contains('disk full') ||
        combined.contains('not enough space') ||
        combined.contains('quota');
    if (isNoSpace) {
      return StorageFailure(
        message: 'Insufficient device storage to save this track offline.',
        code: 'INSUFFICIENT_STORAGE',
        cause: error,
        isInsufficientSpace: true,
      );
    }
    return StorageFailure(
      message: error.osError?.message.trim().isNotEmpty == true
          ? '$fallbackMessage (${error.osError!.message.trim()})'
          : fallbackMessage,
      code: 'STORAGE_WRITE_FAILED',
      cause: error,
    );
  }

  static String _basename(String path) {
    final normalized = path.replaceAll('\\', '/');
    final idx = normalized.lastIndexOf('/');
    return idx >= 0 ? normalized.substring(idx + 1) : normalized;
  }
}

OfflineMediaStorage createPlatformOfflineMediaStorage({
  String? nativeBaseDirectoryPath,
  List<String> legacyDirectories = const <String>[
    '/storage/emulated/0/Download/Boycott Music',
  ],
}) {
  return NativeOfflineMediaStorage(
    baseDirectoryPath: nativeBaseDirectoryPath,
    legacyDirectories: legacyDirectories,
  );
}
