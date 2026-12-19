import 'dart:async';
import 'dart:convert';

import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/features/playback/models/playback_models.dart';
import 'package:boycott_subscription/features/playback/models/queue_item.dart';
import 'package:boycott_subscription/features/playback/repositories/playback_repository.dart';
import 'package:hive/hive.dart';

/// Backend telemetry endpoint target.
enum TelemetryEndpoint { events, progress }

/// Queued telemetry item awaiting network connectivity recovery.
class QueuedTelemetryEntry {
  const QueuedTelemetryEntry({
    required this.endpoint,
    required this.payload,
    required this.queuedAt,
  });

  final TelemetryEndpoint endpoint;
  final Map<String, dynamic> payload;
  final DateTime queuedAt;

  PlaybackTelemetryRequest toRequest() {
    final rawSong = JsonParsers.asMap(payload['song']);
    return PlaybackTelemetryRequest(
      sessionId: JsonParsers.asString(payload['session_id']) ?? '',
      song: rawSong != null ? NormalizedSong.fromJson(rawSong) : null,
      providerId: JsonParsers.asString(payload['provider_id']),
      sourceContext: JsonParsers.asString(payload['source_context']),
      playedSeconds: JsonParsers.asInt(payload['played_seconds']) ?? 0,
      positionSeconds: JsonParsers.asInt(payload['position_seconds']) ?? 0,
      completed: JsonParsers.asBool(payload['completed']) ?? false,
      skipped: JsonParsers.asBool(payload['skipped']) ?? false,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'endpoint': endpoint.name,
    'payload': payload,
    'queued_at': queuedAt.toUtc().toIso8601String(),
  };

  factory QueuedTelemetryEntry.fromJson(Map<String, dynamic> json) {
    final rawEndpoint = JsonParsers.asString(json['endpoint']);
    final endpoint = rawEndpoint == TelemetryEndpoint.progress.name
        ? TelemetryEndpoint.progress
        : TelemetryEndpoint.events;
    return QueuedTelemetryEntry(
      endpoint: endpoint,
      payload: JsonParsers.requireMap(json['payload'], context: 'telemetry'),
      queuedAt:
          JsonParsers.asDateTime(json['queued_at']) ?? DateTime.now().toUtc(),
    );
  }
}

/// Persistent FIFO queue boundary for offline/transient playback telemetry.
abstract interface class PlaybackTelemetryQueueStorage {
  Future<void> enqueue(QueuedTelemetryEntry entry);
  Future<List<QueuedTelemetryEntry>> readAll();
  Future<void> replaceAll(List<QueuedTelemetryEntry> entries);
  Future<void> clear();
}

/// Hive-backed offline telemetry queue keeping at most [maxEntries] records.
class HivePlaybackTelemetryQueueStorage
    implements PlaybackTelemetryQueueStorage {
  HivePlaybackTelemetryQueueStorage({
    this.boxName = defaultBoxName,
    this.maxEntries = 200,
    Box<dynamic>? box,
  }) : _explicitBox = box;

  static const String defaultBoxName = 'boycott_playback_telemetry_queue';
  static const String _entriesKey = 'pending_entries_v1';

  final String boxName;
  final int maxEntries;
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
  Future<void> enqueue(QueuedTelemetryEntry entry) async {
    final current = (await readAll()).toList(growable: true);
    current.add(entry);
    if (current.length > maxEntries) {
      current.removeRange(0, current.length - maxEntries);
    }
    await replaceAll(current);
  }

  @override
  Future<List<QueuedTelemetryEntry>> readAll() async {
    try {
      final box = await _openBox();
      final raw = box.get(_entriesKey);
      if (raw == null) return const <QueuedTelemetryEntry>[];
      final decoded = raw is String ? jsonDecode(raw) : raw;
      final maps = JsonParsers.asMapList(decoded);
      return maps.map(QueuedTelemetryEntry.fromJson).toList(growable: false);
    } catch (_) {
      return const <QueuedTelemetryEntry>[];
    }
  }

  @override
  Future<void> replaceAll(List<QueuedTelemetryEntry> entries) async {
    final box = await _openBox();
    if (entries.isEmpty) {
      await box.delete(_entriesKey);
      return;
    }
    await box.put(
      _entriesKey,
      jsonEncode(entries.map((e) => e.toJson()).toList(growable: false)),
    );
  }

  @override
  Future<void> clear() async {
    final box = await _openBox();
    await box.delete(_entriesKey);
  }
}

/// In-memory [PlaybackTelemetryQueueStorage] for unit tests.
class InMemoryPlaybackTelemetryQueueStorage
    implements PlaybackTelemetryQueueStorage {
  InMemoryPlaybackTelemetryQueueStorage({this.maxEntries = 200});

  final int maxEntries;
  final List<QueuedTelemetryEntry> _entries = <QueuedTelemetryEntry>[];

  @override
  Future<void> enqueue(QueuedTelemetryEntry entry) async {
    _entries.add(entry);
    if (_entries.length > maxEntries) {
      _entries.removeRange(0, _entries.length - maxEntries);
    }
  }

  @override
  Future<List<QueuedTelemetryEntry>> readAll() async =>
      List<QueuedTelemetryEntry>.unmodifiable(_entries);

  @override
  Future<void> replaceAll(List<QueuedTelemetryEntry> entries) async {
    _entries
      ..clear()
      ..addAll(entries);
  }

  @override
  Future<void> clear() async => _entries.clear();
}

/// Coordinates playback session telemetry (`POST /api/playback/events/` and
/// `POST /api/playback/progress/`) without ever blocking audio playback.
///
/// Guarantees:
/// - Unique `session_id` per track playback session.
/// - Deduplicated `start`, `completed`, and `skipped` emissions.
/// - Throttled progress heartbeats (default every 15s, never every second).
/// - Graceful handling of `{"recorded": false, "reason": "privacy_setting"}`.
/// - Offline / transient retry queue persisted safely and flushed on recovery.
class PlaybackTelemetryService {
  PlaybackTelemetryService({
    required PlaybackRepository playbackRepository,
    PlaybackTelemetryQueueStorage? queueStorage,
    this.progressInterval = const Duration(seconds: 15),
    DateTime Function()? clock,
  }) : _playbackRepository = playbackRepository,
       _queueStorage = queueStorage ?? InMemoryPlaybackTelemetryQueueStorage(),
       _clock = clock ?? DateTime.now;

