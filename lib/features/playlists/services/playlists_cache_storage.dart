import 'dart:convert';

import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/features/playlists/models/playlist_models.dart';
import 'package:hive/hive.dart';

/// User-scoped non-sensitive cache snapshot for `/api/playlists/`.
class PlaylistsCacheSnapshot {
  const PlaylistsCacheSnapshot({
    this.userId,
    this.playlists = const <UserPlaylist>[],
    this.cachedAt,
  });

  final int? userId;
  final List<UserPlaylist> playlists;
  final DateTime? cachedAt;

  Map<String, dynamic> toJson() => <String, dynamic>{
    if (userId != null) 'user_id': userId,
    'playlists': playlists.map((item) => item.toJson()).toList(growable: false),
    if (cachedAt != null) 'cached_at': cachedAt!.toUtc().toIso8601String(),
  };

  factory PlaylistsCacheSnapshot.fromJson(Map<String, dynamic> json) {
    return PlaylistsCacheSnapshot(
      userId: JsonParsers.asInt(json['user_id']),
      playlists: JsonParsers.parseObjectList(
        json['playlists'],
        UserPlaylist.fromJson,
      ),
      cachedAt: JsonParsers.asDateTime(json['cached_at']),
    );
  }
}

/// Persistence boundary for user-scoped User Playlists snapshots.
abstract interface class PlaylistsCacheStorage {
  Future<PlaylistsCacheSnapshot?> loadSnapshot({int? expectedUserId});
  Future<void> saveSnapshot(PlaylistsCacheSnapshot snapshot);
  Future<void> clear();
}

/// Hive-backed storage for user-created playlist summaries.
class HivePlaylistsCacheStorage implements PlaylistsCacheStorage {
  HivePlaylistsCacheStorage({Box<dynamic>? box, this.boxName = defaultBoxName})
    : _box = box;

  static const String defaultBoxName = 'boycott_playlists_cache';
  static const String _snapshotKey = 'playlists_snapshot_v1';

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
  Future<PlaylistsCacheSnapshot?> loadSnapshot({int? expectedUserId}) async {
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
      final snapshot = PlaylistsCacheSnapshot.fromJson(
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
  Future<void> saveSnapshot(PlaylistsCacheSnapshot snapshot) async {
    final box = await _ensureBox();
    await box.put(_snapshotKey, jsonEncode(snapshot.toJson()));
  }

  @override
  Future<void> clear() async {
    final box = await _ensureBox();
    await box.delete(_snapshotKey);
  }
}

/// In-memory cache storage for deterministic playlist tests.
class InMemoryPlaylistsCacheStorage implements PlaylistsCacheStorage {
  PlaylistsCacheSnapshot? _snapshot;

  @override
  Future<PlaylistsCacheSnapshot?> loadSnapshot({int? expectedUserId}) async {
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
  Future<void> saveSnapshot(PlaylistsCacheSnapshot snapshot) async {
    _snapshot = snapshot;
  }

  @override
  Future<void> clear() async {
    _snapshot = null;
  }
}
