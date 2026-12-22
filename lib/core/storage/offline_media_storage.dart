import 'dart:typed_data';

import 'package:boycott_subscription/core/network/models/catalog_models.dart';

/// Supported sidecar lyrics file formats aligned with
/// `GET /api/songs/<id>/lyrics/download/` and `/api/downloads/<id>/lyrics/`.
enum OfflineLyricsFormat {
  lrc('lrc'),
  txt('txt');

  const OfflineLyricsFormat(this.extension);
  final String extension;

  static OfflineLyricsFormat? tryParse(String? value) {
    final normalized = value?.trim().toLowerCase();
    if (normalized == 'lrc') return OfflineLyricsFormat.lrc;
    if (normalized == 'txt') return OfflineLyricsFormat.txt;
    return null;
  }
}

/// Sanitizes identifiers and user-facing track titles before constructing local
/// storage keys or native file paths.
abstract final class OfflinePathSanitizer {
  static String safeTrackId(String providerId) {
    final sanitized = sanitizeSegment(providerId, fallback: 'track');
    return sanitized;
  }

  static String sanitizeSegment(String raw, {String fallback = 'track'}) {
    var cleaned = raw.trim();
    cleaned = cleaned.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]+'), '_');
    cleaned = cleaned.replaceAll(RegExp(r'\.{2,}'), '_');
    cleaned = cleaned.replaceAll(RegExp(r'^_+|_+$'), '');
    if (cleaned.isEmpty || cleaned == '.' || cleaned == '..') {
      return fallback;
    }
    return cleaned;
  }
}

/// Lyrics sidecar payload ready to persist in [OfflineMediaStorage].
class OfflineLyricsPayload {
  const OfflineLyricsPayload({
    required this.content,
    required this.format,
    this.filename,
  });

  final String content;
  final OfflineLyricsFormat format;
  final String? filename;
}

/// Metadata persisted alongside offline audio in `.metadata.json` or Hive.
class OfflineTrackMetadata {
  const OfflineTrackMetadata({
    required this.providerId,
    required this.title,
    this.artist,
    this.album,
    this.artworkUrl,
    this.durationSeconds,
    this.ownerUserId,
    this.quality,
    this.container = 'm4a',
    this.codec,
    this.baseFilename,
    this.createdAt,
    this.updatedAt,
  });

  final String providerId;
  final String title;
  final String? artist;
  final String? album;
  final String? artworkUrl;
  final int? durationSeconds;
  final String? ownerUserId;
  final String? quality;
  final String container;
  final String? codec;
  final String? baseFilename;
  final DateTime? createdAt;
  final DateTime? updatedAt;
}

/// Handle referencing an in-progress `.part` staged audio write prior to commit.
class OfflineStageHandle {
  const OfflineStageHandle({
    required this.providerId,
    required this.stagingLocation,
    this.extension = 'm4a',
  });

  final String providerId;
  final String stagingLocation;
  final String extension;
}

/// Capability-neutral descriptor for locally persisted offline audio and lyrics.
class OfflineTrackRecord {
  const OfflineTrackRecord({
    required this.providerId,
    required this.title,
    required this.audioLocation,
    this.lyricsLocation,
    this.lyricsFormat,
    this.quality,
    this.fileSizeBytes = 0,
    this.artist,
    this.album,
    this.artworkUrl,
    this.durationSeconds,
    this.ownerUserId,
    this.container,
    this.codec,
    this.baseFilename,
    this.createdAt,
    this.updatedAt,
    this.isPersistentFile = true,
    this.exportedAudioUri,
    this.exportedLyricsUri,
    this.exportedFilename,
    this.exportedLyricsRelativePath,
  });

  /// Canonical upstream provider ID (e.g. `dRAtNrGk`).
  final String providerId;
  final String title;

  /// Platform-specific playback URI or file path (filesystem path on native,
  /// IndexedDB/data reference on Web).
  final String audioLocation;
  final String? lyricsLocation;
  final OfflineLyricsFormat? lyricsFormat;
  final String? quality;
  final int fileSizeBytes;
  final String? artist;
  final String? album;
  final String? artworkUrl;
  final int? durationSeconds;
  final String? ownerUserId;
  final String? container;
  final String? codec;
  final String? baseFilename;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final bool isPersistentFile;
  final String? exportedAudioUri;
  final String? exportedLyricsUri;
  final String? exportedFilename;
  final String? exportedLyricsRelativePath;

  bool get isExportedToPublicStorage =>
      exportedAudioUri != null && exportedAudioUri!.trim().isNotEmpty;

  OfflineTrackRecord copyWith({
    String? providerId,
    String? title,
    String? audioLocation,
    String? lyricsLocation,
    OfflineLyricsFormat? lyricsFormat,
    String? quality,
    int? fileSizeBytes,
    String? artist,
    String? album,
    String? artworkUrl,
    int? durationSeconds,
    String? ownerUserId,
    String? container,
    String? codec,
    String? baseFilename,
    DateTime? createdAt,
    DateTime? updatedAt,
    bool? isPersistentFile,
    String? exportedAudioUri,
    String? exportedLyricsUri,
    String? exportedFilename,
    String? exportedLyricsRelativePath,
  }) {
    return OfflineTrackRecord(
      providerId: providerId ?? this.providerId,
      title: title ?? this.title,
      audioLocation: audioLocation ?? this.audioLocation,
      lyricsLocation: lyricsLocation ?? this.lyricsLocation,
      lyricsFormat: lyricsFormat ?? this.lyricsFormat,
      quality: quality ?? this.quality,
      fileSizeBytes: fileSizeBytes ?? this.fileSizeBytes,
      artist: artist ?? this.artist,
      album: album ?? this.album,
      artworkUrl: artworkUrl ?? this.artworkUrl,
      durationSeconds: durationSeconds ?? this.durationSeconds,
      ownerUserId: ownerUserId ?? this.ownerUserId,
      container: container ?? this.container,
      codec: codec ?? this.codec,
      baseFilename: baseFilename ?? this.baseFilename,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      isPersistentFile: isPersistentFile ?? this.isPersistentFile,
      exportedAudioUri: exportedAudioUri ?? this.exportedAudioUri,
      exportedLyricsUri: exportedLyricsUri ?? this.exportedLyricsUri,
      exportedFilename: exportedFilename ?? this.exportedFilename,
      exportedLyricsRelativePath:
          exportedLyricsRelativePath ?? this.exportedLyricsRelativePath,
    );
  }

