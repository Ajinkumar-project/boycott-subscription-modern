import 'dart:convert';
import 'dart:typed_data';

import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/storage/offline_media_storage.dart';
import 'package:hive/hive.dart';

/// Browser-compatible [OfflineMediaStorage] backed by Hive (IndexedDB on Web).
///
/// Explicitly reports [hasNativeFilesystemGuarantees] as `false` because
/// browser IndexedDB storage is origin-scoped and subject to browser quota /
/// eviction rules rather than OS-managed files.
class WebOfflineMediaStorage implements OfflineMediaStorage {
  WebOfflineMediaStorage({
    this.metaBoxName = defaultMetaBoxName,
    this.audioBoxName = defaultAudioBoxName,
    this.lyricsBoxName = defaultLyricsBoxName,
  });

  static const String defaultMetaBoxName = 'boycott_offline_meta';
  static const String defaultAudioBoxName = 'boycott_offline_audio';
  static const String defaultLyricsBoxName = 'boycott_offline_lyrics';

  final String metaBoxName;
  final String audioBoxName;
  final String lyricsBoxName;

  final Map<String, Uint8List> _stagedBuffers = <String, Uint8List>{};

  @override
  bool get isSupported => true;

  @override
  bool get hasNativeFilesystemGuarantees => false;

  Future<Box<dynamic>> _openBox(String name) async {
    if (Hive.isBoxOpen(name)) {
      return Hive.box<dynamic>(name);
    }
    return Hive.openBox<dynamic>(name);
  }

  @override
  Future<OfflineTrackRecord?> getTrack(String providerId) async {
    final safeId = OfflinePathSanitizer.safeTrackId(providerId);
    final metaBox = await _openBox(metaBoxName);
    final raw = metaBox.get(safeId);
    if (raw == null) {
      return null;
    }
    try {
      final decoded = raw is String ? jsonDecode(raw) : raw;
      if (decoded is! Map) {
        return null;
      }
      final record = OfflineTrackRecord.fromJson(
        Map<String, dynamic>.from(decoded),
      );
      final audioBox = await _openBox(audioBoxName);
      if (!audioBox.containsKey(safeId)) {
        return null;
      }
      return record;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<bool> hasAudio(String providerId) async {
    final safeId = OfflinePathSanitizer.safeTrackId(providerId);
    final audioBox = await _openBox(audioBoxName);
    final metaBox = await _openBox(metaBoxName);
    return audioBox.containsKey(safeId) && metaBox.containsKey(safeId);
  }

  @override
  Future<bool> hasTrackByTitle(String title) async {
    return (await resolveAudioLocationByTitle(title)) != null;
  }

  @override
  Future<String?> resolveAudioLocation(String providerId) async {
    final safeId = OfflinePathSanitizer.safeTrackId(providerId);
    final audioBox = await _openBox(audioBoxName);
    final rawBytes = audioBox.get(safeId);
    if (rawBytes is! List<int> || rawBytes.isEmpty) {
      return null;
    }
    final bytes = rawBytes is Uint8List
        ? rawBytes
        : Uint8List.fromList(rawBytes);
    final meta = await getTrack(providerId);
    final mimeType = _mimeTypeFor(meta?.container);
    return Uri.dataFromBytes(bytes, mimeType: mimeType).toString();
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
          track.baseFilename?.trim().toLowerCase() == normalizedTitle) {
        return resolveAudioLocation(track.providerId);
      }
    }
    return null;
  }

  @override
  Future<String?> readLyrics(String providerId) async {
    final safeId = OfflinePathSanitizer.safeTrackId(providerId);
    final lyricsBox = await _openBox(lyricsBoxName);
    final raw = lyricsBox.get(safeId);
    if (raw is Map) {
      return raw['content']?.toString();
    }
    return raw?.toString();
  }