  final PlaybackRepository _playbackRepository;
  final PlaybackTelemetryQueueStorage _queueStorage;
  final Duration progressInterval;
  final DateTime Function() _clock;

  String? _sessionId;
  QueueItem? _activeTrack;
  Duration _accumulatedPlayed = Duration.zero;
  DateTime? _activePlayAnchor;
  DateTime? _lastProgressSentAt;
  bool _startSent = false;
  bool _terminalSent = false;
  bool _privacySuppressed = false;
  bool _localPrivacySuppression = false;
  int _sessionCounter = 0;

  Future<void>? _inFlightFlush;

  String? get currentSessionId => _sessionId;
  bool get isLocallyPrivacySuppressed => _localPrivacySuppression;
  bool get isPrivacySuppressedForSession =>
      _privacySuppressed || _localPrivacySuppression;

  /// Enforces local privacy preferences (`privateListeningMode` or
  /// `!recordListeningHistory`) across all playback sessions immediately.
  void setLocalPrivacySuppression(bool suppressed) {
    _localPrivacySuppression = suppressed;
  }

  bool get _isSuppressed => _privacySuppressed || _localPrivacySuppression;

  /// Begins or activates telemetry for [track] when playback actually plays.
  Future<void> onTrackStarted(
    QueueItem track, {
    Duration position = Duration.zero,
  }) async {
    final isNewSession =
        _sessionId == null ||
        _terminalSent ||
        _activeTrack?.providerId != track.providerId;

    if (isNewSession) {
      _sessionCounter++;
      _sessionId = 'bs_${_clock().microsecondsSinceEpoch}_$_sessionCounter';
      _activeTrack = track;
      _accumulatedPlayed = Duration.zero;
      _activePlayAnchor = _clock();
      _lastProgressSentAt = _clock();
      _startSent = false;
      _terminalSent = false;
      _privacySuppressed = false;
    } else {
      _activeTrack = track;
      _activePlayAnchor ??= _clock();
    }

    if (_startSent || _isSuppressed) {
      return;
    }
    _startSent = true;
    await _dispatch(
      TelemetryEndpoint.events,
      _buildRequest(
        track: track,
        position: position,
        completed: false,
        skipped: false,
      ),
    );
  }

