import 'package:boycott_subscription/core/errors/app_failure.dart';

/// Shared JSON decoding and coercion utilities for backend REST payloads.
abstract final class JsonParsers {
  static Map<String, dynamic> requireMap(
    dynamic value, {
    String context = 'response',
  }) {
    if (value is Map<String, dynamic>) {
      return value;
    }
    if (value is Map) {
      return Map<String, dynamic>.from(value);
    }
    throw UnexpectedFailure(
      message: 'Expected a JSON object for $context.',
      code: 'INVALID_RESPONSE_FORMAT',
    );
  }

  static Map<String, dynamic>? asMap(dynamic value) {
    if (value is Map<String, dynamic>) {
      return value;
    }
    if (value is Map) {
      return Map<String, dynamic>.from(value);
    }
    return null;
  }

  static List<Map<String, dynamic>> asMapList(dynamic value) {
    if (value is! List) {
      return const <Map<String, dynamic>>[];
    }
    final items = <Map<String, dynamic>>[];
    for (final entry in value) {
      if (entry is Map) {
        items.add(Map<String, dynamic>.from(entry));
      }
    }
    return List<Map<String, dynamic>>.unmodifiable(items);
  }

  static String? asString(dynamic value) {
    if (value == null) return null;
    final text = value.toString().trim();
    return text.isEmpty ? null : text;
  }

  static String asStringOrEmpty(dynamic value) {
    if (value == null) return '';
    return value.toString();
  }

  static String requireNonEmptyString(
    dynamic value, {
    required String fieldName,
  }) {
    final parsed = asString(value);
    if (parsed == null) {
      throw UnexpectedFailure(
        message: 'Response field "$fieldName" is missing or empty.',
        code: 'INVALID_RESPONSE_FORMAT',
      );
    }
    return parsed;
  }

  static int? asInt(dynamic value) {
    if (value == null) return null;
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value.trim());
    return null;
  }

  static double? asDouble(dynamic value) {
    if (value == null) return null;
    if (value is double) return value;
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value.trim());
    return null;
  }

  static bool? asBool(dynamic value) {
    if (value == null) return null;
    if (value is bool) return value;
    if (value is int) {
      if (value == 1) return true;
      if (value == 0) return false;
      return null;
    }
    if (value is String) {
      final normalized = value.trim().toLowerCase();
      if (normalized == 'true' || normalized == '1') return true;
      if (normalized == 'false' || normalized == '0') return false;
    }
    return null;
  }

  static DateTime? asDateTime(dynamic value) {
    final text = asString(value);
    if (text == null) return null;
    return DateTime.tryParse(text);
  }

  static List<String> asStringList(dynamic value) {
    if (value is! List) {
      return const <String>[];
    }
    final items = <String>[];
    for (final entry in value) {
      final parsed = asString(entry);
      if (parsed != null) {
        items.add(parsed);
      }
    }
    return List<String>.unmodifiable(items);
  }

  static List<num> asNumList(dynamic value) {
    if (value is! List) {
      return const <num>[];
    }
    final items = <num>[];
    for (final entry in value) {
      if (entry is num) {
        items.add(entry);
      } else if (entry is String) {
        final parsed = num.tryParse(entry.trim());
        if (parsed != null) {
          items.add(parsed);
        }
      }
    }
    return List<num>.unmodifiable(items);
  }

  static Map<String, String> asStringMap(dynamic value) {
    if (value is! Map) {
      return const <String, String>{};
    }
    final map = <String, String>{};
    value.forEach((rawKey, rawValue) {
      final key = asString(rawKey);
      if (key != null && rawValue != null) {
        map[key] = rawValue.toString();
      }
    });
    return Map<String, String>.unmodifiable(map);
  }

  static List<T> parseObjectList<T>(
    dynamic value,
    T Function(Map<String, dynamic> json) parser,
  ) {
    final maps = asMapList(value);
    return List<T>.unmodifiable(maps.map(parser));
  }

  static String validateNonEmptyId(String rawId, {required String name}) {
    final trimmed = rawId.trim();
    if (trimmed.isEmpty) {
      throw ValidationFailure(
        message: '$name is required.',
        code: 'VALIDATION_ERROR',
        statusCode: 400,
        details: <String, dynamic>{
          name: <String>['$name is required.'],
        },
      );
    }
    return trimmed;
  }
}

