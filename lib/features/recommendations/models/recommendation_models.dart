import 'package:boycott_subscription/core/network/models/catalog_models.dart';

/// Scored song recommendation returned by `GET /api/recommendations/` and
/// `GET /api/home/` (`personalized.recommended_for_you`).
class RecommendedTrack {
  const RecommendedTrack({
    required this.song,
    this.reason,
    this.score,
    this.primarySignal,
    this.extra = const <String, dynamic>{},
  });

  final NormalizedSong song;
  final String? reason;
  final double? score;
  final String? primarySignal;
  final Map<String, dynamic> extra;

  factory RecommendedTrack.fromJson(Map<String, dynamic> json) {
    const knownKeys = <String>{'song', 'reason', 'score', 'primary_signal'};
    final extra = Map<String, dynamic>.from(json)
      ..removeWhere((key, _) => knownKeys.contains(key));

    final rawSong = JsonParsers.asMap(json['song']) ?? json;
    return RecommendedTrack(
      song: NormalizedSong.fromJson(rawSong),
      reason: JsonParsers.asString(json['reason']),
      score: JsonParsers.asDouble(json['score']),
      primarySignal: JsonParsers.asString(json['primary_signal']),
      extra: Map<String, dynamic>.unmodifiable(extra),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    ...extra,
    'song': song.toJson(),
    if (reason != null) 'reason': reason,
    if (score != null) 'score': score,
    if (primarySignal != null) 'primary_signal': primarySignal,
  };
}

/// Personalized feed payload from `GET /api/recommendations/`.
class RecommendationsResponse {
  const RecommendationsResponse({
    this.coldStart,
    this.label,
    this.results = const <RecommendedTrack>[],
    this.extra = const <String, dynamic>{},
  });

  final bool? coldStart;
  final String? label;
  final List<RecommendedTrack> results;
  final Map<String, dynamic> extra;

  factory RecommendationsResponse.fromJson(Map<String, dynamic> json) {
    const knownKeys = <String>{'cold_start', 'label', 'results'};
    final extra = Map<String, dynamic>.from(json)
      ..removeWhere((key, _) => knownKeys.contains(key));

    return RecommendationsResponse(
      coldStart: JsonParsers.asBool(json['cold_start']),
      label: JsonParsers.asString(json['label']),
      results: JsonParsers.parseObjectList(
        json['results'],
        RecommendedTrack.fromJson,
      ),
      extra: Map<String, dynamic>.unmodifiable(extra),
    );
  }
}

/// Curated recommendation mix returned by `GET /api/recommendations/mixes/`.
class CuratedMix {
  const CuratedMix({
    required this.id,
    required this.title,
    this.subtitle,
    this.artworkUrl,
    this.songs = const <NormalizedSong>[],
    this.extra = const <String, dynamic>{},
  });

  final String id;
  final String title;
  final String? subtitle;
  final String? artworkUrl;
  final List<NormalizedSong> songs;
  final Map<String, dynamic> extra;

  factory CuratedMix.fromJson(Map<String, dynamic> json) {
    const knownKeys = <String>{
      'id',
      'title',
      'subtitle',
      'artwork_url',
      'songs',
    };
    final extra = Map<String, dynamic>.from(json)
      ..removeWhere((key, _) => knownKeys.contains(key));

    return CuratedMix(
      id: JsonParsers.asString(json['id']) ?? '',
      title: JsonParsers.asString(json['title']) ?? '',
      subtitle: JsonParsers.asString(json['subtitle']),
      artworkUrl: JsonParsers.asString(json['artwork_url']),
      songs: JsonParsers.parseObjectList(
        json['songs'],
        NormalizedSong.fromJson,
      ),
      extra: Map<String, dynamic>.unmodifiable(extra),
    );
  }
}

/// Response from `GET /api/recommendations/mixes/`.
class RecommendationMixesResponse {
  const RecommendationMixesResponse({this.mixes = const <CuratedMix>[]});

  final List<CuratedMix> mixes;

  factory RecommendationMixesResponse.fromJson(Map<String, dynamic> json) {
    return RecommendationMixesResponse(
      mixes: JsonParsers.parseObjectList(json['mixes'], CuratedMix.fromJson),
    );
  }
}

/// Feedback classification choices for `/api/recommendations/feedback/`.
enum RecommendationFeedbackType {
  dismiss('dismiss'),
  moreLike('more_like'),
  lessLike('less_like');

