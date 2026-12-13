import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';

/// Normalized driver-level processing stage decoupled from `just_audio` types
/// where useful across tests and UI layers.
enum DriverProcessingState { idle, loading, buffering, ready, completed }

/// Snapshot of active player transport state emitted by [AudioPlaybackDriver].
@immutable
class DriverPlaybackSnapshot {
  const DriverPlaybackSnapshot({
    required this.processingState,
    required this.playing,
  });

  final DriverProcessingState processingState;
  final bool playing;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is DriverPlaybackSnapshot &&
            other.processingState == processingState &&
            other.playing == playing);
  }

  @override
  int get hashCode => Object.hash(processingState, playing);
}

/// Typed playback stream error emitted or thrown by [AudioPlaybackDriver].
class DriverPlaybackError implements Exception {
  const DriverPlaybackError({
    required this.message,
    this.httpStatusCode,
    this.isUnauthorized = false,
    this.isNetworkError = false,
    this.isInterrupted = false,
    this.cause,
  });

  final String message;
  final int? httpStatusCode;
  final bool isUnauthorized;
  final bool isNetworkError;
  final bool isInterrupted;
  final Object? cause;

  @override
  String toString() =>
      'DriverPlaybackError(httpStatusCode: $httpStatusCode, '
      'isUnauthorized: $isUnauthorized, isNetworkError: $isNetworkError, '
      'isInterrupted: $isInterrupted, message: $message)';
}

/// Low-level cross-platform audio driver abstraction wrapped by
/// `BoycottAudioHandler`.
///
/// Using this interface guarantees only one `AudioPlayer` instance exists in
/// production while allowing deterministic unit tests without platform codecs.
abstract interface class AudioPlaybackDriver {
  Stream<DriverPlaybackSnapshot> get playbackSnapshotStream;
  Stream<Duration> get positionStream;
  Stream<Duration?> get durationStream;
  Stream<Duration> get bufferedPositionStream;
  Stream<double> get volumeStream;
  Stream<DriverPlaybackError> get errorStream;

  bool get playing;
  Duration get position;
  Duration? get duration;

  Future<void> setAudioSource({
    required Uri uri,
    required MediaItem mediaItem,
    Duration initialPosition = Duration.zero,
    bool preload = true,
  });

  Future<void> play();
  Future<void> pause();
  Future<void> stop();
  Future<void> seek(Duration position);
  Future<void> setVolume(double volume);
  Future<void> dispose();
}

/// Production [AudioPlaybackDriver] backed by the single app-wide [AudioPlayer].
class JustAudioPlaybackDriver implements AudioPlaybackDriver {
  JustAudioPlaybackDriver({
    required AudioPlayer player,
    this.ownsPlayer = false,
  }) : _player = player {
    _bindStreams();
  }

  final AudioPlayer _player;
  final bool ownsPlayer;

  final StreamController<DriverPlaybackSnapshot> _snapshotController =
      StreamController<DriverPlaybackSnapshot>.broadcast();
  final StreamController<Duration> _positionController =
      StreamController<Duration>.broadcast();
  final StreamController<Duration?> _durationController =
      StreamController<Duration?>.broadcast();
  final StreamController<Duration> _bufferedController =
      StreamController<Duration>.broadcast();
  final StreamController<double> _volumeController =
      StreamController<double>.broadcast();
  final StreamController<DriverPlaybackError> _errorController =
      StreamController<DriverPlaybackError>.broadcast();

  final List<StreamSubscription<dynamic>> _subscriptions =
      <StreamSubscription<dynamic>>[];
  bool _disposed = false;

  void _bindStreams() {
    _subscribe<PlayerState>(
      () => _player.playerStateStream,
      onData: (state) {
        if (_snapshotController.isClosed) return;
        _snapshotController.add(
          DriverPlaybackSnapshot(
            processingState: _mapProcessingState(state.processingState),
            playing: state.playing,
          ),
        );
      },
      onError: _forwardError,
    );

    _subscribe<Duration>(
      () => _player.positionStream,
      onData: (pos) {
        if (!_positionController.isClosed) {
          _positionController.add(pos);
        }
      },
      onError: _forwardError,
    );

    _subscribe<Duration?>(
      () => _player.durationStream,
      onData: (dur) {
        if (!_durationController.isClosed) {
          _durationController.add(dur);
        }
      },
      onError: _forwardError,
    );

    _subscribe<Duration>(
      () => _player.bufferedPositionStream,
      onData: (buffered) {
        if (!_bufferedController.isClosed) {
          _bufferedController.add(buffered);
        }
      },
      onError: _forwardError,
    );

    _subscribe<double>(
      () => _player.volumeStream,
      onData: (vol) {
        if (!_volumeController.isClosed) {
          _volumeController.add(vol);
        }
      },
      onError: _forwardError,
    );

    _subscribe<PlaybackEvent>(
      () => _player.playbackEventStream,
      onData: (_) {},
      onError: _forwardError,
    );
  }

  void _subscribe<T>(
    Stream<T> Function() getter, {
    required void Function(T event) onData,
    required void Function(Object error, StackTrace stackTrace) onError,
  }) {
    try {
      final stream = getter();
      _subscriptions.add(
        stream.listen(onData, onError: onError, cancelOnError: false),
      );
    } on NoSuchMethodError {
      // Allows lightweight AudioPlayer test doubles that only implement core
      // streams to remain compatible without runtime failures.
    }
  }

  void _forwardError(Object error, StackTrace stackTrace) {
    if (_disposed || _errorController.isClosed) {
      return;
    }
    final mapped = classifyPlaybackError(error);
    if (!mapped.isInterrupted) {
      _errorController.add(mapped);
    }
  }

