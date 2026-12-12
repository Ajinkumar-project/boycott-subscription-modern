import 'dart:typed_data';

import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/features/account/models/user_preferences.dart';

/// Playback resolution intent modes accepted by `POST /api/playback/resolve/`.
enum PlaybackResolveMode {
  play('play'),
  preload('preload');

  const PlaybackResolveMode(this.wireValue);
  final String wireValue;
}

/// Request payload for `POST /api/playback/resolve/`.
class PlaybackResolveRequest {
  const PlaybackResolveRequest({
    required this.providerId,
    this.quality,
    this.mode,
  });

  final String providerId;
  final PlaybackQuality? quality;
  final PlaybackResolveMode? mode;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'provider_id': providerId.trim(),
    if (quality != null) 'quality': quality!.wireValue,
    if (mode != null) 'mode': mode!.wireValue,
  };
}

/// Resolved playback metadata and signed stream URL returned by
/// `POST /api/playback/resolve/`.
class PlaybackResolution {
  const PlaybackResolution({
    this.provider,
    required this.providerId,
    required this.streamUrl,
    this.resolvedStreamUri,
    this.availableQualities = const <String>[],
    this.selectedQuality,
    this.codec,
    this.container,
    this.isPreview,
    this.durationSeconds,
    this.song,
    this.extra = const <String, dynamic>{},
  });

  final String? provider;
  final String providerId;

  /// Raw relative or absolute `stream_url` returned by Django (e.g.
  /// `/api/playback/stream/dRAtNrGk/?quality=320&st=<signed_token>`).
  /// Never modify query parameters on this value.
  final String streamUrl;

  /// [streamUrl] resolved against `ApiConfig.apiBaseUrl` using `ApiClient.resolveUrl`.
  final Uri? resolvedStreamUri;
  final List<String> availableQualities;
  final String? selectedQuality;
  final String? codec;
  final String? container;
  final bool? isPreview;
  final int? durationSeconds;
  final NormalizedSong? song;
  final Map<String, dynamic> extra;

  PlaybackResolution withResolvedUri(Uri resolvedUri) {
    return PlaybackResolution(
      provider: provider,
      providerId: providerId,
      streamUrl: streamUrl,
      resolvedStreamUri: resolvedUri,
      availableQualities: availableQualities,
      selectedQuality: selectedQuality,
      codec: codec,
      container: container,
      isPreview: isPreview,
      durationSeconds: durationSeconds,
      song: song,
      extra: extra,
    );
  }

  factory PlaybackResolution.fromJson(Map<String, dynamic> json) {
    final nested = JsonParsers.asMap(json['playback']);
    final source = nested ?? json;

    const knownKeys = <String>{
      'provider',
      'provider_id',
      'stream_url',
      'available_qualities',
      'selected_quality',
      'codec',
      'container',
      'is_preview',
      'duration_seconds',
      'song',
    };
    final extra = Map<String, dynamic>.from(source)
      ..removeWhere((key, _) => knownKeys.contains(key));

    final rawSong = JsonParsers.asMap(source['song']);
    return PlaybackResolution(
      provider: JsonParsers.asString(source['provider']),
      providerId: JsonParsers.asString(source['provider_id']) ?? '',
      streamUrl: JsonParsers.requireNonEmptyString(
        source['stream_url'],
        fieldName: 'stream_url',
      ),
      availableQualities: JsonParsers.asStringList(
        source['available_qualities'],
      ),
      selectedQuality: JsonParsers.asString(source['selected_quality']),
      codec: JsonParsers.asString(source['codec']),
      container: JsonParsers.asString(source['container']),
      isPreview: JsonParsers.asBool(source['is_preview']),
      durationSeconds: JsonParsers.asInt(source['duration_seconds']),
      song: rawSong != null ? NormalizedSong.fromJson(rawSong) : null,
      extra: Map<String, dynamic>.unmodifiable(extra),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    ...extra,
    if (provider != null) 'provider': provider,
    'provider_id': providerId,
    'stream_url': streamUrl,
    'available_qualities': availableQualities,
    if (selectedQuality != null) 'selected_quality': selectedQuality,
    if (codec != null) 'codec': codec,
    if (container != null) 'container': container,
    if (isPreview != null) 'is_preview': isPreview,
    if (durationSeconds != null) 'duration_seconds': durationSeconds,
    if (song != null) 'song': song!.toJson(),
  };
}

/// Request payload for `POST /api/playback/events/` and
/// `POST /api/playback/progress/`.
class PlaybackTelemetryRequest {
  const PlaybackTelemetryRequest({
    required this.sessionId,
    this.song,
    this.providerId,
    this.sourceContext,
    required this.playedSeconds,
    required this.positionSeconds,
    required this.completed,
    required this.skipped,
  });

