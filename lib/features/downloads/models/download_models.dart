import 'dart:typed_data';

import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/features/account/models/user_preferences.dart';

/// Server `DownloadRecord.status` enum values documented in the backend spec.
enum DownloadStatus {
  queued('queued'),
  downloading('downloading'),
  completed('completed'),
  failed('failed'),
  cancelled('cancelled');

  const DownloadStatus(this.wireValue);
  final String wireValue;

  static DownloadStatus? tryFromWire(String? value) {
    final normalized = value?.trim().toLowerCase();
    if (normalized == null || normalized.isEmpty) {
      return null;
    }
    for (final candidate in DownloadStatus.values) {
      if (candidate.wireValue == normalized) {
        return candidate;
      }
    }
    return null;
  }
}

/// Request payload for `POST /api/downloads/resolve/` and
/// `POST /api/downloads/`.
class DownloadResolveRequest {
  const DownloadResolveRequest({required this.providerId, this.quality});

  final String providerId;
  final PlaybackQuality? quality;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'provider_id': providerId.trim(),
    if (quality != null) 'quality': quality!.wireValue,
  };
}

/// Response payload from `POST /api/downloads/resolve/`.
class DownloadResolveResponse {
  const DownloadResolveResponse({
    required this.permitted,
    this.song,
    this.availableQualities = const <String>[],
    this.candidateQualities = const <String>[],
    this.recommendedQuality,
    this.selectedQuality,
    this.container,
    this.codec,
    this.extra = const <String, dynamic>{},
  });

  final bool permitted;
  final NormalizedSong? song;
  final List<String> availableQualities;
  final List<String> candidateQualities;
  final String? recommendedQuality;
  final String? selectedQuality;
  final String? container;
  final String? codec;
  final Map<String, dynamic> extra;

  factory DownloadResolveResponse.fromJson(Map<String, dynamic> json) {
    const knownKeys = <String>{
      'permitted',
      'song',
      'available_qualities',
      'candidate_qualities',
      'recommended_quality',
      'selected_quality',
      'container',
      'codec',
    };
    final extra = Map<String, dynamic>.from(json)
      ..removeWhere((key, _) => knownKeys.contains(key));

    final rawSong = JsonParsers.asMap(json['song']);
    return DownloadResolveResponse(
      permitted: JsonParsers.asBool(json['permitted']) ?? false,
      song: rawSong != null ? NormalizedSong.fromJson(rawSong) : null,
      availableQualities: JsonParsers.asStringList(json['available_qualities']),
      candidateQualities: JsonParsers.asStringList(json['candidate_qualities']),
      recommendedQuality: JsonParsers.asString(json['recommended_quality']),
      selectedQuality: JsonParsers.asString(json['selected_quality']),
      container: JsonParsers.asString(json['container']),
      codec: JsonParsers.asString(json['codec']),
      extra: Map<String, dynamic>.unmodifiable(extra),
    );
  }
}

/// Server-persisted `DownloadRecord` returned by `/api/downloads/`.
class ServerDownloadRecord {
  const ServerDownloadRecord({
    required this.id,
    this.status,
    this.statusRaw,
    this.actualQuality,
    this.container,
    this.codec,
    this.baseFilename,
    this.lyricsExt,
    this.fileSizeBytes,
    this.createdAt,
    this.completedAt,
    this.song,
    this.extra = const <String, dynamic>{},
  });

  final int id;
  final DownloadStatus? status;
  final String? statusRaw;
  final String? actualQuality;
  final String? container;
  final String? codec;
  final String? baseFilename;
  final String? lyricsExt;
  final int? fileSizeBytes;
  final DateTime? createdAt;
  final DateTime? completedAt;
  final NormalizedSong? song;
  final Map<String, dynamic> extra;