  static DriverProcessingState _mapProcessingState(ProcessingState state) {
    return switch (state) {
      ProcessingState.idle => DriverProcessingState.idle,
      ProcessingState.loading => DriverProcessingState.loading,
      ProcessingState.buffering => DriverProcessingState.buffering,
      ProcessingState.ready => DriverProcessingState.ready,
      ProcessingState.completed => DriverProcessingState.completed,
    };
  }

  /// Classifies raw `just_audio` / platform exceptions without logging any
  /// URLs or `?st=` stream tickets.
  static DriverPlaybackError classifyPlaybackError(Object error) {
    if (error is DriverPlaybackError) {
      return error;
    }
    if (error is PlayerInterruptedException) {
      return DriverPlaybackError(
        message: error.message ?? 'Playback load was interrupted.',
        isInterrupted: true,
        cause: error,
      );
    }
    if (error is PlayerException) {
      final rawMessage = error.message ?? 'Audio source playback error.';
      final lower = rawMessage.toLowerCase();
      final is401 =
          error.code == 401 ||
          RegExp(
            r'(\b401\b|unauthorized|status[:\s]+401|response code[:\s]+401)',
            caseSensitive: false,
          ).hasMatch(rawMessage);
      final isNetwork =
          !is401 &&
          (lower.contains('network') ||
              lower.contains('socket') ||
              lower.contains('timeout') ||
              lower.contains('timed out') ||
              lower.contains('failed host lookup') ||
              lower.contains('connection') ||
              lower.contains('unable to connect') ||
              lower.contains('failed to fetch'));
      return DriverPlaybackError(
        message: is401
            ? 'Stream authorization expired (HTTP 401).'
            : _sanitizeMessage(rawMessage),
        httpStatusCode: is401 ? 401 : null,
        isUnauthorized: is401,
        isNetworkError: isNetwork,
        cause: error,
      );
    }

    final text = error.toString();
    final lower = text.toLowerCase();
    final is401 = RegExp(
      r'(\b401\b|unauthorized|http\s*401|status[:\s]+401)',
      caseSensitive: false,
    ).hasMatch(text);
    final isNetwork =
        !is401 &&
        (lower.contains('socketexception') ||
            lower.contains('network') ||
            lower.contains('timeout') ||
            lower.contains('timed out') ||
            lower.contains('failed host lookup') ||
            lower.contains('connection') ||
            lower.contains('unreachable'));

    return DriverPlaybackError(
      message: is401
          ? 'Stream authorization expired (HTTP 401).'
          : _sanitizeMessage(text),
      httpStatusCode: is401 ? 401 : null,
      isUnauthorized: is401,
      isNetworkError: isNetwork,
      cause: error,
    );
  }

  static String _sanitizeMessage(String raw) {
    return raw.replaceAll(
      RegExp(r'([?&]st=)[^&\s]+', caseSensitive: false),
      r'$1[REDACTED]',
    );
  }

  @override
  Stream<DriverPlaybackSnapshot> get playbackSnapshotStream =>
      _snapshotController.stream;

  @override
  Stream<Duration> get positionStream => _positionController.stream;

  @override
  Stream<Duration?> get durationStream => _durationController.stream;

  @override
  Stream<Duration> get bufferedPositionStream => _bufferedController.stream;

  @override
  Stream<double> get volumeStream => _volumeController.stream;

  @override
  Stream<DriverPlaybackError> get errorStream => _errorController.stream;

  @override
  bool get playing {
    try {
      return _player.playing;
    } on NoSuchMethodError {
      return false;
    }
  }

  @override
  Duration get position {
    try {
      return _player.position;
    } on NoSuchMethodError {
      return Duration.zero;
    }
  }

  @override
  Duration? get duration {
    try {
      return _player.duration;
    } on NoSuchMethodError {
      return null;
    }
  }

  @override
  Future<void> setAudioSource({
    required Uri uri,
    required MediaItem mediaItem,
    Duration initialPosition = Duration.zero,
    bool preload = true,
  }) async {
    try {
      final source = AudioSource.uri(uri, tag: mediaItem);
      await _player.setAudioSource(
        source,
        initialPosition: initialPosition,
        preload: preload,
      );
    } catch (error) {
      throw classifyPlaybackError(error);
    }
  }

  @override
  Future<void> play() async {
    try {
      await _player.play();
    } catch (error) {
      throw classifyPlaybackError(error);
    }
  }

  @override
  Future<void> pause() async {
    try {
      await _player.pause();
    } catch (error) {
      throw classifyPlaybackError(error);
    }
  }

  @override
  Future<void> stop() async {
    try {
      await _player.stop();
    } catch (error) {
      throw classifyPlaybackError(error);
    }
  }

  @override
  Future<void> seek(Duration position) async {
    try {
      await _player.seek(position);
    } catch (error) {
      throw classifyPlaybackError(error);
    }
  }

  @override
  Future<void> setVolume(double volume) async {
    try {
      await _player.setVolume(volume.clamp(0.0, 1.0));
    } on NoSuchMethodError {
      // Ignore if test double omits volume setter.
    } catch (error) {
      throw classifyPlaybackError(error);
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    for (final sub in _subscriptions) {
      await sub.cancel();
    }
    _subscriptions.clear();
    await _snapshotController.close();
    await _positionController.close();
    await _durationController.close();
    await _bufferedController.close();
    await _volumeController.close();
    await _errorController.close();
    if (ownsPlayer) {
      await _player.dispose();
    }
  }
}
