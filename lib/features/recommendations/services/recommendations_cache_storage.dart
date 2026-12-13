import 'dart:convert';

import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/features/recommendations/models/recommendation_models.dart';
import 'package:hive/hive.dart';

/// User-scoped non-sensitive snapshot of recommendations, curated mixes, and
/// feedback summary stored locally so cached data survives restarts without
/// leaking across user accounts.
class RecommendationsCacheSnapshot {
  const RecommendationsCacheSnapshot({
    this.userId,
    this.language,
    this.coldStart,
    this.label,
    this.tracks = const <RecommendedTrack>[],
    this.mixes = const <CuratedMix>[],
    this.feedbackSummary,
    this.cachedAt,
  });

  final int? userId;
  final String? language;
  final bool? coldStart;
  final String? label;
  final List<RecommendedTrack> tracks;
  final List<CuratedMix> mixes;
  final RecommendationFeedbackSummary? feedbackSummary;
  final DateTime? cachedAt;

  bool get hasAnyContent =>
      tracks.isNotEmpty ||
      mixes.isNotEmpty ||
      (feedbackSummary != null &&
          (feedbackSummary!.items.isNotEmpty ||
              feedbackSummary!.dismissedIds.isNotEmpty ||
              feedbackSummary!.moreLikeIds.isNotEmpty ||
              feedbackSummary!.lessLikeIds.isNotEmpty));

  Map<String, dynamic> toJson() => <String, dynamic>{
    if (userId != null) 'user_id': userId,
    if (language != null) 'language': language,
    if (coldStart != null) 'cold_start': coldStart,
    if (label != null) 'label': label,
    'tracks': tracks.map((track) => track.toJson()).toList(growable: false),
    'mixes': mixes.map(_mixToJson).toList(growable: false),
    if (feedbackSummary != null)
      'feedback_summary': _feedbackSummaryToJson(feedbackSummary!),
    if (cachedAt != null) 'cached_at': cachedAt!.toUtc().toIso8601String(),
  };

  factory RecommendationsCacheSnapshot.fromJson(Map<String, dynamic> json) {
    final rawFeedback = JsonParsers.asMap(json['feedback_summary']);
    return RecommendationsCacheSnapshot(
      userId: JsonParsers.asInt(json['user_id']),
      language: JsonParsers.asString(json['language']),
      coldStart: JsonParsers.asBool(json['cold_start']),
      label: JsonParsers.asString(json['label']),
      tracks: JsonParsers.parseObjectList(
        json['tracks'],
        RecommendedTrack.fromJson,
      ),
      mixes: JsonParsers.parseObjectList(json['mixes'], CuratedMix.fromJson),
      feedbackSummary: rawFeedback != null
          ? RecommendationFeedbackSummary.fromJson(rawFeedback)
          : null,
      cachedAt: JsonParsers.asDateTime(json['cached_at']),
    );
  }

  static Map<String, dynamic> _mixToJson(CuratedMix mix) => <String, dynamic>{
    ...mix.extra,
    'id': mix.id,
    'title': mix.title,
    if (mix.subtitle != null) 'subtitle': mix.subtitle,
    if (mix.artworkUrl != null) 'artwork_url': mix.artworkUrl,
    'songs': mix.songs.map((song) => song.toJson()).toList(growable: false),
  };

  static Map<String, dynamic> _feedbackItemToJson(
    RecommendationFeedbackItem item,
  ) => <String, dynamic>{
    ...item.extra,
    'provider_id': item.providerId,
    if (item.feedbackType != null || item.feedbackTypeRaw != null)
      'feedback_type': item.feedbackType?.wireValue ?? item.feedbackTypeRaw,
    if (item.title != null) 'title': item.title,
    if (item.updatedAt != null)
      'updated_at': item.updatedAt!.toUtc().toIso8601String(),
  };

  static Map<String, dynamic> _feedbackSummaryToJson(
    RecommendationFeedbackSummary summary,
  ) => <String, dynamic>{
    ...summary.extra,
    'dismissed_ids': summary.dismissedIds,
    'more_like_ids': summary.moreLikeIds,
    'less_like_ids': summary.lessLikeIds,
    'items': summary.items.map(_feedbackItemToJson).toList(growable: false),
    if (summary.feedback != null)
      'feedback': _feedbackItemToJson(summary.feedback!),
    if (summary.deleted != null) 'deleted': summary.deleted,
  };
}

/// Persistence boundary for user-scoped Recommendations snapshots.
abstract interface class RecommendationsCacheStorage {
  Future<RecommendationsCacheSnapshot?> loadSnapshot({int? expectedUserId});
  Future<void> saveSnapshot(RecommendationsCacheSnapshot snapshot);
  Future<void> clear();
}

/// Hive-backed cross-platform persistence for Recommendations snapshots.
class HiveRecommendationsCacheStorage implements RecommendationsCacheStorage {
  HiveRecommendationsCacheStorage({
    Box<dynamic>? box,
    this.boxName = defaultBoxName,
  }) : _box = box;

  static const String defaultBoxName = 'boycott_recommendations_cache';
  static const String _snapshotKey = 'recommendations_snapshot_v1';

  Box<dynamic>? _box;
  final String boxName;

  Future<Box<dynamic>> _ensureBox() async {
    final existing = _box;
    if (existing != null && existing.isOpen) {
      return existing;
    }
    if (Hive.isBoxOpen(boxName)) {
      final opened = Hive.box<dynamic>(boxName);
      _box = opened;
      return opened;
    }
    final opened = await Hive.openBox<dynamic>(boxName);
    _box = opened;
    return opened;
  }

  @override
  Future<RecommendationsCacheSnapshot?> loadSnapshot({
    int? expectedUserId,
  }) async {
    try {
      final box = await _ensureBox();
      final raw = box.get(_snapshotKey);
      if (raw is! String || raw.trim().isEmpty) {
        return null;
      }
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        return null;
      }
      final snapshot = RecommendationsCacheSnapshot.fromJson(
        Map<String, dynamic>.from(decoded),
      );
      if (expectedUserId != null &&
          snapshot.userId != null &&
          snapshot.userId != expectedUserId) {
        await clear();
        return null;
      }
      return snapshot;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> saveSnapshot(RecommendationsCacheSnapshot snapshot) async {
    final box = await _ensureBox();
    await box.put(_snapshotKey, jsonEncode(snapshot.toJson()));
  }

  @override
  Future<void> clear() async {
    final box = await _ensureBox();
    await box.delete(_snapshotKey);
  }
}

/// Deterministic in-memory cache implementation for unit and widget tests.
class InMemoryRecommendationsCacheStorage
    implements RecommendationsCacheStorage {
  RecommendationsCacheSnapshot? _snapshot;

  @override
  Future<RecommendationsCacheSnapshot?> loadSnapshot({
    int? expectedUserId,
  }) async {
    final snapshot = _snapshot;
    if (snapshot == null) {
      return null;
    }
    if (expectedUserId != null &&
        snapshot.userId != null &&
        snapshot.userId != expectedUserId) {
      _snapshot = null;
      return null;
    }
    return snapshot;
  }

  @override
  Future<void> saveSnapshot(RecommendationsCacheSnapshot snapshot) async {
    _snapshot = snapshot;
  }

  @override
  Future<void> clear() async {
    _snapshot = null;
  }
}