  const RecommendationFeedbackType(this.wireValue);
  final String wireValue;

  static RecommendationFeedbackType? tryFromWire(String? value) {
    final normalized = value?.trim().toLowerCase();
    if (normalized == null || normalized.isEmpty) {
      return null;
    }
    for (final candidate in RecommendationFeedbackType.values) {
      if (candidate.wireValue == normalized) {
        return candidate;
      }
    }
    return null;
  }
}

/// Single recommendation feedback record returned inside `items` or `feedback`.
class RecommendationFeedbackItem {
  const RecommendationFeedbackItem({
    required this.providerId,
    this.feedbackType,
    this.feedbackTypeRaw,
    this.title,
    this.updatedAt,
    this.extra = const <String, dynamic>{},
  });

  final String providerId;
  final RecommendationFeedbackType? feedbackType;
  final String? feedbackTypeRaw;
  final String? title;
  final DateTime? updatedAt;
  final Map<String, dynamic> extra;

  factory RecommendationFeedbackItem.fromJson(Map<String, dynamic> json) {
    const knownKeys = <String>{
      'provider_id',
      'feedback_type',
      'title',
      'updated_at',
    };
    final extra = Map<String, dynamic>.from(json)
      ..removeWhere((key, _) => knownKeys.contains(key));

    final rawType = JsonParsers.asString(json['feedback_type']);
    return RecommendationFeedbackItem(
      providerId: JsonParsers.asString(json['provider_id']) ?? '',
      feedbackType: RecommendationFeedbackType.tryFromWire(rawType),
      feedbackTypeRaw: rawType,
      title: JsonParsers.asString(json['title']),
      updatedAt: JsonParsers.asDateTime(json['updated_at']),
      extra: Map<String, dynamic>.unmodifiable(extra),
    );
  }
}

/// Request payload for `POST /api/recommendations/feedback/`.
class RecommendationFeedbackRequest {
  const RecommendationFeedbackRequest({
    required this.feedbackType,
    required this.providerId,
    this.song,
    this.reason,
  });

  final RecommendationFeedbackType feedbackType;
  final String providerId;
  final NormalizedSong? song;
  final String? reason;

  Map<String, dynamic> toJson() {
    final trimmedReason = reason?.trim();
    return <String, dynamic>{
      'feedback_type': feedbackType.wireValue,
      'provider_id': JsonParsers.validateNonEmptyId(
        providerId,
        name: 'provider_id',
      ),
      if (song != null) 'song': song!.toJson(),
      if (trimmedReason != null && trimmedReason.isNotEmpty)
        'reason': trimmedReason,
    };
  }
}

/// Refreshed feedback summary returned by GET, POST, and DELETE on
/// `/api/recommendations/feedback/`.
class RecommendationFeedbackSummary {
  const RecommendationFeedbackSummary({
    this.dismissedIds = const <String>[],
    this.moreLikeIds = const <String>[],
    this.lessLikeIds = const <String>[],
    this.items = const <RecommendationFeedbackItem>[],
    this.feedback,
    this.deleted,
    this.extra = const <String, dynamic>{},
  });

  final List<String> dismissedIds;
  final List<String> moreLikeIds;
  final List<String> lessLikeIds;
  final List<RecommendationFeedbackItem> items;
  final RecommendationFeedbackItem? feedback;
  final bool? deleted;
  final Map<String, dynamic> extra;

  factory RecommendationFeedbackSummary.fromJson(Map<String, dynamic> json) {
    const knownKeys = <String>{
      'dismissed_ids',
      'more_like_ids',
      'less_like_ids',
      'items',
      'feedback',
      'deleted',
    };
    final extra = Map<String, dynamic>.from(json)
      ..removeWhere((key, _) => knownKeys.contains(key));

    final rawFeedback = JsonParsers.asMap(json['feedback']);
    return RecommendationFeedbackSummary(
      dismissedIds: JsonParsers.asStringList(json['dismissed_ids']),
      moreLikeIds: JsonParsers.asStringList(json['more_like_ids']),
      lessLikeIds: JsonParsers.asStringList(json['less_like_ids']),
      items: JsonParsers.parseObjectList(
        json['items'],
        RecommendationFeedbackItem.fromJson,
      ),
      feedback: rawFeedback != null
          ? RecommendationFeedbackItem.fromJson(rawFeedback)
          : null,
      deleted: JsonParsers.asBool(json['deleted']),
      extra: Map<String, dynamic>.unmodifiable(extra),
    );
  }
}

/// Optional Smart Queue query filter parameters for
/// `GET /api/recommendations/similar/<provider_song_id>/`.
class SimilarTracksQuery {
  const SimilarTracksQuery({
    this.limit,
    this.exclude = const <String>[],
    this.languages = const <String>[],
    this.artists = const <String>[],
    this.albums = const <String>[],
    this.searches = const <String>[],
    this.genres = const <String>[],
    this.moods = const <String>[],
    this.dismissedIds = const <String>[],
    this.moreLikeIds = const <String>[],
    this.lessLikeIds = const <String>[],
    this.skippedIds = const <String>[],
    this.discoveryBalance,
    this.excludeRecent,
    this.query,
    this.explicit,
  });

