import 'dart:convert';

import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/features/analytics/models/analytics_models.dart';
import 'package:hive/hive.dart';

/// User-scoped non-sensitive snapshot of `/api/analytics/summary/` stored
/// locally so cached analytics survive restarts without leaking across users.
class AnalyticsCacheSnapshot {
  const AnalyticsCacheSnapshot({
    this.userId,
    required this.summary,
    this.cachedAt,
  });

  final int? userId;
  final AnalyticsSummary summary;
  final DateTime? cachedAt;

  Map<String, dynamic> toJson() => <String, dynamic>{
    if (userId != null) 'user_id': userId,
    'summary': _summaryToJson(summary),
    if (cachedAt != null) 'cached_at': cachedAt!.toUtc().toIso8601String(),
  };

  factory AnalyticsCacheSnapshot.fromJson(Map<String, dynamic> json) {
    final rawSummary = JsonParsers.asMap(json['summary']) ?? json;
    return AnalyticsCacheSnapshot(
      userId: JsonParsers.asInt(json['user_id']),
      summary: AnalyticsSummary.fromJson(rawSummary),
      cachedAt: JsonParsers.asDateTime(json['cached_at']),
    );
  }

  static Map<String, dynamic> _summaryToJson(AnalyticsSummary summary) =>
      <String, dynamic>{
        ...summary.extra,
        'qualified_plays': summary.qualifiedPlays,
        'listening_minutes': summary.listeningMinutes,
        'favorites_count': summary.favoritesCount,
        'saved_albums_count': summary.savedAlbumsCount,
        'followed_artists_count': summary.followedArtistsCount,
        'top_languages': summary.topLanguages
            .map((entry) => entry.toJson())
            .toList(growable: false),
        'top_artists': summary.topArtists
            .map((entry) => entry.toJson())
            .toList(growable: false),
      };
}

/// Persistence boundary for user-scoped Listening Analytics snapshots.
abstract interface class AnalyticsCacheStorage {
  Future<AnalyticsCacheSnapshot?> loadSnapshot({int? expectedUserId});
  Future<void> saveSnapshot(AnalyticsCacheSnapshot snapshot);
  Future<void> clear();
}

/// Hive-backed cross-platform persistence for Listening Analytics snapshots.
class HiveAnalyticsCacheStorage implements AnalyticsCacheStorage {
  HiveAnalyticsCacheStorage({Box<dynamic>? box, this.boxName = defaultBoxName})
    : _box = box;

  static const String defaultBoxName = 'boycott_analytics_cache';
  static const String _snapshotKey = 'analytics_snapshot_v1';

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
  Future<AnalyticsCacheSnapshot?> loadSnapshot({int? expectedUserId}) async {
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
      final snapshot = AnalyticsCacheSnapshot.fromJson(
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
  Future<void> saveSnapshot(AnalyticsCacheSnapshot snapshot) async {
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
class InMemoryAnalyticsCacheStorage implements AnalyticsCacheStorage {
  AnalyticsCacheSnapshot? _snapshot;

  @override
  Future<AnalyticsCacheSnapshot?> loadSnapshot({int? expectedUserId}) async {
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
  Future<void> saveSnapshot(AnalyticsCacheSnapshot snapshot) async {
    _snapshot = snapshot;
  }

  @override
  Future<void> clear() async {
    _snapshot = null;
  }
}
