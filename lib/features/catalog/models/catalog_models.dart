import 'package:boycott_subscription/core/network/models/catalog_models.dart';

export 'package:boycott_subscription/core/network/models/catalog_models.dart';

/// 0-indexed paginated artist song catalog returned by
/// `GET /api/artists/<provider_artist_id>/songs/?page=0`.
class ArtistSongsPage {
  const ArtistSongsPage({
    required this.artistId,
    required this.page,
    this.total,
    this.songs = const <NormalizedSong>[],
    this.extra = const <String, dynamic>{},
  });

  final String artistId;
  final int page;
  final int? total;
  final List<NormalizedSong> songs;
  final Map<String, dynamic> extra;

  bool get hasMore {
    final totalCount = total;
    if (totalCount == null || songs.isEmpty) {
      return false;
    }
    return (page + 1) * songs.length < totalCount;
  }

  factory ArtistSongsPage.fromJson(Map<String, dynamic> json) {
    const knownKeys = <String>{'artist_id', 'page', 'total', 'songs'};
    final extra = Map<String, dynamic>.from(json)
      ..removeWhere((key, _) => knownKeys.contains(key));

    return ArtistSongsPage(
      artistId: JsonParsers.asString(json['artist_id']) ?? '',
      page: JsonParsers.asInt(json['page']) ?? 0,
      total: JsonParsers.asInt(json['total']),
      songs: JsonParsers.parseObjectList(
        json['songs'],
        NormalizedSong.fromJson,
      ),
      extra: Map<String, dynamic>.unmodifiable(extra),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    ...extra,
    'artist_id': artistId,
    'page': page,
    if (total != null) 'total': total,
    'songs': songs.map((s) => s.toJson()).toList(growable: false),
  };
}