  factory OfflineTrackRecord.fromJson(Map<String, dynamic> json) {
    return OfflineTrackRecord(
      providerId: JsonParsers.asString(json['provider_id']) ?? '',
      title: JsonParsers.asString(json['title']) ?? '',
      audioLocation: JsonParsers.asString(json['audio_location']) ?? '',
      lyricsLocation: JsonParsers.asString(json['lyrics_location']),
      lyricsFormat: OfflineLyricsFormat.tryParse(
        JsonParsers.asString(json['lyrics_format']),
      ),
      quality: JsonParsers.asString(json['quality']),
      fileSizeBytes: JsonParsers.asInt(json['file_size_bytes']) ?? 0,
      artist: JsonParsers.asString(json['artist']),
      album: JsonParsers.asString(json['album']),
      artworkUrl: JsonParsers.asString(json['artwork_url']),
      durationSeconds: JsonParsers.asInt(json['duration_seconds']),
      ownerUserId: JsonParsers.asString(json['owner_user_id']),
      container: JsonParsers.asString(json['container']),
      codec: JsonParsers.asString(json['codec']),
      baseFilename: JsonParsers.asString(json['base_filename']),
      createdAt: JsonParsers.asDateTime(json['created_at']),
      updatedAt: JsonParsers.asDateTime(json['updated_at']),
      isPersistentFile: JsonParsers.asBool(json['is_persistent_file']) ?? true,
      exportedAudioUri: JsonParsers.asString(json['exported_audio_uri']),
      exportedLyricsUri: JsonParsers.asString(json['exported_lyrics_uri']),
      exportedFilename: JsonParsers.asString(json['exported_filename']),
      exportedLyricsRelativePath: JsonParsers.asString(
        json['exported_lyrics_relative_path'],
      ),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'provider_id': providerId,
    'title': title,
    'audio_location': audioLocation,
    if (lyricsLocation != null) 'lyrics_location': lyricsLocation,
    if (lyricsFormat != null) 'lyrics_format': lyricsFormat!.extension,
    if (quality != null) 'quality': quality,
    'file_size_bytes': fileSizeBytes,
    if (artist != null) 'artist': artist,
    if (album != null) 'album': album,
    if (artworkUrl != null) 'artwork_url': artworkUrl,
    if (durationSeconds != null) 'duration_seconds': durationSeconds,
    if (ownerUserId != null) 'owner_user_id': ownerUserId,
    if (container != null) 'container': container,
    if (codec != null) 'codec': codec,
    if (baseFilename != null) 'base_filename': baseFilename,
    if (createdAt != null) 'created_at': createdAt!.toIso8601String(),
    if (updatedAt != null) 'updated_at': updatedAt!.toIso8601String(),
    'is_persistent_file': isPersistentFile,
    if (exportedAudioUri != null) 'exported_audio_uri': exportedAudioUri,
    if (exportedLyricsUri != null) 'exported_lyrics_uri': exportedLyricsUri,
    if (exportedFilename != null) 'exported_filename': exportedFilename,
    if (exportedLyricsRelativePath != null)
      'exported_lyrics_relative_path': exportedLyricsRelativePath,
  };
}

/// Boundary for storing and resolving local offline audio files and lyrics
/// sidecars across native filesystems and Web browser storage.
abstract interface class OfflineMediaStorage {
  bool get isSupported;

  /// Indicates whether stored media resides on an OS-managed persistent
  /// filesystem (`true` on Android/iOS/desktop, `false` for browser IndexedDB).
  bool get hasNativeFilesystemGuarantees;

  Future<bool> hasAudio(String providerId);
  Future<bool> hasTrackByTitle(String title);
  Future<OfflineTrackRecord?> getTrack(String providerId);
  Future<String?> resolveAudioLocation(String providerId);
  Future<String?> resolveAudioLocationByTitle(String title);
  Future<String?> readLyrics(String providerId);
  Future<List<OfflineTrackRecord>> listTracks();

  Future<OfflineStageHandle> beginStagedAudio(
    String providerId, {
    String extension = 'm4a',
  });
  Future<void> writeStagedAudioBytes(
    OfflineStageHandle handle,
    Uint8List bytes,
  );
  Future<OfflineTrackRecord> commitStagedAudio(
    OfflineStageHandle handle, {
    required OfflineTrackMetadata metadata,
    OfflineLyricsPayload? lyrics,
  });
  Future<void> abortStagedAudio(OfflineStageHandle handle);

  Future<void> saveLyricsSidecar(
    String providerId,
    OfflineLyricsPayload lyrics,
  );
  Future<OfflineTrackRecord> renameTrack(String providerId, String newTitle);
  Future<void> deleteTrackMedia(String providerId);
  Future<int> computeTotalSizeBytes();
  Future<int> cleanupOrphanedStagingFiles();
}