  @override
  Future<List<OfflineTrackRecord>> listTracks() async {
    final metaBox = await _openBox(metaBoxName);
    final audioBox = await _openBox(audioBoxName);
    final records = <OfflineTrackRecord>[];
    for (final key in metaBox.keys) {
      final raw = metaBox.get(key);
      if (raw == null) continue;
      try {
        final decoded = raw is String ? jsonDecode(raw) : raw;
        if (decoded is! Map) continue;
        final record = OfflineTrackRecord.fromJson(
          Map<String, dynamic>.from(decoded),
        );
        final safeId = OfflinePathSanitizer.safeTrackId(record.providerId);
        if (audioBox.containsKey(safeId)) {
          records.add(record);
        }
      } catch (_) {
        // Ignore corrupted entries.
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
    final safeId = OfflinePathSanitizer.safeTrackId(providerId);
    final stamp = DateTime.now().microsecondsSinceEpoch;
    return OfflineStageHandle(
      providerId: providerId,
      stagingLocation: 'web-stage://${safeId}_$stamp.part',
      extension: OfflinePathSanitizer.sanitizeSegment(
        extension,
        fallback: 'm4a',
      ),
    );
  }

  @override
  Future<void> writeStagedAudioBytes(
    OfflineStageHandle handle,
    Uint8List bytes,
  ) async {
    _stagedBuffers[handle.stagingLocation] = bytes;
  }

  @override
  Future<OfflineTrackRecord> commitStagedAudio(
    OfflineStageHandle handle, {
    required OfflineTrackMetadata metadata,
    OfflineLyricsPayload? lyrics,
  }) async {
    final bytes = _stagedBuffers.remove(handle.stagingLocation);
    if (bytes == null || bytes.isEmpty) {
      throw const StorageFailure(
        message: 'Staged Web offline audio buffer is missing or empty.',
        code: 'OFFLINE_STAGE_EMPTY',
      );
    }

    try {
      final safeId = OfflinePathSanitizer.safeTrackId(metadata.providerId);
      final audioBox = await _openBox(audioBoxName);
      final metaBox = await _openBox(metaBoxName);
      await audioBox.put(safeId, bytes);

      String? lyricsLocation;
      OfflineLyricsFormat? lyricsFormat;
      if (lyrics != null && lyrics.content.isNotEmpty) {
        await saveLyricsSidecar(metadata.providerId, lyrics);
        lyricsLocation = 'indexeddb://$lyricsBoxName/$safeId';
        lyricsFormat = lyrics.format;
      }

      final now = DateTime.now().toUtc();
      final record = OfflineTrackRecord(
        providerId: metadata.providerId,
        title: metadata.title,
        audioLocation: 'indexeddb://$audioBoxName/$safeId',
        lyricsLocation: lyricsLocation,
        lyricsFormat: lyricsFormat,
        quality: metadata.quality,
        fileSizeBytes: bytes.length,
        artist: metadata.artist,
        album: metadata.album,
        artworkUrl: metadata.artworkUrl,
        durationSeconds: metadata.durationSeconds,
        ownerUserId: metadata.ownerUserId,
        container: metadata.container,
        codec: metadata.codec,
        baseFilename: metadata.baseFilename ?? metadata.title,
        createdAt: metadata.createdAt ?? now,
        updatedAt: metadata.updatedAt ?? now,
        isPersistentFile: false,
      );

      await metaBox.put(safeId, jsonEncode(record.toJson()));
      return record;
    } catch (error) {
      if (error is AppFailure) rethrow;
      throw _mapWebStorageError(error);
    }
  }

  @override
  Future<void> abortStagedAudio(OfflineStageHandle handle) async {
    _stagedBuffers.remove(handle.stagingLocation);
  }

  @override
  Future<void> saveLyricsSidecar(
    String providerId,
    OfflineLyricsPayload lyrics,
  ) async {
    final safeId = OfflinePathSanitizer.safeTrackId(providerId);
    final lyricsBox = await _openBox(lyricsBoxName);
    await lyricsBox.put(safeId, <String, dynamic>{
      'format': lyrics.format.extension,
      'content': lyrics.content,
    });

    final existing = await getTrack(providerId);
    if (existing != null) {
      final metaBox = await _openBox(metaBoxName);
      final updated = existing.copyWith(
        lyricsLocation: 'indexeddb://$lyricsBoxName/$safeId',
        lyricsFormat: lyrics.format,
        updatedAt: DateTime.now().toUtc(),
      );
      await metaBox.put(safeId, jsonEncode(updated.toJson()));
    }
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

    final safeId = OfflinePathSanitizer.safeTrackId(providerId);
    final updated = existing.copyWith(
      title: cleanedTitle,
      baseFilename: cleanedTitle,
      updatedAt: DateTime.now().toUtc(),
    );
    final metaBox = await _openBox(metaBoxName);
    await metaBox.put(safeId, jsonEncode(updated.toJson()));
    return updated;
  }

  @override
  Future<void> deleteTrackMedia(String providerId) async {
    final safeId = OfflinePathSanitizer.safeTrackId(providerId);
    final audioBox = await _openBox(audioBoxName);
    final metaBox = await _openBox(metaBoxName);
    final lyricsBox = await _openBox(lyricsBoxName);
    await audioBox.delete(safeId);
    await metaBox.delete(safeId);
    await lyricsBox.delete(safeId);
  }

  @override
  Future<int> computeTotalSizeBytes() async {
    final audioBox = await _openBox(audioBoxName);
    final lyricsBox = await _openBox(lyricsBoxName);
    var total = 0;
    for (final key in audioBox.keys) {
      final bytes = audioBox.get(key);
      if (bytes is List<int>) {
        total += bytes.length;
      }
    }
    for (final key in lyricsBox.keys) {
      final entry = lyricsBox.get(key);
      if (entry is Map && entry['content'] is String) {
        total += utf8.encode(entry['content'] as String).length;
      } else if (entry is String) {
        total += utf8.encode(entry).length;
      }
    }
    return total;
  }

  @override
  Future<int> cleanupOrphanedStagingFiles() async {
    final count = _stagedBuffers.length;
    _stagedBuffers.clear();
    return count;
  }

  static StorageFailure _mapWebStorageError(Object error) {
    final text = error.toString().toLowerCase();
    final isQuota =
        text.contains('quota') ||
        text.contains('no space') ||
        text.contains('disk full');
    return StorageFailure(
      message: isQuota
          ? 'Browser storage quota exceeded for offline audio.'
          : 'Failed to store offline media in browser storage.',
      code: isQuota ? 'INSUFFICIENT_STORAGE' : 'STORAGE_WRITE_FAILED',
      cause: error,
      isInsufficientSpace: isQuota,
    );
  }

  static String _mimeTypeFor(String? container) {
    final normalized = container?.trim().toLowerCase().replaceFirst(
      RegExp(r'^\.'),
      '',
    );
    return switch (normalized) {
      'mp3' => 'audio/mpeg',
      'flac' => 'audio/flac',
      'ogg' || 'opus' => 'audio/ogg',
      'wav' => 'audio/wav',
      'webm' => 'audio/webm',
      _ => 'audio/mp4',
    };
  }
}

OfflineMediaStorage createPlatformOfflineMediaStorage({
  String? nativeBaseDirectoryPath,
  List<String> legacyDirectories = const <String>[],
}) {
  return WebOfflineMediaStorage();
}