  final String sessionId;
  final NormalizedSong? song;
  final String? providerId;
  final String? sourceContext;
  final int playedSeconds;
  final int positionSeconds;
  final bool completed;
  final bool skipped;

  Map<String, dynamic> toJson() {
    final trimmedProviderId = providerId?.trim();
    final trimmedContext = sourceContext?.trim();
    return <String, dynamic>{
      'session_id': sessionId.trim(),
      if (song != null) 'song': song!.toJson(),
      if (trimmedProviderId != null && trimmedProviderId.isNotEmpty)
        'provider_id': trimmedProviderId,
      if (trimmedContext != null && trimmedContext.isNotEmpty)
        'source_context': trimmedContext,
      'played_seconds': playedSeconds,
      'position_seconds': positionSeconds,
      'completed': completed,
      'skipped': skipped,
    };
  }
}

/// Server-recorded playback telemetry event returned when recording is active.
class PlaybackEventRecord {
  const PlaybackEventRecord({
    required this.id,
    required this.sessionId,
    this.playedSeconds,
    this.lastPositionSeconds,
    this.completed,
    this.skipped,
    this.qualified,
    this.extra = const <String, dynamic>{},
  });

  final int id;
  final String sessionId;
  final int? playedSeconds;
  final int? lastPositionSeconds;
  final bool? completed;
  final bool? skipped;
  final bool? qualified;
  final Map<String, dynamic> extra;

  factory PlaybackEventRecord.fromJson(Map<String, dynamic> json) {
    const knownKeys = <String>{
      'id',
      'session_id',
      'played_seconds',
      'last_position_seconds',
      'completed',
      'skipped',
      'qualified',
    };
    final extra = Map<String, dynamic>.from(json)
      ..removeWhere((key, _) => knownKeys.contains(key));

    return PlaybackEventRecord(
      id: JsonParsers.asInt(json['id']) ?? 0,
      sessionId: JsonParsers.asString(json['session_id']) ?? '',
      playedSeconds: JsonParsers.asInt(json['played_seconds']),
      lastPositionSeconds: JsonParsers.asInt(json['last_position_seconds']),
      completed: JsonParsers.asBool(json['completed']),
      skipped: JsonParsers.asBool(json['skipped']),
      qualified: JsonParsers.asBool(json['qualified']),
      extra: Map<String, dynamic>.unmodifiable(extra),
    );
  }
}

/// Combined response for `POST /api/playback/events/` and
/// `POST /api/playback/progress/`, handling both recorded events and
/// `{"recorded": false, "reason": "privacy_setting"}`.
class PlaybackTelemetryResponse {
  const PlaybackTelemetryResponse({
    required this.recorded,
    this.reason,
    this.event,
    this.extra = const <String, dynamic>{},
  });

  final bool recorded;
  final String? reason;
  final PlaybackEventRecord? event;
  final Map<String, dynamic> extra;

  factory PlaybackTelemetryResponse.fromJson(Map<String, dynamic> json) {
    final rawEvent = JsonParsers.asMap(json['event']);
    const knownKeys = <String>{'recorded', 'reason', 'event'};
    final extra = Map<String, dynamic>.from(json)
      ..removeWhere((key, _) => knownKeys.contains(key));

    final explicitRecorded = JsonParsers.asBool(json['recorded']);
    return PlaybackTelemetryResponse(
      recorded: explicitRecorded ?? (rawEvent != null),
      reason: JsonParsers.asString(json['reason']),
      event: rawEvent != null ? PlaybackEventRecord.fromJson(rawEvent) : null,
      extra: Map<String, dynamic>.unmodifiable(extra),
    );
  }
}

/// Binary audio response chunk returned from `GET /api/playback/stream/<id>/`.
class StreamAudioChunk {
  const StreamAudioChunk({
    required this.bytes,
    required this.statusCode,
    this.contentType,
    this.contentLength,
    this.contentRange,
    this.acceptRanges,
  });

  final Uint8List bytes;
  final int statusCode;
  final String? contentType;
  final int? contentLength;
  final String? contentRange;
  final String? acceptRanges;
}
