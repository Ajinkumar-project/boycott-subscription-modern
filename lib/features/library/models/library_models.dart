import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';

/// Saved favorite track entry returned by `/api/library/` and
/// `/api/library/favorites/`.
class LibraryFavoriteItem {
  const LibraryFavoriteItem({this.id, this.createdAt, required this.song});

  final int? id;
  final DateTime? createdAt;
  final NormalizedSong song;

  factory LibraryFavoriteItem.fromJson(Map<String, dynamic> json) {
    final nested = JsonParsers.asMap(json['favorite']);
    final source = nested ?? json;
    final rawSong = JsonParsers.asMap(source['song']) ?? source;
    return LibraryFavoriteItem(
      id: JsonParsers.asInt(source['id']),
      createdAt: JsonParsers.asDateTime(source['created_at']),
      song: NormalizedSong.fromJson(rawSong),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    if (id != null) 'id': id,
    if (createdAt != null) 'created_at': createdAt!.toIso8601String(),
    'song': song.toJson(),
  };
}

/// Saved album entry returned by `/api/library/` and `/api/library/albums/`.
class LibraryAlbumItem {
  const LibraryAlbumItem({this.id, this.createdAt, required this.album});

  final int? id;
  final DateTime? createdAt;
  final NormalizedAlbum album;

  factory LibraryAlbumItem.fromJson(Map<String, dynamic> json) {
    final nested = JsonParsers.asMap(json['album']);
    final hasEnvelopeKeys =
        json.containsKey('created_at') ||
        (nested != null && nested.containsKey('title'));
    final source = json;
    final rawAlbum = hasEnvelopeKeys ? (nested ?? source) : source;
    return LibraryAlbumItem(
      id: hasEnvelopeKeys ? JsonParsers.asInt(source['id']) : null,
      createdAt: JsonParsers.asDateTime(source['created_at']),
      album: NormalizedAlbum.fromJson(rawAlbum),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    if (id != null) 'id': id,
    if (createdAt != null) 'created_at': createdAt!.toIso8601String(),
    'album': album.toJson(),
  };
}

/// Followed artist entry returned by `/api/library/` and `/api/library/artists/`.
class LibraryArtistItem {
  const LibraryArtistItem({this.id, this.createdAt, required this.artist});

  final int? id;
  final DateTime? createdAt;
  final NormalizedArtist artist;

  factory LibraryArtistItem.fromJson(Map<String, dynamic> json) {
    final nested = JsonParsers.asMap(json['artist']);
    final hasEnvelopeKeys =
        json.containsKey('created_at') ||
        (nested != null && nested.containsKey('name'));
    final rawArtist = hasEnvelopeKeys ? (nested ?? json) : json;
    return LibraryArtistItem(
      id: hasEnvelopeKeys ? JsonParsers.asInt(json['id']) : null,
      createdAt: JsonParsers.asDateTime(json['created_at']),
      artist: NormalizedArtist.fromJson(rawArtist),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    if (id != null) 'id': id,
    if (createdAt != null) 'created_at': createdAt!.toIso8601String(),
    'artist': artist.toJson(),
  };
}

/// Saved provider playlist entry returned by `/api/library/` and
/// `/api/library/provider-playlists/`.
class LibraryProviderPlaylistItem {
  const LibraryProviderPlaylistItem({
    this.id,
    this.createdAt,
    required this.playlist,
  });

  final int? id;
  final DateTime? createdAt;
  final NormalizedPlaylist playlist;

  factory LibraryProviderPlaylistItem.fromJson(Map<String, dynamic> json) {
    final nested =
        JsonParsers.asMap(json['playlist']) ??
        JsonParsers.asMap(json['provider_playlist']);
    final hasEnvelopeKeys =
        json.containsKey('created_at') ||
        (nested != null && nested.containsKey('title'));
    final rawPlaylist = hasEnvelopeKeys ? (nested ?? json) : json;
    return LibraryProviderPlaylistItem(
      id: hasEnvelopeKeys ? JsonParsers.asInt(json['id']) : null,
      createdAt: JsonParsers.asDateTime(json['created_at']),
      playlist: NormalizedPlaylist.fromJson(rawPlaylist),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    if (id != null) 'id': id,
    if (createdAt != null) 'created_at': createdAt!.toIso8601String(),
    'playlist': playlist.toJson(),
  };
}

/// Complete personal library overview returned by `GET /api/library/`.
class LibraryOverviewResponse {
  const LibraryOverviewResponse({
    this.favorites = const <LibraryFavoriteItem>[],
    this.albums = const <LibraryAlbumItem>[],
    this.artists = const <LibraryArtistItem>[],
    this.providerPlaylists = const <LibraryProviderPlaylistItem>[],
    this.extra = const <String, dynamic>{},
  });

  final List<LibraryFavoriteItem> favorites;
  final List<LibraryAlbumItem> albums;
  final List<LibraryArtistItem> artists;
  final List<LibraryProviderPlaylistItem> providerPlaylists;
  final Map<String, dynamic> extra;

