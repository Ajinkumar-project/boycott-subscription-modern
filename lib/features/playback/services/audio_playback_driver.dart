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
  Future<void> setSkipSilence(bool enabled);
  Future<void> setEqualizerPreset(String preset, {List<num>? bands});
  Future<void> dispose();
}

/// Production [AudioPlaybackDriver] backed by the single app-wide [AudioPlayer].
class JustAudioPlaybackDriver implements AudioPlaybackDriver {
  JustAudioPlaybackDriver({
    required AudioPlayer player,
    AndroidEqualizer? androidEqualizer,
    this.ownsPlayer = false,
  }) : _player = player,
       _androidEqualizer = androidEqualizer {
    _bindStreams();
  }

  final AudioPlayer _player;
  final AndroidEqualizer? _androidEqualizer;
  final bool ownsPlayer;
  int _equalizerEpoch = 0;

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
    final isAutoplayBlocked =
        lower.contains('notallowederror') ||
        lower.contains("didn't interact") ||
        lower.contains('autoplay');
    final is401 = RegExp(
      r'(\b401\b|unauthorized|http\s*401|status[:\s]+401)',
      caseSensitive: false,
    ).hasMatch(text);
    final isNetwork =
        !is401 &&
        !isAutoplayBlocked &&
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
          : isAutoplayBlocked
          ? 'Browser blocked automatic playback. Tap Play to start listening.'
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
      // `just_audio`'s play() resolves only when playback pauses, stops,
      // completes, or errors. Dispatch it without awaiting track completion so
      // PlayerBloc/UI/notification states stay synchronized in real time.
      final playFuture = _player.play();
      unawaited(playFuture.catchError(_forwardError));
      await Future<void>.delayed(Duration.zero);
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
  Future<void> setSkipSilence(bool enabled) async {
    try {
      await _player.setSkipSilenceEnabled(enabled);
    } on NoSuchMethodError {
      // Ignore if test double omits skip-silence setter.
    } on UnsupportedError {
      // Unsupported (or unimplemented) on non-Android targets.
    } catch (_) {
      // Degrade gracefully when platform plugin does not support skip-silence.
    }
  }

  @override
  Future<void> setEqualizerPreset(String preset, {List<num>? bands}) async {
    final equalizer = _androidEqualizer;
    if (equalizer == null || _disposed) {
      return;
    }

    final normalized = preset.trim().toLowerCase();
    final epoch = ++_equalizerEpoch;
    final hasCustomBands = bands != null && bands.any((b) => b.toDouble() != 0);
    final enableEq =
        (normalized.isNotEmpty && normalized != 'flat') || hasCustomBands;

    try {
      await equalizer.setEnabled(enableEq);
    } catch (_) {
      return;
    }

    if (!enableEq) {
      unawaited(
        _applyEqualizerGains(equalizer, epoch, const <double>[0, 0, 0, 0, 0]),
      );
      return;
    }

    final gains = (bands != null && bands.isNotEmpty)
        ? bands.map((value) => value.toDouble()).toList(growable: false)
        : _presetGains(normalized);
    unawaited(_applyEqualizerGains(equalizer, epoch, gains));
  }

  Future<void> _applyEqualizerGains(
    AndroidEqualizer equalizer,
    int epoch,
    List<double> targetGains,
  ) async {
    try {
      final params = await equalizer.parameters;
      if (_disposed || epoch != _equalizerEpoch || params.bands.isEmpty) {
        return;
      }
      final count = params.bands.length;
      for (var i = 0; i < count; i++) {
        final rawGain = targetGains.isEmpty
            ? 0.0
            : (i < targetGains.length ? targetGains[i] : targetGains.last);
        final clamped = rawGain
            .clamp(params.minDecibels, params.maxDecibels)
            .toDouble();
        await params.bands[i].setGain(clamped);
      }
    } catch (_) {
      // Best-effort hardware EQ application; never fail active playback.
    }
  }

  static List<double> _presetGains(String preset) {
    return switch (preset) {
      'rock' => const <double>[4.0, 2.0, -1.0, 2.0, 4.0],
      'pop' => const <double>[-1.0, 2.0, 4.0, 2.0, -1.0],
      'jazz' => const <double>[3.0, 1.0, -1.0, 1.0, 3.0],
      'classical' => const <double>[4.0, 2.0, -1.0, 2.0, 3.0],
      'bass_boost' => const <double>[6.0, 4.0, 0.0, 0.0, 0.0],
      'vocal' => const <double>[-2.0, 0.0, 4.0, 3.0, 0.0],
      _ => const <double>[0.0, 0.0, 0.0, 0.0, 0.0],
    };
  }

  /// Resolves decibel gains clamped to `[minDecibels, maxDecibels]` for the
  /// hardware equalizer bands.
  static List<double> resolveEqualizerBandGains({
    required int bandCount,
    required String preset,
    List<num>? explicitBands,
    double minDecibels = -15.0,
    double maxDecibels = 15.0,
  }) {
    if (bandCount <= 0) {
      return const <double>[];
    }

    final normalizedPreset = preset.trim().toLowerCase();
    if (explicitBands != null && explicitBands.isNotEmpty) {
      return List<double>.generate(bandCount, (index) {
        final raw = index < explicitBands.length
            ? explicitBands[index].toDouble()
            : 0.0;
        return raw.clamp(minDecibels, maxDecibels);
      }, growable: false);
    }

    const presetCurves = <String, List<double>>{
      'flat': <double>[0.0, 0.0, 0.0, 0.0, 0.0],
      'rock': <double>[4.0, 2.0, -1.0, 2.5, 4.0],
      'pop': <double>[-1.0, 2.0, 3.5, 2.0, -0.5],
      'jazz': <double>[2.5, 1.0, -1.5, 1.5, 3.0],
      'classical': <double>[3.0, 1.5, -1.0, 2.0, 3.5],
      'bass_boost': <double>[5.5, 3.5, 0.5, 0.0, 0.0],
      'vocal': <double>[-1.5, 0.5, 3.5, 3.0, 0.5],
    };

    final curve = presetCurves[normalizedPreset] ?? presetCurves['flat']!;
    return List<double>.generate(bandCount, (index) {
      final curveIdx = bandCount == 1
          ? 0
          : ((index * (curve.length - 1)) / (bandCount - 1)).round().clamp(
              0,
              curve.length - 1,
            );
      return curve[curveIdx].clamp(minDecibels, maxDecibels);
    }, growable: false);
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
