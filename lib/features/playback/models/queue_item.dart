import 'package:boycott_subscription/Models/song_model.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/core/storage/offline_media_storage.dart';
import 'package:boycott_subscription/features/account/models/user_preferences.dart';
import 'package:flutter/foundation.dart';
import 'package:html_unescape/html_unescape.dart';

/// Origin of the active audio payload for a [QueueItem].
enum PlaybackSourceType { remote, offline }

/// Canonical track entry inside the centralized [PlayerBloc] queue.
///
/// Wraps [NormalizedSong] (while providing clean bridges from [OfflineTrackRecord]
/// and legacy [JioSaavnSong] models) without leaking signed `?st=` tickets into
/// persistent storage.
@immutable
class QueueItem {
  const QueueItem({
    required this.providerId,
    required this.song,
    this.sourceType = PlaybackSourceType.remote,
    this.localAudioLocation,
    this.remoteStreamUrl,
    this.resolvedStreamUri,
    this.selectedQuality,
    this.streamResolvedAt,
    this.sourceContext,
  });

  final String providerId;
  final NormalizedSong song;
  final PlaybackSourceType sourceType;
  final String? localAudioLocation;
  final String? remoteStreamUrl;
  final Uri? resolvedStreamUri;
  final PlaybackQuality? selectedQuality;
  final DateTime? streamResolvedAt;
  final String? sourceContext;

  static final HtmlUnescape _unescape = HtmlUnescape();

  String get id => song.id;
  String get title => song.title;

  String get artistDisplay {
    if (song.artists.isEmpty) {
      return '';
    }
    return song.artists
        .map((artist) => artist.name)
        .where((name) => name.isNotEmpty)
        .join(', ');
  }

  String? get albumTitle => song.album?.title;
  String? get artworkUrl => song.artworkUrl;
  String? get language => song.language;
  Duration? get metadataDuration => song.durationSeconds != null
      ? Duration(seconds: song.durationSeconds!)
      : null;

  factory QueueItem.fromNormalizedSong(
    NormalizedSong song, {
    PlaybackSourceType sourceType = PlaybackSourceType.remote,
    String? localAudioLocation,
    PlaybackQuality? quality,
    String? sourceContext,
  }) {
    return QueueItem(
      providerId: song.effectiveProviderId,
      song: song,
      sourceType: sourceType,
      localAudioLocation: localAudioLocation,
      selectedQuality: quality,
      sourceContext: sourceContext,
    );
  }

  factory QueueItem.fromOfflineRecord(
    OfflineTrackRecord record, {
    NormalizedSong? song,
    String? sourceContext,
  }) {
    final normalizedSong =
        song ??
        NormalizedSong(
          id: 'jiosaavn:song:${record.providerId}',
          provider: 'jiosaavn',
          providerId: record.providerId,
          title: record.title,
          artists: record.artist != null && record.artist!.trim().isNotEmpty
              ? <SongArtistRef>[SongArtistRef(id: '', name: record.artist!)]
              : const <SongArtistRef>[],
          album: record.album != null && record.album!.trim().isNotEmpty
              ? SongAlbumRef(id: '', title: record.album!)
              : null,
          durationSeconds: record.durationSeconds,
          artworkUrl: record.artworkUrl,
          hasLyrics: record.lyricsLocation != null,
        );
    return QueueItem(
      providerId: record.providerId,
      song: normalizedSong,
      sourceType: PlaybackSourceType.offline,
      localAudioLocation: record.audioLocation,
      selectedQuality: PlaybackQuality.tryFromWire(record.quality),
      sourceContext: sourceContext ?? 'downloads',
    );
  }

