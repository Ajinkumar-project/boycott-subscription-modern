import 'dart:async';

import 'package:audio_session/audio_session.dart';
import 'package:boycott_subscription/core/platform/platform_capabilities.dart';

/// Platform-neutral adapter over `audio_session` so interruption and
/// `becomingNoisy` handling can be unit-tested without native plugins.
abstract interface class AudioSessionAdapter {
  /// Configures the OS audio session for music playback.
  Future<void> configureMusicSession();

  /// Stream of OS audio interruption begin/end events.
  Stream<AudioInterruptionEvent> get interruptionEventStream;

  /// Stream emitting whenever audio output becomes noisy (e.g., headphone
  /// disconnect or Bluetooth audio route drop).
  Stream<void> get becomingNoisyEventStream;
}

/// Production [AudioSessionAdapter] backed by `AudioSession.instance`.
class PlatformAudioSessionAdapter implements AudioSessionAdapter {
  PlatformAudioSessionAdapter({Future<AudioSession> Function()? instanceLoader})
    : _instanceLoader = instanceLoader ?? (() => AudioSession.instance);

  final Future<AudioSession> Function() _instanceLoader;
  AudioSession? _cachedSession;

  Future<AudioSession> _resolveSession() async {
    return _cachedSession ??= await _instanceLoader();
  }

  @override
  Future<void> configureMusicSession() async {
    final session = await _resolveSession();
    await session.configure(const AudioSessionConfiguration.music());
  }

  @override
  Stream<AudioInterruptionEvent> get interruptionEventStream async* {
    final session = await _resolveSession();
    yield* session.interruptionEventStream;
  }

  @override
  Stream<void> get becomingNoisyEventStream async* {
    final session = await _resolveSession();
    yield* session.becomingNoisyEventStream;
  }
}

/// Coordinates OS audio-session configuration, interruptions, audio ducking,
/// and `becomingNoisy` events for playback without duplicate subscriptions or
/// unintended auto-resumption.
class AudioSessionCoordinator {
  AudioSessionCoordinator({
    required PlatformCapabilities capabilities,
    AudioSessionAdapter? adapter,
    this.duckVolumeFactor = 0.35,
  }) : _capabilities = capabilities,
       _adapter = adapter ?? PlatformAudioSessionAdapter();

  final PlatformCapabilities _capabilities;
  final AudioSessionAdapter _adapter;

  /// Multiplier applied to the current volume while transiently ducked.
  final double duckVolumeFactor;

  StreamSubscription<AudioInterruptionEvent>? _interruptionSubscription;
  StreamSubscription<void>? _becomingNoisySubscription;

  bool Function()? _isPlaybackActive;
  double Function()? _getCurrentVolume;
  void Function()? _onPauseRequested;
  void Function()? _onResumeRequested;
  void Function(double volume)? _onDuckVolumeChanged;

  bool _initializing = false;
  bool _initialized = false;
  bool _disposed = false;
  bool _pausedByInterruption = false;
  double? _preDuckVolume;

  bool get isSupported => _capabilities.supportsAudioSession;
  bool get isInitialized => _initialized;
  bool get isDisposed => _disposed;
  bool get pausedByInterruption => _pausedByInterruption;
  bool get isDucked => _preDuckVolume != null;

