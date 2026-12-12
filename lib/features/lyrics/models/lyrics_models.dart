import 'package:boycott_subscription/core/network/models/catalog_models.dart';

/// Single time-synced lyric entry from `GET /api/songs/<id>/lyrics/`.
class LyricsLine {
  const LyricsLine({this.timeMs, this.timestamp, required this.text});

  final int? timeMs;
  final String? timestamp;
  final String text;

  factory LyricsLine.fromJson(Map<String, dynamic> json) {
    return LyricsLine(
      timeMs: JsonParsers.asInt(json['time_ms']),
      timestamp: JsonParsers.asString(json['timestamp']),
      text: JsonParsers.asStringOrEmpty(json['text']),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    if (timeMs != null) 'time_ms': timeMs,
    if (timestamp != null) 'timestamp': timestamp,
    'text': text,
  };
}

/// Lyrics payload returned by `GET /api/songs/<provider_song_id>/lyrics/`.
class TrackLyrics {
  const TrackLyrics({
    required this.songId,
    this.title,
    this.source,
    this.synced = false,
    this.instrumental = false,
    this.plainLyrics,
    this.syncedLyrics,
    this.lines = const <LyricsLine>[],
    this.downloadFormat,
    this.extra = const <String, dynamic>{},
  });

  final String songId;
  final String? title;
  final String? source;
  final bool synced;
  final bool instrumental;
  final String? plainLyrics;
  final String? syncedLyrics;
  final List<LyricsLine> lines;
  final String? downloadFormat;
  final Map<String, dynamic> extra;

  factory TrackLyrics.fromJson(Map<String, dynamic> json) {
    final nested = JsonParsers.asMap(json['lyrics']);
    final source = nested ?? json;

    const knownKeys = <String>{
      'song_id',
      'title',
      'source',
      'synced',
      'instrumental',
      'plain_lyrics',
      'synced_lyrics',
      'lines',
      'download_format',
    };
    final extra = Map<String, dynamic>.from(source)
      ..removeWhere((key, _) => knownKeys.contains(key));

    return TrackLyrics(
      songId: JsonParsers.asString(source['song_id']) ?? '',
      title: JsonParsers.asString(source['title']),
      source: JsonParsers.asString(source['source']),
      synced: JsonParsers.asBool(source['synced']) ?? false,
      instrumental: JsonParsers.asBool(source['instrumental']) ?? false,
      plainLyrics: JsonParsers.asString(source['plain_lyrics']),
      syncedLyrics: JsonParsers.asString(source['synced_lyrics']),
      lines: JsonParsers.parseObjectList(source['lines'], LyricsLine.fromJson),
      downloadFormat: JsonParsers.asString(source['download_format']),
      extra: Map<String, dynamic>.unmodifiable(extra),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    ...extra,
    'song_id': songId,
    if (title != null) 'title': title,
    if (source != null) 'source': source,
    'synced': synced,
    'instrumental': instrumental,
    if (plainLyrics != null) 'plain_lyrics': plainLyrics,
    if (syncedLyrics != null) 'synced_lyrics': syncedLyrics,
    'lines': lines.map((line) => line.toJson()).toList(growable: false),
    if (downloadFormat != null) 'download_format': downloadFormat,
  };
}

/// Downloaded `.lrc` or `.txt` attachment from
/// `GET /api/songs/<id>/lyrics/download/` or `GET /api/downloads/<id>/lyrics/`.
class DownloadedLyricsFile {
  const DownloadedLyricsFile({
    required this.content,
    this.filename,
    this.format,
    this.contentType,
  });

  final String content;
  final String? filename;
  final String? format;
  final String? contentType;
}