  factory QueueItem.fromLegacySong(
    JioSaavnSong song, {
    PlaybackSourceType sourceType = PlaybackSourceType.remote,
    String? localAudioLocation,
    PlaybackQuality? quality,
    String? sourceContext,
  }) {
    final cleanedTitle = _unescape.convert(song.title).trim();
    final cleanedArtists = _unescape.convert(song.primaryArtists).trim();
    final cleanedAlbum = _unescape.convert(song.album).trim();
    final durationSeconds = int.tryParse(song.duration.trim());
    final upgradedArtwork = _upgradeArtworkUrl(song.image);

    final artistRefs = cleanedArtists.isEmpty
        ? const <SongArtistRef>[]
        : <SongArtistRef>[
            SongArtistRef(id: song.primaryArtistsId, name: cleanedArtists),
          ];

    final normalizedSong = NormalizedSong(
      id: song.id.startsWith('jiosaavn:')
          ? song.id
          : 'jiosaavn:song:${song.id}',
      provider: 'jiosaavn',
      providerId: song.id,
      title: cleanedTitle,
      artists: artistRefs,
      album: cleanedAlbum.isEmpty
          ? null
          : SongAlbumRef(id: song.albumId, title: cleanedAlbum),
      durationSeconds: durationSeconds,
      language: song.language.trim().isEmpty ? null : song.language.trim(),
      releaseYear: song.year.trim().isEmpty ? null : song.year.trim(),
      releaseDate: song.releaseDate.trim().isEmpty
          ? null
          : song.releaseDate.trim(),
      label: song.label.trim().isEmpty ? null : song.label.trim(),
      artworkUrl: upgradedArtwork.isEmpty ? null : upgradedArtwork,
      explicit: song.explicitContent != 0,
      hasLyrics: song.hasLyrics,
      supports320kbps: song.kbps320,
      permaUrl: song.permaUrl.trim().isEmpty ? null : song.permaUrl.trim(),
    );

    return QueueItem(
      providerId: song.id,
      song: normalizedSong,
      sourceType: sourceType,
      localAudioLocation: localAudioLocation,
      selectedQuality: quality,
      sourceContext: sourceContext,
    );
  }

  static String _upgradeArtworkUrl(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return '';
    return trimmed
        .replaceFirst(RegExp(r'^http://'), 'https://')
        .replaceAll(RegExp(r'\d+x\d+'), '500x500');
  }

  QueueItem copyWith({
    String? providerId,
    NormalizedSong? song,
    PlaybackSourceType? sourceType,
    String? localAudioLocation,
    bool clearLocalAudioLocation = false,
    String? remoteStreamUrl,
    bool clearRemoteStreamUrl = false,
    Uri? resolvedStreamUri,
    bool clearResolvedStreamUri = false,
    PlaybackQuality? selectedQuality,
    bool clearSelectedQuality = false,
    DateTime? streamResolvedAt,
    bool clearStreamResolvedAt = false,
    String? sourceContext,
    bool clearSourceContext = false,
  }) {
    return QueueItem(
      providerId: providerId ?? this.providerId,
      song: song ?? this.song,
      sourceType: sourceType ?? this.sourceType,
      localAudioLocation: clearLocalAudioLocation
          ? null
          : (localAudioLocation ?? this.localAudioLocation),
      remoteStreamUrl: clearRemoteStreamUrl
          ? null
          : (remoteStreamUrl ?? this.remoteStreamUrl),
      resolvedStreamUri: clearResolvedStreamUri
          ? null
          : (resolvedStreamUri ?? this.resolvedStreamUri),
      selectedQuality: clearSelectedQuality
          ? null
          : (selectedQuality ?? this.selectedQuality),
      streamResolvedAt: clearStreamResolvedAt
          ? null
          : (streamResolvedAt ?? this.streamResolvedAt),
      sourceContext: clearSourceContext
          ? null
          : (sourceContext ?? this.sourceContext),
    );
  }

  /// Serializes queue metadata for persistence without ever writing signed
  /// `?st=` stream URLs or tokens to disk.
  Map<String, dynamic> toPersistableJson() => <String, dynamic>{
    'provider_id': providerId,
    'song': song.toJson(),
    if (selectedQuality != null) 'selected_quality': selectedQuality!.wireValue,
    if (sourceContext != null) 'source_context': sourceContext,
  };

  factory QueueItem.fromPersistableJson(Map<String, dynamic> json) {
    final rawSong = JsonParsers.requireMap(json['song'], context: 'queueItem');
    final song = NormalizedSong.fromJson(rawSong);
    final providerId =
        JsonParsers.asString(json['provider_id']) ?? song.effectiveProviderId;
    return QueueItem(
      providerId: providerId,
      song: song,
      sourceType: PlaybackSourceType.remote,
      selectedQuality: PlaybackQuality.tryFromWire(
        JsonParsers.asString(json['selected_quality']),
      ),
      sourceContext: JsonParsers.asString(json['source_context']),
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is QueueItem &&
            other.providerId == providerId &&
            other.song.id == song.id &&
            other.song.title == song.title &&
            other.sourceType == sourceType &&
            other.localAudioLocation == localAudioLocation &&
            other.remoteStreamUrl == remoteStreamUrl &&
            other.resolvedStreamUri == resolvedStreamUri &&
            other.selectedQuality == selectedQuality &&
            other.streamResolvedAt == streamResolvedAt &&
            other.sourceContext == sourceContext);
  }

  @override
  int get hashCode => Object.hash(
    providerId,
    song.id,
    song.title,
    sourceType,
    localAudioLocation,
    remoteStreamUrl,
    resolvedStreamUri,
    selectedQuality,
    streamResolvedAt,
    sourceContext,
  );
}