/// Compact artist reference embedded inside `NormalizedSong.artists`.
class SongArtistRef {
  const SongArtistRef({required this.id, required this.name});

  final String id;
  final String name;

  factory SongArtistRef.fromJson(Map<String, dynamic> json) {
    return SongArtistRef(
      id: JsonParsers.asString(json['id']) ?? '',
      name: JsonParsers.asString(json['name']) ?? '',
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{'id': id, 'name': name};
}

/// Compact album reference embedded inside `NormalizedSong.album`.
class SongAlbumRef {
  const SongAlbumRef({required this.id, this.urlToken, required this.title});

  final String id;
  final String? urlToken;
  final String title;

  factory SongAlbumRef.fromJson(Map<String, dynamic> json) {
    return SongAlbumRef(
      id: JsonParsers.asString(json['id']) ?? '',
      urlToken: JsonParsers.asString(json['url_token']),
      title: JsonParsers.asString(json['title']) ?? '',
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    if (urlToken != null) 'url_token': urlToken,
    'title': title,
  };
}

/// Canonical normalized song object shared across catalog, home, search,
/// playback, downloads, library, playlists, history, and recommendations.
class NormalizedSong {
  const NormalizedSong({
    required this.id,
    this.provider,
    this.providerId,
    this.urlToken,
    required this.title,
    this.artists = const <SongArtistRef>[],
    this.album,
    this.durationSeconds,
    this.language,
    this.releaseYear,
    this.releaseDate,
    this.label,
    this.artworkUrl,
    this.explicit,
    this.hasLyrics,
    this.supports320kbps,
    this.permaUrl,
    this.extra = const <String, dynamic>{},
  });

  final String id;
  final String? provider;
  final String? providerId;
  final String? urlToken;
  final String title;
  final List<SongArtistRef> artists;
  final SongAlbumRef? album;
  final int? durationSeconds;
  final String? language;
  final String? releaseYear;
  final String? releaseDate;
  final String? label;
  final String? artworkUrl;
  final bool? explicit;
  final bool? hasLyrics;
  final bool? supports320kbps;
  final String? permaUrl;
  final Map<String, dynamic> extra;

  /// Resolves the canonical provider ID when `provider_id` is omitted by
  /// extracting the trailing segment from `jiosaavn:song:<id>`.
  String get effectiveProviderId {
    final direct = providerId?.trim();
    if (direct != null && direct.isNotEmpty) {
      return direct;
    }
    final parts = id.split(':');
    return parts.isNotEmpty ? parts.last : id;
  }

  factory NormalizedSong.fromJson(Map<String, dynamic> json) {
    final rawAlbum = JsonParsers.asMap(json['album']);
    final title = JsonParsers.asString(json['title']) ?? '';
    final id =
        JsonParsers.asString(json['id']) ??
        JsonParsers.asString(json['provider_id']) ??
        '';

    if (id.isEmpty && title.isEmpty) {
      throw const UnexpectedFailure(
        message: 'NormalizedSong payload is missing both id and title.',
        code: 'INVALID_RESPONSE_FORMAT',
      );
    }

    const knownKeys = <String>{
      'id',
      'provider',
      'provider_id',
      'url_token',
      'title',
      'artists',
      'album',
      'duration_seconds',
      'language',
      'release_year',
      'release_date',
      'label',
      'artwork_url',
      'explicit',
      'has_lyrics',
      'supports_320kbps',
      'perma_url',
    };
    final extra = Map<String, dynamic>.from(json)
      ..removeWhere((key, _) => knownKeys.contains(key));

    return NormalizedSong(
      id: id,
      provider: JsonParsers.asString(json['provider']),
      providerId: JsonParsers.asString(json['provider_id']),
      urlToken: JsonParsers.asString(json['url_token']),
      title: title,
      artists: JsonParsers.parseObjectList(
        json['artists'],
        SongArtistRef.fromJson,
      ),
      album: rawAlbum != null ? SongAlbumRef.fromJson(rawAlbum) : null,
      durationSeconds: JsonParsers.asInt(json['duration_seconds']),
      language: JsonParsers.asString(json['language']),
      releaseYear: JsonParsers.asString(json['release_year']),
      releaseDate: JsonParsers.asString(json['release_date']),
      label: JsonParsers.asString(json['label']),
      artworkUrl: JsonParsers.asString(json['artwork_url']),
      explicit: JsonParsers.asBool(json['explicit']),
      hasLyrics: JsonParsers.asBool(json['has_lyrics']),
      supports320kbps: JsonParsers.asBool(json['supports_320kbps']),
      permaUrl: JsonParsers.asString(json['perma_url']),
      extra: Map<String, dynamic>.unmodifiable(extra),
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      ...extra,
      'id': id,
      if (provider != null) 'provider': provider,
      if (providerId != null) 'provider_id': providerId,
      if (urlToken != null) 'url_token': urlToken,
      'title': title,
      'artists': artists.map((a) => a.toJson()).toList(growable: false),
      if (album != null) 'album': album!.toJson(),
      if (durationSeconds != null) 'duration_seconds': durationSeconds,
      if (language != null) 'language': language,
      if (releaseYear != null) 'release_year': releaseYear,
      if (releaseDate != null) 'release_date': releaseDate,
      if (label != null) 'label': label,
      if (artworkUrl != null) 'artwork_url': artworkUrl,
      if (explicit != null) 'explicit': explicit,
      if (hasLyrics != null) 'has_lyrics': hasLyrics,
      if (supports320kbps != null) 'supports_320kbps': supports320kbps,
      if (permaUrl != null) 'perma_url': permaUrl,
    };
  }
}

/// Polymorphic normalized browse/autocomplete item returned by Home, Discovery,
/// and Search Suggestions endpoints.
class NormalizedBrowseItem {
  const NormalizedBrowseItem({
    this.id,
    this.provider,
    this.type,
    this.providerId,
    this.urlToken,
    this.title,
    this.subtitle,
    this.name,
    this.artworkUrl,
    this.language,
    this.year,
    this.explicit,
    this.extra = const <String, dynamic>{},
  });

  final String? id;
  final String? provider;
  final String? type;
  final String? providerId;
  final String? urlToken;
  final String? title;
  final String? subtitle;
  final String? name;
  final String? artworkUrl;
  final String? language;
  final String? year;
  final bool? explicit;
  final Map<String, dynamic> extra;

  String get displayTitle => title ?? name ?? '';

  factory NormalizedBrowseItem.fromJson(Map<String, dynamic> json) {
    const knownKeys = <String>{
      'id',
      'provider',
      'type',
      'provider_id',
      'url_token',
      'title',
      'subtitle',
      'name',
      'artwork_url',
      'language',
      'year',
      'explicit',
    };
    final extra = Map<String, dynamic>.from(json)
      ..removeWhere((key, _) => knownKeys.contains(key));

    return NormalizedBrowseItem(
      id: JsonParsers.asString(json['id']),
      provider: JsonParsers.asString(json['provider']),
      type: JsonParsers.asString(json['type']),
      providerId: JsonParsers.asString(json['provider_id']),
      urlToken: JsonParsers.asString(json['url_token']),
      title: JsonParsers.asString(json['title']),
      subtitle: JsonParsers.asString(json['subtitle']),
      name: JsonParsers.asString(json['name']),
      artworkUrl: JsonParsers.asString(json['artwork_url']),
      language: JsonParsers.asString(json['language']),
      year: JsonParsers.asString(json['year']),
      explicit: JsonParsers.asBool(json['explicit']),
      extra: Map<String, dynamic>.unmodifiable(extra),
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      ...extra,
      if (id != null) 'id': id,
      if (provider != null) 'provider': provider,
      if (type != null) 'type': type,
      if (providerId != null) 'provider_id': providerId,
      if (urlToken != null) 'url_token': urlToken,
      if (title != null) 'title': title,
      if (subtitle != null) 'subtitle': subtitle,
      if (name != null) 'name': name,
      if (artworkUrl != null) 'artwork_url': artworkUrl,
      if (language != null) 'language': language,
      if (year != null) 'year': year,
      if (explicit != null) 'explicit': explicit,
    };
  }
}

/// Normalized album metadata and optional tracklist.
class NormalizedAlbum {
  const NormalizedAlbum({
    required this.id,
    this.provider,
    this.providerId,
    this.urlToken,
    required this.title,
    this.subtitle,
    this.year,
    this.language,
    this.trackCount,
    this.totalDurationSeconds,
    this.artworkUrl,
    this.explicit,
    this.permaUrl,
    this.songs = const <NormalizedSong>[],
    this.extra = const <String, dynamic>{},
  });

  final String id;
  final String? provider;
  final String? providerId;
  final String? urlToken;
  final String title;
  final String? subtitle;
  final String? year;
  final String? language;
  final int? trackCount;
  final int? totalDurationSeconds;
  final String? artworkUrl;
  final bool? explicit;
  final String? permaUrl;
  final List<NormalizedSong> songs;
  final Map<String, dynamic> extra;

  factory NormalizedAlbum.fromJson(Map<String, dynamic> json) {
    const knownKeys = <String>{
      'id',
      'provider',
      'provider_id',
      'url_token',
      'title',
      'subtitle',
      'year',
      'language',
      'track_count',
      'total_duration_seconds',
      'artwork_url',
      'explicit',
      'perma_url',
      'songs',
    };
    final extra = Map<String, dynamic>.from(json)
      ..removeWhere((key, _) => knownKeys.contains(key));

    return NormalizedAlbum(
      id:
          JsonParsers.asString(json['id']) ??
          JsonParsers.asString(json['provider_id']) ??
          JsonParsers.asString(json['url_token']) ??
          '',
      provider: JsonParsers.asString(json['provider']),
      providerId: JsonParsers.asString(json['provider_id']),
      urlToken: JsonParsers.asString(json['url_token']),
      title: JsonParsers.asString(json['title']) ?? '',
      subtitle: JsonParsers.asString(json['subtitle']),
      year: JsonParsers.asString(json['year']),
      language: JsonParsers.asString(json['language']),
      trackCount: JsonParsers.asInt(json['track_count']),
      totalDurationSeconds: JsonParsers.asInt(json['total_duration_seconds']),
      artworkUrl: JsonParsers.asString(json['artwork_url']),
      explicit: JsonParsers.asBool(json['explicit']),
      permaUrl: JsonParsers.asString(json['perma_url']),
      songs: JsonParsers.parseObjectList(
        json['songs'],
        NormalizedSong.fromJson,
      ),
      extra: Map<String, dynamic>.unmodifiable(extra),
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      ...extra,
      'id': id,
      if (provider != null) 'provider': provider,
      if (providerId != null) 'provider_id': providerId,
      if (urlToken != null) 'url_token': urlToken,
      'title': title,
      if (subtitle != null) 'subtitle': subtitle,
      if (year != null) 'year': year,
      if (language != null) 'language': language,
      if (trackCount != null) 'track_count': trackCount,
      if (totalDurationSeconds != null)
        'total_duration_seconds': totalDurationSeconds,
      if (artworkUrl != null) 'artwork_url': artworkUrl,
      if (explicit != null) 'explicit': explicit,
      if (permaUrl != null) 'perma_url': permaUrl,
      if (songs.isNotEmpty)
        'songs': songs.map((s) => s.toJson()).toList(growable: false),
    };
  }
}

/// Normalized artist profile, top songs, and top albums.
class NormalizedArtist {
  const NormalizedArtist({
    required this.id,
    this.provider,
    this.providerId,
    this.urlToken,
    required this.name,
    this.followerCount,
    this.bio,
    this.artworkUrl,
    this.topSongs = const <NormalizedSong>[],
    this.topSongsTotal,
    this.topAlbums = const <NormalizedAlbum>[],
    this.extra = const <String, dynamic>{},
  });

  final String id;
  final String? provider;
  final String? providerId;
  final String? urlToken;
  final String name;
  final int? followerCount;
  final String? bio;
  final String? artworkUrl;
  final List<NormalizedSong> topSongs;
  final int? topSongsTotal;
  final List<NormalizedAlbum> topAlbums;
  final Map<String, dynamic> extra;

  factory NormalizedArtist.fromJson(Map<String, dynamic> json) {
    const knownKeys = <String>{
      'id',
      'provider',
      'provider_id',
      'url_token',
      'name',
      'follower_count',
      'bio',
      'artwork_url',
      'top_songs',
      'top_songs_total',
      'top_albums',
    };
    final extra = Map<String, dynamic>.from(json)
      ..removeWhere((key, _) => knownKeys.contains(key));

    return NormalizedArtist(
      id:
          JsonParsers.asString(json['id']) ??
          JsonParsers.asString(json['provider_id']) ??
          JsonParsers.asString(json['url_token']) ??
          '',
      provider: JsonParsers.asString(json['provider']),
      providerId: JsonParsers.asString(json['provider_id']),
      urlToken: JsonParsers.asString(json['url_token']),
      name: JsonParsers.asString(json['name']) ?? '',
      followerCount: JsonParsers.asInt(json['follower_count']),
      bio: JsonParsers.asString(json['bio']),
      artworkUrl: JsonParsers.asString(json['artwork_url']),
      topSongs: JsonParsers.parseObjectList(
        json['top_songs'],
        NormalizedSong.fromJson,
      ),
      topSongsTotal: JsonParsers.asInt(json['top_songs_total']),
      topAlbums: JsonParsers.parseObjectList(
        json['top_albums'],
        NormalizedAlbum.fromJson,
      ),
      extra: Map<String, dynamic>.unmodifiable(extra),
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      ...extra,
      'id': id,
      if (provider != null) 'provider': provider,
      if (providerId != null) 'provider_id': providerId,
      if (urlToken != null) 'url_token': urlToken,
      'name': name,
      if (followerCount != null) 'follower_count': followerCount,
      if (bio != null) 'bio': bio,
      if (artworkUrl != null) 'artwork_url': artworkUrl,
      if (topSongs.isNotEmpty)
        'top_songs': topSongs.map((s) => s.toJson()).toList(growable: false),
      if (topSongsTotal != null) 'top_songs_total': topSongsTotal,
      if (topAlbums.isNotEmpty)
        'top_albums': topAlbums.map((a) => a.toJson()).toList(growable: false),
    };
  }
}

/// Normalized curated/provider playlist and its tracklist.
class NormalizedPlaylist {
  const NormalizedPlaylist({
    required this.id,
    this.provider,
    this.providerId,
    this.urlToken,
    required this.title,
    this.subtitle,
    this.ownerName,
    this.trackCount,
    this.artworkUrl,
    this.language,
    this.songs = const <NormalizedSong>[],
    this.extra = const <String, dynamic>{},
  });

  final String id;
  final String? provider;
  final String? providerId;
  final String? urlToken;
  final String title;
  final String? subtitle;
  final String? ownerName;
  final int? trackCount;
  final String? artworkUrl;
  final String? language;
  final List<NormalizedSong> songs;
  final Map<String, dynamic> extra;

  factory NormalizedPlaylist.fromJson(Map<String, dynamic> json) {
    const knownKeys = <String>{
      'id',
      'provider',
      'provider_id',
      'url_token',
      'title',
      'subtitle',
      'owner_name',
      'track_count',
      'artwork_url',
      'language',
      'songs',
    };
    final extra = Map<String, dynamic>.from(json)
      ..removeWhere((key, _) => knownKeys.contains(key));

    return NormalizedPlaylist(
      id:
          JsonParsers.asString(json['id']) ??
          JsonParsers.asString(json['provider_id']) ??
          JsonParsers.asString(json['url_token']) ??
          '',
      provider: JsonParsers.asString(json['provider']),
      providerId: JsonParsers.asString(json['provider_id']),
      urlToken: JsonParsers.asString(json['url_token']),
      title: JsonParsers.asString(json['title']) ?? '',
      subtitle: JsonParsers.asString(json['subtitle']),
      ownerName: JsonParsers.asString(json['owner_name']),
      trackCount: JsonParsers.asInt(json['track_count']),
      artworkUrl: JsonParsers.asString(json['artwork_url']),
      language: JsonParsers.asString(json['language']),
      songs: JsonParsers.parseObjectList(
        json['songs'],
        NormalizedSong.fromJson,
      ),
      extra: Map<String, dynamic>.unmodifiable(extra),
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      ...extra,
      'id': id,
      if (provider != null) 'provider': provider,
      if (providerId != null) 'provider_id': providerId,
      if (urlToken != null) 'url_token': urlToken,
      'title': title,
      if (subtitle != null) 'subtitle': subtitle,
      if (ownerName != null) 'owner_name': ownerName,
      if (trackCount != null) 'track_count': trackCount,
      if (artworkUrl != null) 'artwork_url': artworkUrl,
      if (language != null) 'language': language,
      if (songs.isNotEmpty)
        'songs': songs.map((s) => s.toJson()).toList(growable: false),
    };
  }
}
