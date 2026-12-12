import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';

/// Visibility choices for user-created playlists.
enum PlaylistVisibility {
  private('private'),
  public('public');

  const PlaylistVisibility(this.wireValue);
  final String wireValue;

  static PlaylistVisibility? tryFromWire(String? value) {
    final normalized = value?.trim().toLowerCase();
    if (normalized == null || normalized.isEmpty) {
      return null;
    }
    for (final candidate in PlaylistVisibility.values) {
      if (candidate.wireValue == normalized) {
        return candidate;
      }
    }
    return null;
  }
}

/// Ordered track entry inside a user playlist (`tracks[]`).
class UserPlaylistTrack {
  const UserPlaylistTrack({
    required this.trackId,
    this.position,
    this.addedAt,
    required this.song,
    this.extra = const <String, dynamic>{},
  });

  final int trackId;
  final int? position;
  final DateTime? addedAt;
  final NormalizedSong song;
  final Map<String, dynamic> extra;

  factory UserPlaylistTrack.fromJson(Map<String, dynamic> json) {
    const knownKeys = <String>{'track_id', 'position', 'added_at', 'song'};
    final extra = Map<String, dynamic>.from(json)
      ..removeWhere((key, _) => knownKeys.contains(key));

    final rawSong = JsonParsers.asMap(json['song']) ?? json;
    return UserPlaylistTrack(
      trackId: JsonParsers.asInt(json['track_id'] ?? json['id']) ?? 0,
      position: JsonParsers.asInt(json['position']),
      addedAt: JsonParsers.asDateTime(json['added_at']),
      song: NormalizedSong.fromJson(rawSong),
      extra: Map<String, dynamic>.unmodifiable(extra),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    ...extra,
    'track_id': trackId,
    if (position != null) 'position': position,
    if (addedAt != null) 'added_at': addedAt!.toIso8601String(),
    'song': song.toJson(),
  };
}

/// User playlist summary and optional tracklist returned by `/api/playlists/`
/// and `/api/home/`.
class UserPlaylist {
  const UserPlaylist({
    required this.id,
    required this.title,
    this.description,
    this.coverImage,
    this.visibility,
    this.visibilityRaw,
    this.trackCount,
    this.createdAt,
    this.updatedAt,
    this.tracks,
    this.extra = const <String, dynamic>{},
  });

  final int id;
  final String title;
  final String? description;
  final String? coverImage;
  final PlaylistVisibility? visibility;
  final String? visibilityRaw;
  final int? trackCount;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final List<UserPlaylistTrack>? tracks;
  final Map<String, dynamic> extra;

  factory UserPlaylist.fromJson(Map<String, dynamic> json) {
    final nested = JsonParsers.asMap(json['playlist']);
    final source = nested ?? json;

    const knownKeys = <String>{
      'id',
      'title',
      'description',
      'cover_image',
      'visibility',
      'track_count',
      'created_at',
      'updated_at',
      'tracks',
    };
    final extra = Map<String, dynamic>.from(source)
      ..removeWhere((key, _) => knownKeys.contains(key));

    final rawVisibility = JsonParsers.asString(source['visibility']);
    return UserPlaylist(
      id: JsonParsers.asInt(source['id']) ?? 0,
      title: JsonParsers.asString(source['title']) ?? '',
      description: source['description']?.toString(),
      coverImage: JsonParsers.asString(source['cover_image']),
      visibility: PlaylistVisibility.tryFromWire(rawVisibility),
      visibilityRaw: rawVisibility,
      trackCount: JsonParsers.asInt(source['track_count']),
      createdAt: JsonParsers.asDateTime(source['created_at']),
      updatedAt: JsonParsers.asDateTime(source['updated_at']),
      tracks: source.containsKey('tracks')
          ? JsonParsers.parseObjectList(
              source['tracks'],
              UserPlaylistTrack.fromJson,
            )
          : null,
      extra: Map<String, dynamic>.unmodifiable(extra),
    );
  }