  final int? limit;
  final List<String> exclude;
  final List<String> languages;
  final List<String> artists;
  final List<String> albums;
  final List<String> searches;
  final List<String> genres;
  final List<String> moods;
  final List<String> dismissedIds;
  final List<String> moreLikeIds;
  final List<String> lessLikeIds;
  final List<String> skippedIds;
  final int? discoveryBalance;
  final bool? excludeRecent;
  final String? query;
  final bool? explicit;

  Map<String, dynamic> toQueryParameters() {
    final params = <String, dynamic>{};
    if (limit != null) params['limit'] = limit;
    _putCsv(params, 'exclude', exclude);
    _putCsv(params, 'languages', languages);
    _putCsv(params, 'artists', artists);
    _putCsv(params, 'albums', albums);
    _putCsv(params, 'searches', searches);
    _putCsv(params, 'genres', genres);
    _putCsv(params, 'moods', moods);
    _putCsv(params, 'dismissed_ids', dismissedIds);
    _putCsv(params, 'more_like_ids', moreLikeIds);
    _putCsv(params, 'less_like_ids', lessLikeIds);
    _putCsv(params, 'skipped_ids', skippedIds);
    if (discoveryBalance != null) {
      params['discovery_balance'] = discoveryBalance;
    }
    if (excludeRecent != null) {
      params['exclude_recent'] = excludeRecent;
    }
    final trimmedQ = query?.trim();
    if (trimmedQ != null && trimmedQ.isNotEmpty) {
      params['q'] = trimmedQ;
    }
    if (explicit != null) {
      params['explicit'] = explicit;
    }
    return params;
  }

  static void _putCsv(
    Map<String, dynamic> target,
    String key,
    List<String> values,
  ) {
    final cleaned = values
        .map((v) => v.trim())
        .where((v) => v.isNotEmpty)
        .toList(growable: false);
    if (cleaned.isNotEmpty) {
      target[key] = cleaned.join(',');
    }
  }
}

/// Similar tracks response payload returned by
/// `GET /api/recommendations/similar/<provider_song_id>/`.
class SimilarTracksResponse {
  const SimilarTracksResponse({
    this.seedSong,
    this.label,
    this.source,
    this.results = const <NormalizedSong>[],
    this.reasons = const <String, String>{},
    this.items = const <RecommendedTrack>[],
    this.extra = const <String, dynamic>{},
  });

  final NormalizedSong? seedSong;
  final String? label;
  final String? source;
  final List<NormalizedSong> results;
  final Map<String, String> reasons;
  final List<RecommendedTrack> items;
  final Map<String, dynamic> extra;

  factory SimilarTracksResponse.fromJson(Map<String, dynamic> json) {
    const knownKeys = <String>{
      'seed_song',
      'label',
      'source',
      'results',
      'reasons',
      'items',
    };
    final extra = Map<String, dynamic>.from(json)
      ..removeWhere((key, _) => knownKeys.contains(key));

    final rawSeedSong = JsonParsers.asMap(json['seed_song']);
    return SimilarTracksResponse(
      seedSong: rawSeedSong != null
          ? NormalizedSong.fromJson(rawSeedSong)
          : null,
      label: JsonParsers.asString(json['label']),
      source: JsonParsers.asString(json['source']),
      results: JsonParsers.parseObjectList(
        json['results'],
        NormalizedSong.fromJson,
      ),
      reasons: JsonParsers.asStringMap(json['reasons']),
      items: JsonParsers.parseObjectList(
        json['items'],
        RecommendedTrack.fromJson,
      ),
      extra: Map<String, dynamic>.unmodifiable(extra),
    );
  }
}