  factory ServerDownloadRecord.fromJson(Map<String, dynamic> json) {
    final nested = JsonParsers.asMap(json['download']);
    final source = nested ?? json;

    const knownKeys = <String>{
      'id',
      'status',
      'actual_quality',
      'container',
      'codec',
      'base_filename',
      'lyrics_ext',
      'file_size_bytes',
      'created_at',
      'completed_at',
      'song',
    };
    final extra = Map<String, dynamic>.from(source)
      ..removeWhere((key, _) => knownKeys.contains(key));

    final rawStatus = JsonParsers.asString(source['status']);
    final rawSong = JsonParsers.asMap(source['song']);

    return ServerDownloadRecord(
      id: JsonParsers.asInt(source['id']) ?? 0,
      status: DownloadStatus.tryFromWire(rawStatus),
      statusRaw: rawStatus,
      actualQuality: JsonParsers.asString(source['actual_quality']),
      container: JsonParsers.asString(source['container']),
      codec: JsonParsers.asString(source['codec']),
      baseFilename: JsonParsers.asString(source['base_filename']),
      lyricsExt: JsonParsers.asString(source['lyrics_ext']),
      fileSizeBytes: JsonParsers.asInt(source['file_size_bytes']),
      createdAt: JsonParsers.asDateTime(source['created_at']),
      completedAt: JsonParsers.asDateTime(source['completed_at']),
      song: rawSong != null ? NormalizedSong.fromJson(rawSong) : null,
      extra: Map<String, dynamic>.unmodifiable(extra),
    );
  }

  Map<String, dynamic> toJson() {
    final resolvedStatus = status?.wireValue ?? statusRaw;
    return <String, dynamic>{
      ...extra,
      'id': id,
      if (resolvedStatus != null) 'status': resolvedStatus,
      if (actualQuality != null) 'actual_quality': actualQuality,
      if (container != null) 'container': container,
      if (codec != null) 'codec': codec,
      if (baseFilename != null) 'base_filename': baseFilename,
      if (lyricsExt != null) 'lyrics_ext': lyricsExt,
      if (fileSizeBytes != null) 'file_size_bytes': fileSizeBytes,
      if (createdAt != null) 'created_at': createdAt!.toIso8601String(),
      if (completedAt != null) 'completed_at': completedAt!.toIso8601String(),
      if (song != null) 'song': song!.toJson(),
    };
  }
}

/// Collection payload returned by `GET /api/downloads/`.
class ServerDownloadsListResponse {
  const ServerDownloadsListResponse({
    this.downloadsEnabled,
    this.totalSizeBytes,
    this.results = const <ServerDownloadRecord>[],
    this.extra = const <String, dynamic>{},
  });

  final bool? downloadsEnabled;
  final int? totalSizeBytes;
  final List<ServerDownloadRecord> results;
  final Map<String, dynamic> extra;

  factory ServerDownloadsListResponse.fromJson(Map<String, dynamic> json) {
    const knownKeys = <String>{
      'downloads_enabled',
      'total_size_bytes',
      'results',
    };
    final extra = Map<String, dynamic>.from(json)
      ..removeWhere((key, _) => knownKeys.contains(key));

    return ServerDownloadsListResponse(
      downloadsEnabled: JsonParsers.asBool(json['downloads_enabled']),
      totalSizeBytes: JsonParsers.asInt(json['total_size_bytes']),
      results: JsonParsers.parseObjectList(
        json['results'],
        ServerDownloadRecord.fromJson,
      ),
      extra: Map<String, dynamic>.unmodifiable(extra),
    );
  }
}

/// Response from `PATCH /api/downloads/<download_id>/`.
class RenameDownloadResponse {
  const RenameDownloadResponse({required this.baseFilename});

  final String baseFilename;

  factory RenameDownloadResponse.fromJson(Map<String, dynamic> json) {
    return RenameDownloadResponse(
      baseFilename: JsonParsers.asString(json['base_filename']) ?? '',
    );
  }
}

/// Generic `{ "deleted": true }` confirmation payload used across DELETE routes.
class DeleteResourceResponse {
  const DeleteResourceResponse({required this.deleted});

  final bool deleted;

  factory DeleteResourceResponse.fromJson(Map<String, dynamic> json) {
    return DeleteResourceResponse(
      deleted: JsonParsers.asBool(json['deleted']) ?? false,
    );
  }
}

/// Downloaded audio file attachment returned by
/// `GET /api/downloads/direct/<id>/` or `GET /api/downloads/<id>/file/`.
class DownloadedBinaryFile {
  const DownloadedBinaryFile({
    required this.bytes,
    this.filename,
    this.contentType,
    this.contentLength,
  });

  final Uint8List bytes;
  final String? filename;
  final String? contentType;
  final int? contentLength;
}