  /// Binds playback callbacks and starts listening to audio-session events on
  /// supported platforms. Idempotent and safe to call multiple times.
  Future<void> initialize({
    required bool Function() isPlaybackActive,
    required double Function() getCurrentVolume,
    required void Function() onPauseRequested,
    required void Function() onResumeRequested,
    required void Function(double volume) onDuckVolumeChanged,
  }) async {
    if (_disposed || _initialized || _initializing || !isSupported) {
      return;
    }

    _initializing = true;
    _isPlaybackActive = isPlaybackActive;
    _getCurrentVolume = getCurrentVolume;
    _onPauseRequested = onPauseRequested;
    _onResumeRequested = onResumeRequested;
    _onDuckVolumeChanged = onDuckVolumeChanged;

    try {
      await _adapter.configureMusicSession();
      if (_disposed) {
        return;
      }

      await _cancelSubscriptions();

      _interruptionSubscription = _adapter.interruptionEventStream.listen(
        _handleInterruptionEvent,
        onError: (_) {
          // Platform audio-session errors must never disrupt playback state.
        },
        cancelOnError: false,
      );

      _becomingNoisySubscription = _adapter.becomingNoisyEventStream.listen(
        (_) => _handleBecomingNoisy(),
        onError: (_) {
          // Platform noisy-event errors must never disrupt playback state.
        },
        cancelOnError: false,
      );

      _initialized = true;
    } catch (_) {
      // Gracefully tolerate missing plugins or unsupported host platforms.
      await _cancelSubscriptions();
      _initialized = false;
    } finally {
      _initializing = false;
    }
  }

  /// Clears any pending interruption auto-resume intent when the user manually
  /// plays, pauses, stops, changes tracks, or clears the queue.
  void notifyUserPlaybackIntentChanged() {
    _pausedByInterruption = false;
  }

  /// Clears stored pre-duck volume if the user manually changes volume during
  /// an active duck so ending the duck never overwrites the user's new level.
  void notifyUserVolumeChanged() {
    _preDuckVolume = null;
  }

  void _handleBecomingNoisy() {
    if (_disposed) return;
    // Becoming noisy (e.g., unplugged headphones) always pauses playback and
    // must never auto-resume later.
    _pausedByInterruption = false;
    if (_isPlaybackActive?.call() ?? false) {
      _onPauseRequested?.call();
    }
  }

  void _handleInterruptionEvent(AudioInterruptionEvent event) {
    if (_disposed) return;

    if (event.begin) {
      switch (event.type) {
        case AudioInterruptionType.duck:
          final currentVolume = (_getCurrentVolume?.call() ?? 1.0).clamp(
            0.0,
            1.0,
          );
          if (_preDuckVolume == null && currentVolume > 0.0) {
            _preDuckVolume = currentVolume;
            final ducked = (currentVolume * duckVolumeFactor).clamp(0.0, 1.0);
            _onDuckVolumeChanged?.call(ducked);
          }
          break;
        case AudioInterruptionType.pause:
          if (_isPlaybackActive?.call() ?? false) {
            _pausedByInterruption = true;
            _onPauseRequested?.call();
          } else {
            _pausedByInterruption = false;
          }
          break;
        case AudioInterruptionType.unknown:
          // Indefinite/unknown interruption pauses playback without auto-resume.
          _pausedByInterruption = false;
          if (_isPlaybackActive?.call() ?? false) {
            _onPauseRequested?.call();
          }
          break;
      }
      return;
    }

    switch (event.type) {
      case AudioInterruptionType.duck:
        final restoreVolume = _preDuckVolume;
        _preDuckVolume = null;
        if (restoreVolume != null) {
          _onDuckVolumeChanged?.call(restoreVolume.clamp(0.0, 1.0));
        }
        break;
      case AudioInterruptionType.pause:
        final shouldResume = _pausedByInterruption;
        _pausedByInterruption = false;
        if (shouldResume) {
          _onResumeRequested?.call();
        }
        break;
      case AudioInterruptionType.unknown:
        _pausedByInterruption = false;
        break;
    }
  }

  Future<void> _cancelSubscriptions() async {
    final interruptionSub = _interruptionSubscription;
    _interruptionSubscription = null;
    if (interruptionSub != null) {
      await interruptionSub.cancel();
    }

    final noisySub = _becomingNoisySubscription;
    _becomingNoisySubscription = null;
    if (noisySub != null) {
      await noisySub.cancel();
    }
  }

  /// Cancels all active audio-session subscriptions and clears internal state.
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _initialized = false;
    _pausedByInterruption = false;
    _preDuckVolume = null;
    _isPlaybackActive = null;
    _getCurrentVolume = null;
    _onPauseRequested = null;
    _onResumeRequested = null;
    _onDuckVolumeChanged = null;
    await _cancelSubscriptions();
  }
}
