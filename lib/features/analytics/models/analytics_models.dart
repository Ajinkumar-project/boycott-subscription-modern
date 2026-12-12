import 'package:boycott_subscription/core/network/models/catalog_models.dart';

/// Top language listening entry inside `AnalyticsSummary.topLanguages`.
class LanguagePlayStat {
  const LanguagePlayStat({required this.language, required this.plays});

  final String language;
  final int plays;

  factory LanguagePlayStat.fromJson(Map<String, dynamic> json) {
    return LanguagePlayStat(
      language: JsonParsers.asString(json['language']) ?? '',
      plays: JsonParsers.asInt(json['plays']) ?? 0,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'language': language,
    'plays': plays,
  };
}

/// Top artist listening entry inside `AnalyticsSummary.topArtists`.
class ArtistPlayStat {
  const ArtistPlayStat({required this.name, required this.plays});

  final String name;
  final int plays;

  factory ArtistPlayStat.fromJson(Map<String, dynamic> json) {
    return ArtistPlayStat(
      name: JsonParsers.asString(json['name']) ?? '',
      plays: JsonParsers.asInt(json['plays']) ?? 0,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'name': name,
    'plays': plays,
  };
}

/// Listening summary returned by `GET /api/analytics/summary/`.
class AnalyticsSummary {
  const AnalyticsSummary({
    required this.qualifiedPlays,
    required this.listeningMinutes,
    required this.favoritesCount,
    required this.savedAlbumsCount,
    required this.followedArtistsCount,
    this.topLanguages = const <LanguagePlayStat>[],
    this.topArtists = const <ArtistPlayStat>[],
    this.extra = const <String, dynamic>{},
  });

  final int qualifiedPlays;
  final double listeningMinutes;
  final int favoritesCount;
  final int savedAlbumsCount;
  final int followedArtistsCount;
  final List<LanguagePlayStat> topLanguages;
  final List<ArtistPlayStat> topArtists;
  final Map<String, dynamic> extra;

  factory AnalyticsSummary.fromJson(Map<String, dynamic> json) {
    final nested = JsonParsers.asMap(json['summary']);
    final source = nested ?? json;

    const knownKeys = <String>{
      'qualified_plays',
      'listening_minutes',
      'favorites_count',
      'saved_albums_count',
      'followed_artists_count',
      'top_languages',
      'top_artists',
    };
    final extra = Map<String, dynamic>.from(source)
      ..removeWhere((key, _) => knownKeys.contains(key));

    return AnalyticsSummary(
      qualifiedPlays: JsonParsers.asInt(source['qualified_plays']) ?? 0,
      listeningMinutes: JsonParsers.asDouble(source['listening_minutes']) ?? 0,
      favoritesCount: JsonParsers.asInt(source['favorites_count']) ?? 0,
      savedAlbumsCount: JsonParsers.asInt(source['saved_albums_count']) ?? 0,
      followedArtistsCount:
          JsonParsers.asInt(source['followed_artists_count']) ?? 0,
      topLanguages: JsonParsers.parseObjectList(
        source['top_languages'],
        LanguagePlayStat.fromJson,
      ),
      topArtists: JsonParsers.parseObjectList(
        source['top_artists'],
        ArtistPlayStat.fromJson,
      ),
      extra: Map<String, dynamic>.unmodifiable(extra),
    );
  }
}