  /// Records a pause milestone after accumulating active playback seconds.
  Future<void> onPaused(Duration position) async {
    final track = _activeTrack;
    if (track == null || _sessionId == null || _terminalSent) {
      return;
    }
    _flushPlayAnchor();
    if (_isSuppressed) return;

    await _dispatch(
      TelemetryEndpoint.events,
      _buildRequest(
        track: track,
        position: position,
        completed: false,
        skipped: false,
      ),
    );
  }

  /// Records a resume milestone after a pause.
  Future<void> onResumed(Duration position) async {
    final track = _activeTrack;
    if (track == null || _sessionId == null || _terminalSent) {
      return;
    }
    if (!_startSent) {
      await onTrackStarted(track, position: position);
      return;
    }
    _activePlayAnchor ??= _clock();
    _lastProgressSentAt ??= _clock();
    if (_isSuppressed) return;

    await _dispatch(
      TelemetryEndpoint.events,
      _buildRequest(
        track: track,
        position: position,
        completed: false,
        skipped: false,
      ),
    );
  }

  /// Throttled progress heartbeat invoked as position updates arrive.
  Future<void> onPositionUpdated(
    Duration position, {
    required bool isPlaying,
  }) async {
    final track = _activeTrack;
    if (!isPlaying ||
        track == null ||
        _sessionId == null ||
        _terminalSent ||
        _isSuppressed) {
      return;
    }

    final now = _clock();
    _activePlayAnchor ??= now;

    final lastSent = _lastProgressSentAt;
    if (lastSent != null && now.difference(lastSent) < progressInterval) {
      return;
    }

    _flushPlayAnchor();
    _activePlayAnchor = now;
    _lastProgressSentAt = now;

    await _dispatch(
      TelemetryEndpoint.progress,
      _buildRequest(
        track: track,
        position: position,
        completed: false,
        skipped: false,
      ),
    );
  }

  /// Records a single track completion event for the active session.
  Future<void> onCompleted(Duration position) async {
    final track = _activeTrack;
    if (track == null || _sessionId == null || _terminalSent) {
      return;
    }
    _flushPlayAnchor();
    _terminalSent = true;
    if (_isSuppressed) return;

    await _dispatch(
      TelemetryEndpoint.events,
      _buildRequest(
        track: track,
        position: position,
        completed: true,
        skipped: false,
      ),
    );
  }

  /// Records a single track skip event when switching away before completion.
  Future<void> onSkipped(Duration position) async {
    final track = _activeTrack;
    if (track == null || _sessionId == null || !_startSent || _terminalSent) {
      return;
    }
    _flushPlayAnchor();
    _terminalSent = true;
    if (_isSuppressed) return;

    await _dispatch(
      TelemetryEndpoint.events,
      _buildRequest(
        track: track,
        position: position,
        completed: false,
        skipped: true,
      ),
    );
  }

