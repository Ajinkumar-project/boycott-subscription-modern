import 'dart:convert';

import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/features/library/models/library_models.dart';
import 'package:hive/hive.dart';

/// User-scoped non-sensitive snapshot of `/api/library/` stored locally so
/// cached library items survive restarts without leaking across user accounts.
class LibraryCacheSnapshot {
  const LibraryCacheSnapshot({
    this.userId,
    this.favorites = const <LibraryFavoriteItem>[],
    this.albums = const <LibraryAlbumItem>[],
    this.artists = const <LibraryArtistItem>[],
    this.providerPlaylists = const <LibraryProviderPlaylistItem>[],
    this.cachedAt,
  });

  final int? userId;
  final List<LibraryFavoriteItem> favorites;
  final List<LibraryAlbumItem> albums;
  final List<LibraryArtistItem> artists;
  final List<LibraryProviderPlaylistItem> providerPlaylists;
  final DateTime? cachedAt;

  bool get hasAnyContent =>
      favorites.isNotEmpty ||
      albums.isNotEmpty ||
      artists.isNotEmpty ||
      providerPlaylists.isNotEmpty;

  Map<String, dynamic> toJson() => <String, dynamic>{
    if (userId != null) 'user_id': userId,
    'favorites': favorites.map((item) => item.toJson()).toList(growable: false),
    'albums': albums.map((item) => item.toJson()).toList(growable: false),
    'artists': artists.map((item) => item.toJson()).toList(growable: false),
    'provider_playlists': providerPlaylists
        .map((item) => item.toJson())
        .toList(growable: false),
    if (cachedAt != null) 'cached_at': cachedAt!.toUtc().toIso8601String(),
  };

  factory LibraryCacheSnapshot.fromJson(Map<String, dynamic> json) {
    return LibraryCacheSnapshot(
      userId: JsonParsers.asInt(json['user_id']),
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
      cachedAt: JsonParsers.asDateTime(json['cached_at']),
    );
  }
}

/// Persistence boundary for user-scoped Personal Library snapshots.
abstract interface class LibraryCacheStorage {
  Future<LibraryCacheSnapshot?> loadSnapshot({int? expectedUserId});
  Future<void> saveSnapshot(LibraryCacheSnapshot snapshot);
  Future<void> clear();
}

/// Hive-backed cross-platform persistence for Personal Library snapshots.
class HiveLibraryCacheStorage implements LibraryCacheStorage {
  HiveLibraryCacheStorage({Box<dynamic>? box, this.boxName = defaultBoxName})
    : _box = box;

  static const String defaultBoxName = 'boycott_library_cache';
  static const String _snapshotKey = 'library_snapshot_v1';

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
  Future<LibraryCacheSnapshot?> loadSnapshot({int? expectedUserId}) async {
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
      final snapshot = LibraryCacheSnapshot.fromJson(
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
  Future<void> saveSnapshot(LibraryCacheSnapshot snapshot) async {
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
class InMemoryLibraryCacheStorage implements LibraryCacheStorage {
  LibraryCacheSnapshot? _snapshot;

  @override
  Future<LibraryCacheSnapshot?> loadSnapshot({int? expectedUserId}) async {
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
  Future<void> saveSnapshot(LibraryCacheSnapshot snapshot) async {
    _snapshot = snapshot;
  }

  @override
  Future<void> clear() async {
    _snapshot = null;
  }
}
