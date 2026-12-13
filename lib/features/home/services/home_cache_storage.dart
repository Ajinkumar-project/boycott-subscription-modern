import 'dart:convert';

import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/features/home/models/home_models.dart';
import 'package:hive/hive.dart';

/// Non-sensitive cached home and discovery snapshot persisted across sessions
/// so offline or transiently unavailable launches can preserve previously fetched
/// content without inventing fallback catalog data.
class HomeCacheSnapshot {
  const HomeCacheSnapshot({
    this.homeFeed,
    this.discoverBrowse,
    this.trending = const <NormalizedBrowseItem>[],
    this.charts = const <NormalizedBrowseItem>[],
    this.language,
    this.cachedAt,
  });

  final HomeFeedResponse? homeFeed;
  final BrowseModules? discoverBrowse;
  final List<NormalizedBrowseItem> trending;
  final List<NormalizedBrowseItem> charts;
  final String? language;
  final DateTime? cachedAt;

  bool get hasAnyContent {
    if (trending.isNotEmpty || charts.isNotEmpty) {
      return true;
    }
    final browse = homeFeed?.browse;
    if (browse != null &&
        (browse.newTrending.isNotEmpty ||
            browse.charts.isNotEmpty ||
            browse.topPlaylists.isNotEmpty ||
            browse.newAlbums.isNotEmpty ||
            browse.browseDiscover.isNotEmpty)) {
      return true;
    }
    final personalized = homeFeed?.personalized;
    if (personalized != null &&
        (personalized.recentlyPlayed.isNotEmpty ||
            personalized.recommendedForYou.isNotEmpty ||
            personalized.favoriteArtists.isNotEmpty ||
            personalized.userPlaylists.isNotEmpty)) {
      return true;
    }
    return false;
  }

  HomeCacheSnapshot copyWith({
    HomeFeedResponse? homeFeed,
    BrowseModules? discoverBrowse,
    List<NormalizedBrowseItem>? trending,
    List<NormalizedBrowseItem>? charts,
    String? language,
    DateTime? cachedAt,
  }) {
    return HomeCacheSnapshot(
      homeFeed: homeFeed ?? this.homeFeed,
      discoverBrowse: discoverBrowse ?? this.discoverBrowse,
      trending: trending ?? this.trending,
      charts: charts ?? this.charts,
      language: language ?? this.language,
      cachedAt: cachedAt ?? this.cachedAt,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    if (homeFeed != null) 'home_feed': homeFeed!.toJson(),
    if (discoverBrowse != null) 'discover_browse': discoverBrowse!.toJson(),
    'trending': trending.map((e) => e.toJson()).toList(growable: false),
    'charts': charts.map((e) => e.toJson()).toList(growable: false),
    if (language != null) 'language': language,
    if (cachedAt != null) 'cached_at': cachedAt!.toUtc().toIso8601String(),
  };

  factory HomeCacheSnapshot.fromJson(Map<String, dynamic> json) {
    final rawFeed = JsonParsers.asMap(json['home_feed']);
    final rawDiscover = JsonParsers.asMap(json['discover_browse']);
    return HomeCacheSnapshot(
      homeFeed: rawFeed != null ? HomeFeedResponse.fromJson(rawFeed) : null,
      discoverBrowse: rawDiscover != null
          ? BrowseModules.fromJson(rawDiscover)
          : null,
      trending: JsonParsers.parseObjectList(
        json['trending'],
        NormalizedBrowseItem.fromJson,
      ),
      charts: JsonParsers.parseObjectList(
        json['charts'],
        NormalizedBrowseItem.fromJson,
      ),
      language: JsonParsers.asString(json['language']),
      cachedAt: JsonParsers.asDateTime(json['cached_at']),
    );
  }
}

/// Non-sensitive persistence boundary for cached Home & Discovery responses.
abstract interface class HomeCacheStorage {
  Future<HomeCacheSnapshot?> loadSnapshot();
  Future<void> saveSnapshot(HomeCacheSnapshot snapshot);
  Future<void> clear();
}

/// Hive-backed cross-platform storage for cached Home & Discovery responses.
class HiveHomeCacheStorage implements HomeCacheStorage {
  HiveHomeCacheStorage({Box<dynamic>? box, this.boxName = defaultBoxName})
    : _box = box;

  static const String defaultBoxName = 'boycott_home_cache';
  static const String _snapshotKey = 'snapshot_json';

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
  Future<HomeCacheSnapshot?> loadSnapshot() async {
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
      return HomeCacheSnapshot.fromJson(Map<String, dynamic>.from(decoded));
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> saveSnapshot(HomeCacheSnapshot snapshot) async {
    final box = await _ensureBox();
    await box.put(_snapshotKey, jsonEncode(snapshot.toJson()));
  }

  @override
  Future<void> clear() async {
    final box = await _ensureBox();
    await box.delete(_snapshotKey);
  }
}

/// Deterministic in-memory cache implementation for unit & widget tests.
class InMemoryHomeCacheStorage implements HomeCacheStorage {
  HomeCacheSnapshot? _snapshot;

  @override
  Future<HomeCacheSnapshot?> loadSnapshot() async => _snapshot;

  @override
  Future<void> saveSnapshot(HomeCacheSnapshot snapshot) async {
    _snapshot = snapshot;
  }

  @override
  Future<void> clear() async {
    _snapshot = null;
  }
}
