import 'dart:convert';

import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/features/history/models/history_models.dart';
import 'package:hive/hive.dart';

/// User-scoped non-sensitive cache snapshot for `/api/history/recently-played/`.
class HistoryCacheSnapshot {
  const HistoryCacheSnapshot({
    this.userId,
    this.entries = const <HistoryTrackEntry>[],
    this.privateListeningMode,
    this.recordListeningHistory,
    this.cachedAt,
  });

  final int? userId;
  final List<HistoryTrackEntry> entries;
  final bool? privateListeningMode;
  final bool? recordListeningHistory;
  final DateTime? cachedAt;

  Map<String, dynamic> toJson() => <String, dynamic>{
    if (userId != null) 'user_id': userId,
    'entries': entries.map((item) => item.toJson()).toList(growable: false),
    if (privateListeningMode != null)
      'private_listening_mode': privateListeningMode,
    if (recordListeningHistory != null)
      'record_listening_history': recordListeningHistory,
    if (cachedAt != null) 'cached_at': cachedAt!.toUtc().toIso8601String(),
  };

  factory HistoryCacheSnapshot.fromJson(Map<String, dynamic> json) {
    return HistoryCacheSnapshot(
      userId: JsonParsers.asInt(json['user_id']),
      entries: JsonParsers.parseObjectList(
        json['entries'],
        HistoryTrackEntry.fromJson,
      ),
      privateListeningMode: JsonParsers.asBool(json['private_listening_mode']),
      recordListeningHistory: JsonParsers.asBool(
        json['record_listening_history'],
      ),
      cachedAt: JsonParsers.asDateTime(json['cached_at']),
    );
  }
}

/// Persistence boundary for user-scoped Listening History snapshots.
abstract interface class HistoryCacheStorage {
  Future<HistoryCacheSnapshot?> loadSnapshot({int? expectedUserId});
  Future<void> saveSnapshot(HistoryCacheSnapshot snapshot);
  Future<void> clear();
}

/// Hive-backed cross-platform persistence for Listening History snapshots.
class HiveHistoryCacheStorage implements HistoryCacheStorage {
  HiveHistoryCacheStorage({Box<dynamic>? box, this.boxName = defaultBoxName})
    : _box = box;

  static const String defaultBoxName = 'boycott_history_cache';
  static const String _snapshotKey = 'history_snapshot_v1';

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
  Future<HistoryCacheSnapshot?> loadSnapshot({int? expectedUserId}) async {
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
      final snapshot = HistoryCacheSnapshot.fromJson(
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
  Future<void> saveSnapshot(HistoryCacheSnapshot snapshot) async {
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
class InMemoryHistoryCacheStorage implements HistoryCacheStorage {
  HistoryCacheSnapshot? _snapshot;

  @override
  Future<HistoryCacheSnapshot?> loadSnapshot({int? expectedUserId}) async {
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
  Future<void> saveSnapshot(HistoryCacheSnapshot snapshot) async {
    _snapshot = snapshot;
  }

  @override
  Future<void> clear() async {
    _snapshot = null;
  }
}
