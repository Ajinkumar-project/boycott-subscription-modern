import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/features/history/models/history_models.dart';
import 'package:boycott_subscription/features/playlists/models/playlist_models.dart';
import 'package:boycott_subscription/features/recommendations/models/recommendation_models.dart';

/// Language selector descriptor returned in `GET /api/home/`.
class SupportedLanguage {
  const SupportedLanguage({required this.code, required this.label});

  final String code;
  final String label;

  factory SupportedLanguage.fromJson(Map<String, dynamic> json) {
    return SupportedLanguage(
      code: JsonParsers.asString(json['code']) ?? '',
      label: JsonParsers.asString(json['label']) ?? '',
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'code': code,
    'label': label,
  };
}

/// Editorial discovery shelves returned under `browse` in `GET /api/home/` and
/// `GET /api/discover/browse/`.
class BrowseModules {
  const BrowseModules({
    this.language,
    this.newTrending = const <NormalizedBrowseItem>[],
    this.charts = const <NormalizedBrowseItem>[],
    this.topPlaylists = const <NormalizedBrowseItem>[],
    this.newAlbums = const <NormalizedBrowseItem>[],
    this.browseDiscover = const <NormalizedBrowseItem>[],
    this.extra = const <String, dynamic>{},
  });

  final String? language;
  final List<NormalizedBrowseItem> newTrending;
  final List<NormalizedBrowseItem> charts;
  final List<NormalizedBrowseItem> topPlaylists;
  final List<NormalizedBrowseItem> newAlbums;
  final List<NormalizedBrowseItem> browseDiscover;
  final Map<String, dynamic> extra;

  factory BrowseModules.fromJson(Map<String, dynamic> json) {
    const knownKeys = <String>{
      'language',
      'new_trending',
      'charts',
      'top_playlists',
      'new_albums',
      'browse_discover',
    };
    final extra = Map<String, dynamic>.from(json)
      ..removeWhere((key, _) => knownKeys.contains(key));

    return BrowseModules(
      language: JsonParsers.asString(json['language']),
      newTrending: JsonParsers.parseObjectList(
        json['new_trending'],
        NormalizedBrowseItem.fromJson,
      ),
      charts: JsonParsers.parseObjectList(
        json['charts'],
        NormalizedBrowseItem.fromJson,
      ),
      topPlaylists: JsonParsers.parseObjectList(
        json['top_playlists'],
        NormalizedBrowseItem.fromJson,
      ),
      newAlbums: JsonParsers.parseObjectList(
        json['new_albums'],
        NormalizedBrowseItem.fromJson,
      ),
      browseDiscover: JsonParsers.parseObjectList(
        json['browse_discover'],
        NormalizedBrowseItem.fromJson,
      ),
      extra: Map<String, dynamic>.unmodifiable(extra),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    ...extra,
    if (language != null) 'language': language,
    'new_trending': newTrending.map((e) => e.toJson()).toList(growable: false),
    'charts': charts.map((e) => e.toJson()).toList(growable: false),
    'top_playlists': topPlaylists
        .map((e) => e.toJson())
        .toList(growable: false),
    'new_albums': newAlbums.map((e) => e.toJson()).toList(growable: false),
    'browse_discover': browseDiscover
        .map((e) => e.toJson())
        .toList(growable: false),
  };
}

/// Personalized user shelves returned under `personalized` in `GET /api/home/`.
class HomePersonalizedShelves {
  const HomePersonalizedShelves({
    this.recentlyPlayed = const <HistoryTrackEntry>[],
    this.recommendedForYou = const <RecommendedTrack>[],
    this.recommendedLabel,
    this.favoriteArtists = const <NormalizedArtist>[],
    this.userPlaylists = const <UserPlaylist>[],
    this.extra = const <String, dynamic>{},
  });

  final List<HistoryTrackEntry> recentlyPlayed;
  final List<RecommendedTrack> recommendedForYou;
  final String? recommendedLabel;
  final List<NormalizedArtist> favoriteArtists;
  final List<UserPlaylist> userPlaylists;
  final Map<String, dynamic> extra;