  /// Ends active session state (for example on Stop/Clear) without sending a
  /// duplicate terminal event if already finalized.
  void resetSession() {
    _sessionId = null;
    _activeTrack = null;
    _accumulatedPlayed = Duration.zero;
    _activePlayAnchor = null;
    _lastProgressSentAt = null;
    _startSent = false;
    _terminalSent = false;
    _privacySuppressed = false;
  }

  /// Attempts to drain queued offline telemetry entries in FIFO order.
  Future<int> flushPending() {
    if (_localPrivacySuppression) {
      return Future<int>.value(0);
    }
    final existing = _inFlightFlush;
    if (existing != null) {
      return existing.then((_) => 0);
    }
    final completer = Completer<void>();
    _inFlightFlush = completer.future;

    return _runFlush().whenComplete(() {
      _inFlightFlush = null;
      if (!completer.isCompleted) {
        completer.complete();
      }
    });
  }

  Future<int> _runFlush() async {
    final pending = await _queueStorage.readAll();
    if (pending.isEmpty) {
      return 0;
    }

    var sentCount = 0;
    var index = 0;
    while (index < pending.length) {
      final entry = pending[index];
      try {
        final request = entry.toRequest();
        final response = entry.endpoint == TelemetryEndpoint.progress
            ? await _playbackRepository.recordProgress(request)
            : await _playbackRepository.recordEvent(request);
        if (!response.recorded && response.reason == 'privacy_setting') {
          sentCount++;
          index++;
          continue;
        }
        sentCount++;
        index++;
      } on ValidationFailure {
        // Drop malformed historical item so the queue cannot wedge permanently.
        index++;
      } catch (_) {
        // Stop draining on connectivity/backend failure; preserve remaining items.
        break;
      }
    }

    if (index > 0) {
      final remaining = pending.sublist(index);
      await _queueStorage.replaceAll(remaining);
    }
    return sentCount;
  }

  Future<void> _dispatch(
    TelemetryEndpoint endpoint,
    PlaybackTelemetryRequest request,
  ) async {
    try {
      final response = endpoint == TelemetryEndpoint.progress
          ? await _playbackRepository.recordProgress(request)
          : await _playbackRepository.recordEvent(request);
      if (!response.recorded && response.reason == 'privacy_setting') {
        _privacySuppressed = true;
        return;
      }
      // Best-effort opportunistic flush once an online telemetry call succeeds.
      unawaited(flushPending());
    } on ValidationFailure {
      // Do not retry invalid requests indefinitely.
    } catch (_) {
      // Enqueue temporary connectivity/server/auth failures for silent retry.
      try {
        await _queueStorage.enqueue(
          QueuedTelemetryEntry(
            endpoint: endpoint,
            payload: request.toJson(),
            queuedAt: _clock().toUtc(),
          ),
        );
      } catch (_) {
        // Telemetry storage errors must never disrupt audio playback.
      }
    }
  }

  void _flushPlayAnchor() {
    final anchor = _activePlayAnchor;
    if (anchor == null) return;
    final elapsed = _clock().difference(anchor);
    if (elapsed > Duration.zero) {
      _accumulatedPlayed += elapsed;
    }
    _activePlayAnchor = null;
  }

  PlaybackTelemetryRequest _buildRequest({
    required QueueItem track,
    required Duration position,
    required bool completed,
    required bool skipped,
  }) {
    final posSeconds = position.inSeconds < 0 ? 0 : position.inSeconds;
    final totalPlayed = _accumulatedPlayed.inSeconds;
    return PlaybackTelemetryRequest(
      sessionId: _sessionId!,
      song: track.song,
      providerId: track.providerId.isNotEmpty
          ? track.providerId
          : track.song.effectiveProviderId,
      sourceContext: track.sourceContext,
      playedSeconds: totalPlayed < 0 ? 0 : totalPlayed,
      positionSeconds: posSeconds,
      completed: completed,
      skipped: skipped,
    );
  }
}
