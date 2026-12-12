import 'package:boycott_subscription/core/network/models/catalog_models.dart';

/// Supported entity categories for `GET /api/search/<type>/`.
enum SearchEntityType {
  songs('songs'),
  albums('albums'),
  artists('artists'),
  playlists('playlists');

  const SearchEntityType(this.pathSegment);
  final String pathSegment;
}

/// Grouped autocomplete suggestions returned by `GET /api/search/suggestions/`.
class SearchSuggestions {
  const SearchSuggestions({
    this.songs = const <NormalizedBrowseItem>[],
    this.albums = const <NormalizedBrowseItem>[],
    this.artists = const <NormalizedBrowseItem>[],
    this.playlists = const <NormalizedBrowseItem>[],
    this.extra = const <String, dynamic>{},
  });

  final List<NormalizedBrowseItem> songs;
  final List<NormalizedBrowseItem> albums;
  final List<NormalizedBrowseItem> artists;
  final List<NormalizedBrowseItem> playlists;
  final Map<String, dynamic> extra;

  bool get isEmpty =>
      songs.isEmpty && albums.isEmpty && artists.isEmpty && playlists.isEmpty;

  factory SearchSuggestions.fromJson(Map<String, dynamic> json) {
    final nested = JsonParsers.asMap(json['suggestions']);
    final source = nested ?? json;

    const knownKeys = <String>{'songs', 'albums', 'artists', 'playlists'};
    final extra = Map<String, dynamic>.from(source)
      ..removeWhere((key, _) => knownKeys.contains(key));

    return SearchSuggestions(
      songs: JsonParsers.parseObjectList(
        source['songs'],
        NormalizedBrowseItem.fromJson,
      ),
      albums: JsonParsers.parseObjectList(
        source['albums'],
        NormalizedBrowseItem.fromJson,
      ),
      artists: JsonParsers.parseObjectList(
        source['artists'],
        NormalizedBrowseItem.fromJson,
      ),
      playlists: JsonParsers.parseObjectList(
        source['playlists'],
        NormalizedBrowseItem.fromJson,
      ),
      extra: Map<String, dynamic>.unmodifiable(extra),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    ...extra,
    'songs': songs.map((s) => s.toJson()).toList(growable: false),
    'albums': albums.map((a) => a.toJson()).toList(growable: false),
    'artists': artists.map((a) => a.toJson()).toList(growable: false),
    'playlists': playlists.map((p) => p.toJson()).toList(growable: false),
  };
}