  factory LibraryOverviewResponse.fromJson(Map<String, dynamic> json) {
    const knownKeys = <String>{
      'favorites',
      'albums',
      'artists',
      'provider_playlists',
    };
    final extra = Map<String, dynamic>.from(json)
      ..removeWhere((key, _) => knownKeys.contains(key));

    return LibraryOverviewResponse(
      favorites: JsonParsers.parseObjectList(
        json['favorites'],
        LibraryFavoriteItem.fromJson,
      ),
      albums: JsonParsers.parseObjectList(
        json['albums'],
        LibraryAlbumItem.fromJson,
      ),
      artists: JsonParsers.parseObjectList(
        json['artists'],
        LibraryArtistItem.fromJson,
      ),
      providerPlaylists: JsonParsers.parseObjectList(
        json['provider_playlists'],
        LibraryProviderPlaylistItem.fromJson,
      ),
      extra: Map<String, dynamic>.unmodifiable(extra),
    );
  }
}

/// Idempotent save result returned by `POST /api/library/<collection>/`.
class SaveLibraryItemResult<T> {
  const SaveLibraryItemResult({required this.item, required this.alreadySaved});

  final T item;
  final bool alreadySaved;

  static SaveLibraryItemResult<T> fromEnvelope<T>(
    Map<String, dynamic> json, {
    required List<String> candidateKeys,
    required T Function(Map<String, dynamic> itemJson) itemParser,
  }) {
    Map<String, dynamic>? itemMap;
    for (final key in candidateKeys) {
      final candidate = JsonParsers.asMap(json[key]);
      if (candidate != null) {
        itemMap = candidate;
        break;
      }
    }
    itemMap ??= json;

    return SaveLibraryItemResult<T>(
      item: itemParser(itemMap),
      alreadySaved: JsonParsers.asBool(json['already_saved']) ?? false,
    );
  }
}

/// Request payload builder for `POST /api/library/favorites/`.
class SaveFavoriteRequest {
  const SaveFavoriteRequest.byProviderId(this.providerId) : song = null;
  const SaveFavoriteRequest.withSong(NormalizedSong this.song)
    : providerId = null;

  final String? providerId;
  final NormalizedSong? song;

  Map<String, dynamic> toJson() {
    if (song != null) {
      return <String, dynamic>{'song': song!.toJson()};
    }
    return <String, dynamic>{
      'provider_id': JsonParsers.validateNonEmptyId(
        providerId ?? '',
        name: 'provider_id',
      ),
    };
  }
}

/// Request payload builder for `POST /api/library/albums/`.
class SaveAlbumRequest {
  const SaveAlbumRequest.byProviderId(this.providerId) : album = null;
  const SaveAlbumRequest.withAlbum(NormalizedAlbum this.album)
    : providerId = null;

  final String? providerId;
  final NormalizedAlbum? album;

  Map<String, dynamic> toJson() {
    if (album != null) {
      return <String, dynamic>{'album': album!.toJson()};
    }
    return <String, dynamic>{
      'provider_id': JsonParsers.validateNonEmptyId(
        providerId ?? '',
        name: 'provider_id',
      ),
    };
  }
}

/// Request payload builder for `POST /api/library/artists/`.
class SaveArtistRequest {
  const SaveArtistRequest.byProviderId(this.providerId) : artist = null;
  const SaveArtistRequest.withArtist(NormalizedArtist this.artist)
    : providerId = null;

  final String? providerId;
  final NormalizedArtist? artist;

  Map<String, dynamic> toJson() {
    if (artist != null) {
      return <String, dynamic>{'artist': artist!.toJson()};
    }
    return <String, dynamic>{
      'provider_id': JsonParsers.validateNonEmptyId(
        providerId ?? '',
        name: 'provider_id',
      ),
    };
  }
}

/// Request payload builder for `POST /api/library/provider-playlists/`.
class SaveProviderPlaylistRequest {
  const SaveProviderPlaylistRequest.byProviderId(String this.providerId)
    : urlToken = null,
      playlist = null;

  const SaveProviderPlaylistRequest.byUrlToken(String this.urlToken)
    : providerId = null,
      playlist = null;

  const SaveProviderPlaylistRequest.withPlaylist(
    NormalizedPlaylist this.playlist,
  ) : providerId = null,
      urlToken = null;

  final String? providerId;
  final String? urlToken;
  final NormalizedPlaylist? playlist;

  Map<String, dynamic> toJson() {
    if (playlist != null) {
      return <String, dynamic>{'playlist': playlist!.toJson()};
    }
    if (urlToken != null && urlToken!.trim().isNotEmpty) {
      return <String, dynamic>{'url_token': urlToken!.trim()};
    }
    if (providerId != null && providerId!.trim().isNotEmpty) {
      return <String, dynamic>{'provider_id': providerId!.trim()};
    }
    throw const ValidationFailure(
      message: 'provider_id, url_token, or playlist is required.',
      code: 'VALIDATION_ERROR',
      statusCode: 400,
    );
  }
}
