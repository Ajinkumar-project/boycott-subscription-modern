import 'package:boycott_subscription/core/network/models/catalog_models.dart';

/// Qualified listening history item returned by
/// `GET /api/history/recently-played/` and `GET /api/home/` (`personalized.recently_played`).
class HistoryTrackEntry {
  const HistoryTrackEntry({
    this.id,
    this.playedAt,
    this.playedSeconds,
    this.completed,
    this.sourceContext,
    required this.song,
    this.extra = const <String, dynamic>{},
  });

  final int? id;
  final DateTime? playedAt;
  final int? playedSeconds;
  final bool? completed;
  final String? sourceContext;
  final NormalizedSong song;
  final Map<String, dynamic> extra;

  factory HistoryTrackEntry.fromJson(Map<String, dynamic> json) {
    const knownKeys = <String>{
      'id',
      'played_at',
      'played_seconds',
      'completed',
      'source_context',
      'song',
    };
    final nestedSong = JsonParsers.asMap(json['song']);
    final hasWrapperSong = nestedSong != null;
    final extra = Map<String, dynamic>.from(json)
      ..removeWhere((key, _) => knownKeys.contains(key));

    return HistoryTrackEntry(
      id: hasWrapperSong ? JsonParsers.asInt(json['id']) : null,
      playedAt: JsonParsers.asDateTime(json['played_at']),
      playedSeconds: JsonParsers.asInt(json['played_seconds']),
      completed: JsonParsers.asBool(json['completed']),
      sourceContext: JsonParsers.asString(json['source_context']),
      song: NormalizedSong.fromJson(nestedSong ?? json),
      extra: Map<String, dynamic>.unmodifiable(extra),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    ...extra,
    if (id != null) 'id': id,
    if (playedAt != null) 'played_at': playedAt!.toIso8601String(),
    if (playedSeconds != null) 'played_seconds': playedSeconds,
    if (completed != null) 'completed': completed,
    if (sourceContext != null) 'source_context': sourceContext,
    'song': song.toJson(),
  };
}

/// Response from `GET /api/history/recently-played/`.
class RecentlyPlayedResponse {
  const RecentlyPlayedResponse({this.results = const <HistoryTrackEntry>[]});

  final List<HistoryTrackEntry> results;

  factory RecentlyPlayedResponse.fromJson(Map<String, dynamic> json) {
    return RecentlyPlayedResponse(
      results: JsonParsers.parseObjectList(
        json['results'],
        HistoryTrackEntry.fromJson,
      ),
    );
  }
}

/// Response from `DELETE /api/history/`.
class ClearHistoryResponse {
  const ClearHistoryResponse({
    required this.cleared,
    required this.deletedCount,
  });

  final bool cleared;
  final int deletedCount;

  factory ClearHistoryResponse.fromJson(Map<String, dynamic> json) {
    return ClearHistoryResponse(
      cleared: JsonParsers.asBool(json['cleared']) ?? false,
      deletedCount: JsonParsers.asInt(json['deleted_count']) ?? 0,
    );
  }
}
