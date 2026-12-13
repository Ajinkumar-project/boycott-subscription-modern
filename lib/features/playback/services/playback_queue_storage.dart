import 'dart:convert';

import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/features/account/models/user_preferences.dart';
import 'package:boycott_subscription/features/playback/bloc/player_state.dart';
import 'package:boycott_subscription/features/playback/models/queue_item.dart';
import 'package:hive/hive.dart';

/// Persisted non-sensitive playback queue snapshot.
///
/// Never stores signed `?st=` stream URLs, access tokens, or refresh cookies.
class PlaybackQueueSnapshot {
  const PlaybackQueueSnapshot({
    required this.queue,
    this.currentIndex,
    this.position = Duration.zero,
    this.repeatMode = RepeatMode.off,
    this.shuffleEnabled = false,
    this.preferredQuality = PlaybackQuality.auto,
  });

  final List<QueueItem> queue;
  final int? currentIndex;
  final Duration position;
  final RepeatMode repeatMode;
  final bool shuffleEnabled;
  final PlaybackQuality preferredQuality;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'queue': queue.map((item) => item.toPersistableJson()).toList(),
    if (currentIndex != null) 'current_index': currentIndex,
    'position_ms': position.inMilliseconds,
    'repeat_mode': repeatMode.name,
    'shuffle_enabled': shuffleEnabled,
    'preferred_quality': preferredQuality.wireValue,
  };

  factory PlaybackQueueSnapshot.fromJson(Map<String, dynamic> json) {
    final rawQueue = JsonParsers.asMapList(json['queue']);
    final items = rawQueue
        .map(QueueItem.fromPersistableJson)
        .toList(growable: false);

    final rawIndex = JsonParsers.asInt(json['current_index']);
    final validIndex =
        (rawIndex != null && rawIndex >= 0 && rawIndex < items.length)
        ? rawIndex
        : (items.isNotEmpty ? 0 : null);

    final positionMs = JsonParsers.asInt(json['position_ms']) ?? 0;
    final repeatName = JsonParsers.asString(json['repeat_mode']);
    final repeat = RepeatMode.values.firstWhere(
      (mode) => mode.name == repeatName,
      orElse: () => RepeatMode.off,
    );

    return PlaybackQueueSnapshot(
      queue: items,
      currentIndex: validIndex,
      position: Duration(milliseconds: positionMs < 0 ? 0 : positionMs),
      repeatMode: repeat,
      shuffleEnabled: JsonParsers.asBool(json['shuffle_enabled']) ?? false,
      preferredQuality:
          PlaybackQuality.tryFromWire(
            JsonParsers.asString(json['preferred_quality']),
          ) ??
          PlaybackQuality.auto,
    );
  }
}

/// Persistence contract for safely saving and restoring playback queue state.
abstract interface class PlaybackQueueStorage {
  Future<void> saveSnapshot(PlaybackQueueSnapshot snapshot);
  Future<PlaybackQueueSnapshot?> loadSnapshot();
  Future<void> clear();
}

/// Hive-backed non-sensitive playback queue storage.
class HivePlaybackQueueStorage implements PlaybackQueueStorage {
  HivePlaybackQueueStorage({this.boxName = defaultBoxName, Box<dynamic>? box})
    : _explicitBox = box;

  static const String defaultBoxName = 'boycott_playback_state';
  static const String _snapshotKey = 'queue_snapshot_v1';

  final String boxName;
  final Box<dynamic>? _explicitBox;

  Future<Box<dynamic>> _openBox() async {
    if (_explicitBox != null) {
      return _explicitBox;
    }
    if (Hive.isBoxOpen(boxName)) {
      return Hive.box<dynamic>(boxName);
    }
    return Hive.openBox<dynamic>(boxName);
  }

  @override
  Future<void> saveSnapshot(PlaybackQueueSnapshot snapshot) async {
    final box = await _openBox();
    await box.put(_snapshotKey, jsonEncode(snapshot.toJson()));
  }

  @override
  Future<PlaybackQueueSnapshot?> loadSnapshot() async {
    try {
      final box = await _openBox();
      final raw = box.get(_snapshotKey);
      if (raw == null) {
        return null;
      }
      final decoded = raw is String ? jsonDecode(raw) : raw;
      if (decoded is! Map) {
        return null;
      }
      return PlaybackQueueSnapshot.fromJson(Map<String, dynamic>.from(decoded));
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> clear() async {
    final box = await _openBox();
    await box.delete(_snapshotKey);
  }
}

/// In-memory [PlaybackQueueStorage] used in unit tests without disk I/O.
class InMemoryPlaybackQueueStorage implements PlaybackQueueStorage {
  PlaybackQueueSnapshot? _snapshot;

  @override
  Future<void> saveSnapshot(PlaybackQueueSnapshot snapshot) async {
    _snapshot = snapshot;
  }

  @override
  Future<PlaybackQueueSnapshot?> loadSnapshot() async => _snapshot;

  @override
  Future<void> clear() async {
    _snapshot = null;
  }
}