  factory HomePersonalizedShelves.fromJson(Map<String, dynamic> json) {
    const knownKeys = <String>{
      'recently_played',
      'recommended_for_you',
      'recommended_label',
      'favorite_artists',
      'user_playlists',
    };
    final extra = Map<String, dynamic>.from(json)
      ..removeWhere((key, _) => knownKeys.contains(key));

    final rawArtists = JsonParsers.asMapList(json['favorite_artists']);
    final parsedArtists = rawArtists
        .map((item) {
          final nested = JsonParsers.asMap(item['artist']);
          return NormalizedArtist.fromJson(nested ?? item);
        })
        .toList(growable: false);

    return HomePersonalizedShelves(
      recentlyPlayed: JsonParsers.parseObjectList(
        json['recently_played'],
        HistoryTrackEntry.fromJson,
      ),
      recommendedForYou: JsonParsers.parseObjectList(
        json['recommended_for_you'],
        RecommendedTrack.fromJson,
      ),
      recommendedLabel: JsonParsers.asString(json['recommended_label']),
      favoriteArtists: List<NormalizedArtist>.unmodifiable(parsedArtists),
      userPlaylists: JsonParsers.parseObjectList(
        json['user_playlists'],
        UserPlaylist.fromJson,
      ),
      extra: Map<String, dynamic>.unmodifiable(extra),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    ...extra,
    'recently_played': recentlyPlayed
        .map((e) => e.toJson())
        .toList(growable: false),
    'recommended_for_you': recommendedForYou
        .map((e) => e.toJson())
        .toList(growable: false),
    if (recommendedLabel != null) 'recommended_label': recommendedLabel,
    'favorite_artists': favoriteArtists
        .map((e) => e.toJson())
        .toList(growable: false),
    'user_playlists': userPlaylists
        .map((e) => e.toJson())
        .toList(growable: false),
  };
}

/// Complete home feed response from `GET /api/home/`.
class HomeFeedResponse {
  const HomeFeedResponse({
    this.language,
    this.supportedLanguages = const <SupportedLanguage>[],
    this.browse = const BrowseModules(),
    this.personalized = const HomePersonalizedShelves(),
    this.extra = const <String, dynamic>{},
  });

  final String? language;
  final List<SupportedLanguage> supportedLanguages;
  final BrowseModules browse;
  final HomePersonalizedShelves personalized;
  final Map<String, dynamic> extra;

  factory HomeFeedResponse.fromJson(Map<String, dynamic> json) {
    const knownKeys = <String>{
      'language',
      'supported_languages',
      'browse',
      'personalized',
    };
    final extra = Map<String, dynamic>.from(json)
      ..removeWhere((key, _) => knownKeys.contains(key));

    final rawBrowse = JsonParsers.asMap(json['browse']);
    final rawPersonalized = JsonParsers.asMap(json['personalized']);

    return HomeFeedResponse(
      language: JsonParsers.asString(json['language']),
      supportedLanguages: JsonParsers.parseObjectList(
        json['supported_languages'],
        SupportedLanguage.fromJson,
      ),
      browse: rawBrowse != null
          ? BrowseModules.fromJson(rawBrowse)
          : const BrowseModules(),
      personalized: rawPersonalized != null
          ? HomePersonalizedShelves.fromJson(rawPersonalized)
          : const HomePersonalizedShelves(),
      extra: Map<String, dynamic>.unmodifiable(extra),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    ...extra,
    if (language != null) 'language': language,
    'supported_languages': supportedLanguages
        .map((e) => e.toJson())
        .toList(growable: false),
    'browse': browse.toJson(),
    'personalized': personalized.toJson(),
  };
}

/// Response from `GET /api/discover/browse/`.
class DiscoverBrowseResponse {
  const DiscoverBrowseResponse({this.language, required this.browse});

  final String? language;
  final BrowseModules browse;

  factory DiscoverBrowseResponse.fromJson(Map<String, dynamic> json) {
    final rawBrowse = JsonParsers.asMap(json['browse']);
    return DiscoverBrowseResponse(
      language: JsonParsers.asString(json['language']),
      browse: rawBrowse != null
          ? BrowseModules.fromJson(rawBrowse)
          : const BrowseModules(),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    if (language != null) 'language': language,
    'browse': browse.toJson(),
  };
}

/// Response from `GET /api/discover/trending/` and `GET /api/discover/charts/`.
class DiscoverListResponse {
  const DiscoverListResponse({
    this.language,
    this.results = const <NormalizedBrowseItem>[],
  });

  final String? language;
  final List<NormalizedBrowseItem> results;

  factory DiscoverListResponse.fromJson(Map<String, dynamic> json) {
    return DiscoverListResponse(
      language: JsonParsers.asString(json['language']),
      results: JsonParsers.parseObjectList(
        json['results'],
        NormalizedBrowseItem.fromJson,
      ),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    if (language != null) 'language': language,
    'results': results.map((e) => e.toJson()).toList(growable: false),
  };
}