  Map<String, dynamic> toJson() {
    final resolvedVisibility = visibility?.wireValue ?? visibilityRaw;
    return <String, dynamic>{
      ...extra,
      'id': id,
      'title': title,
      if (description != null) 'description': description,
      if (coverImage != null) 'cover_image': coverImage,
      if (resolvedVisibility != null) 'visibility': resolvedVisibility,
      if (trackCount != null) 'track_count': trackCount,
      if (createdAt != null) 'created_at': createdAt!.toIso8601String(),
      if (updatedAt != null) 'updated_at': updatedAt!.toIso8601String(),
      if (tracks != null)
        'tracks': tracks!.map((t) => t.toJson()).toList(growable: false),
    };
  }
}

/// Request payload for `POST /api/playlists/`.
class CreatePlaylistRequest {
  const CreatePlaylistRequest({
    required this.title,
    this.description,
    this.visibility,
  });

  final String title;
  final String? description;
  final PlaylistVisibility? visibility;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'title': JsonParsers.validateNonEmptyId(title, name: 'title'),
    if (description != null) 'description': description,
    if (visibility != null) 'visibility': visibility!.wireValue,
  };
}

/// Partial update payload for `PATCH /api/playlists/<playlist_id>/`.
class UpdatePlaylistRequest {
  const UpdatePlaylistRequest({this.title, this.description, this.visibility});

  final String? title;
  final String? description;
  final PlaylistVisibility? visibility;

  Map<String, dynamic> toJson() => <String, dynamic>{
    if (title != null) 'title': title!.trim(),
    if (description != null) 'description': description,
    if (visibility != null) 'visibility': visibility!.wireValue,
  };
}

/// Request payload for `POST /api/playlists/<playlist_id>/tracks/`.
class AddPlaylistTracksRequest {
  const AddPlaylistTracksRequest.songs(List<NormalizedSong> this.songs)
    : song = null,
      providerId = null;

  const AddPlaylistTracksRequest.song(NormalizedSong this.song)
    : songs = null,
      providerId = null;

  const AddPlaylistTracksRequest.providerId(String this.providerId)
    : songs = null,
      song = null;

  final List<NormalizedSong>? songs;
  final NormalizedSong? song;
  final String? providerId;

  Map<String, dynamic> toJson() {
    if (songs != null) {
      return <String, dynamic>{
        'songs': songs!.map((s) => s.toJson()).toList(growable: false),
      };
    }
    if (song != null) {
      return <String, dynamic>{'song': song!.toJson()};
    }
    if (providerId != null && providerId!.trim().isNotEmpty) {
      return <String, dynamic>{'provider_id': providerId!.trim()};
    }
    throw const ValidationFailure(
      message: 'songs, song, or provider_id is required.',
      code: 'VALIDATION_ERROR',
      statusCode: 400,
    );
  }
}

/// Response from `POST /api/playlists/<playlist_id>/tracks/`.
class AddPlaylistTracksResult {
  const AddPlaylistTracksResult({
    required this.addedCount,
    required this.playlist,
  });

  final int addedCount;
  final UserPlaylist playlist;

  factory AddPlaylistTracksResult.fromJson(Map<String, dynamic> json) {
    final playlistMap = JsonParsers.asMap(json['playlist']) ?? json;
    return AddPlaylistTracksResult(
      addedCount: JsonParsers.asInt(json['added_count']) ?? 0,
      playlist: UserPlaylist.fromJson(playlistMap),
    );
  }
}

/// Request payload for `PATCH /api/playlists/<playlist_id>/tracks/reorder/`.
class ReorderPlaylistTracksRequest {
  const ReorderPlaylistTracksRequest({required this.trackIds});

  final List<int> trackIds;

  Map<String, dynamic> toJson() => <String, dynamic>{'track_ids': trackIds};
}
