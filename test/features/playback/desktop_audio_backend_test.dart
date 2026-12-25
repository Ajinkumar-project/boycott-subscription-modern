import 'dart:async';

import 'package:boycott_subscription/app/platform_bootstrap_io.dart';
import 'package:boycott_subscription/core/platform/platform_capabilities.dart';
import 'package:boycott_subscription/features/playback/services/audio_playback_driver.dart';
import 'package:boycott_subscription/features/playback/services/boycott_audio_handler.dart';
import 'package:boycott_subscription/features/playback/services/desktop_audio_backend.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';

class _FakeAudioPlayer implements AudioPlayer {
  final StreamController<PlayerState> _stateController =
      StreamController<PlayerState>.broadcast();
  final StreamController<Duration> _positionController =
      StreamController<Duration>.broadcast();
  final StreamController<Duration?> _durationController =
      StreamController<Duration?>.broadcast();
  final StreamController<Duration> _bufferedController =
      StreamController<Duration>.broadcast();
  final StreamController<double> _volumeController =
      StreamController<double>.broadcast();
  final StreamController<PlaybackEvent> _eventController =
      StreamController<PlaybackEvent>.broadcast();

  bool _playing = false;
  Duration _position = Duration.zero;
  Duration? _duration;
  double _volume = 1.0;
  int disposeCalls = 0;

  @override
  Stream<PlayerState> get playerStateStream => _stateController.stream;

  @override
  Stream<Duration> get positionStream => _positionController.stream;

  @override
  Stream<Duration?> get durationStream => _durationController.stream;

  @override
  Stream<Duration> get bufferedPositionStream => _bufferedController.stream;

  @override
  Stream<double> get volumeStream => _volumeController.stream;

  @override
  Stream<PlaybackEvent> get playbackEventStream => _eventController.stream;

  @override
  bool get playing => _playing;

  @override
  Duration get position => _position;

  @override
  Duration? get duration => _duration;

  @override
  Future<Duration?> setAudioSource(
    AudioSource audioSource, {
    bool preload = true,
    int? initialIndex,
    Duration? initialPosition,
  }) async {
    _position = initialPosition ?? Duration.zero;
    _duration = const Duration(minutes: 3);
    _durationController.add(_duration);
    _stateController.add(PlayerState(false, ProcessingState.ready));
    return _duration;
  }

  @override
  Future<void> play() async {
    _playing = true;
    _stateController.add(PlayerState(true, ProcessingState.ready));
  }

  @override
  Future<void> pause() async {
    _playing = false;
    _stateController.add(PlayerState(false, ProcessingState.ready));
  }

  @override
  Future<void> stop() async {
    _playing = false;
    _position = Duration.zero;
    _stateController.add(PlayerState(false, ProcessingState.idle));
  }

  @override
  Future<void> seek(Duration? position, {int? index}) async {
    _position = position ?? Duration.zero;
    _positionController.add(_position);
  }

  @override
  Future<void> setVolume(double volume) async {
    _volume = volume;
    _volumeController.add(_volume);
  }

  @override
  Future<void> setSkipSilenceEnabled(bool enabled) async {
    throw UnsupportedError('Skip silence is Android-only');
  }

  @override
  Future<void> dispose() async {
    disposeCalls++;
    await _stateController.close();
    await _positionController.close();
    await _durationController.close();
    await _bufferedController.close();
    await _volumeController.close();
    await _eventController.close();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('DesktopAudioBackendCoordinator', () {
    test('initializes only Windows backend on Windows', () {
      final calls = <({bool linux, bool windows})>[];
      final coordinator = DesktopAudioBackendCoordinator(
        registerBackend: ({required bool linux, required bool windows}) {
          calls.add((linux: linux, windows: windows));
        },
      );

      final result = coordinator.ensureInitialized(
        PlatformCapabilities.forPlatform(AppTargetPlatform.windows),
      );

      expect(result, isTrue);
      expect(calls, const <({bool linux, bool windows})>[
        (linux: false, windows: true),
      ]);
      expect(coordinator.isInitialized, isTrue);
      expect(coordinator.isAvailable, isTrue);
      expect(coordinator.activePlatform, AppTargetPlatform.windows);
      expect(coordinator.lastError, isNull);
    });

    test('initializes only Linux backend on Linux', () {
      final calls = <({bool linux, bool windows})>[];
      final coordinator = DesktopAudioBackendCoordinator(
        registerBackend: ({required bool linux, required bool windows}) {
          calls.add((linux: linux, windows: windows));
        },
      );

      final result = coordinator.ensureInitialized(
        PlatformCapabilities.forPlatform(AppTargetPlatform.linux),
      );

      expect(result, isTrue);
      expect(calls, const <({bool linux, bool windows})>[
        (linux: true, windows: false),
      ]);
      expect(coordinator.isInitialized, isTrue);
      expect(coordinator.isAvailable, isTrue);
      expect(coordinator.activePlatform, AppTargetPlatform.linux);
      expect(coordinator.lastError, isNull);
    });

    test('skips initialization on Android, iOS, macOS, Web, and Fuchsia', () {
      for (final platform in <AppTargetPlatform>[
        AppTargetPlatform.android,
        AppTargetPlatform.ios,
        AppTargetPlatform.macos,
        AppTargetPlatform.web,
        AppTargetPlatform.fuchsia,
      ]) {
        var calls = 0;
        final coordinator = DesktopAudioBackendCoordinator(
          registerBackend: ({required bool linux, required bool windows}) {
            calls++;
          },
        );

        final caps = PlatformCapabilities.forPlatform(platform);
        expect(caps.requiresDesktopAudioBackend, isFalse);
        expect(coordinator.ensureInitialized(caps), isFalse);
        expect(calls, 0);
        expect(coordinator.isInitialized, isFalse);
        expect(coordinator.isAvailable, isFalse);
        expect(coordinator.activePlatform, isNull);
      }
    });

    test('enforces one-time initialization on repeated calls', () {
      var calls = 0;
      final coordinator = DesktopAudioBackendCoordinator(
        registerBackend: ({required bool linux, required bool windows}) {
          calls++;
        },
      );
      final linuxCaps = PlatformCapabilities.forPlatform(
        AppTargetPlatform.linux,
      );

      expect(coordinator.ensureInitialized(linuxCaps), isTrue);
      expect(coordinator.ensureInitialized(linuxCaps), isTrue);
      expect(
        coordinator.ensureInitialized(
          PlatformCapabilities.forPlatform(AppTargetPlatform.windows),
        ),
        isTrue,
      );
      expect(calls, 1);
      expect(coordinator.activePlatform, AppTargetPlatform.linux);
    });

    test('handles initialization failures safely without crashing startup', () {
      var calls = 0;
      Object? reportedError;
      final failure = StateError('libmpv.so not found');
      final coordinator = DesktopAudioBackendCoordinator(
        registerBackend: ({required bool linux, required bool windows}) {
          calls++;
          throw failure;
        },
        onError: (error, _) {
          reportedError = error;
        },
      );
      final linuxCaps = PlatformCapabilities.forPlatform(
        AppTargetPlatform.linux,
      );

      expect(coordinator.ensureInitialized(linuxCaps), isFalse);
      expect(coordinator.isInitialized, isTrue);
      expect(coordinator.isAvailable, isFalse);
      expect(coordinator.activePlatform, isNull);
      expect(coordinator.lastError, same(failure));
      expect(reportedError, same(failure));

      // Repeated call does not retry after failed attempt.
      expect(coordinator.ensureInitialized(linuxCaps), isFalse);
      expect(calls, 1);
    });

    test(
      'preserves Stage 4B audio-session vs desktop-backend capability split',
      () {
        for (final platform in <AppTargetPlatform>[
          AppTargetPlatform.android,
          AppTargetPlatform.ios,
          AppTargetPlatform.macos,
        ]) {
          final caps = PlatformCapabilities.forPlatform(platform);
          expect(caps.supportsAudioSession, isTrue);
          expect(caps.requiresDesktopAudioBackend, isFalse);
        }

        for (final platform in <AppTargetPlatform>[
          AppTargetPlatform.windows,
          AppTargetPlatform.linux,
        ]) {
          final caps = PlatformCapabilities.forPlatform(platform);
          expect(caps.supportsAudioSession, isFalse);
          expect(caps.requiresDesktopAudioBackend, isTrue);
        }

        final webCaps = PlatformCapabilities.forPlatform(AppTargetPlatform.web);
        expect(webCaps.supportsAudioSession, isFalse);
        expect(webCaps.requiresDesktopAudioBackend, isFalse);
      },
    );

    test(
      'platform bootstrap skips desktop backend on Web and macOS targets',
      () async {
        await initializeNativePlatformServices(
          PlatformCapabilities.forPlatform(AppTargetPlatform.web),
        );
        await initializeNativePlatformServices(
          PlatformCapabilities.forPlatform(AppTargetPlatform.macos),
        );
        expect(desktopAudioBackend.isInitialized, isFalse);
        expect(desktopAudioBackend.isAvailable, isFalse);
      },
    );
  });

  group('JustAudioPlaybackDriver desktop lifecycle compatibility', () {
    test('supports play, pause, seek, volume, and clean disposal', () async {
      final player = _FakeAudioPlayer();
      final driver = JustAudioPlaybackDriver(player: player, ownsPlayer: true);
      final handler = BoycottAudioHandler(driver: driver);

      await driver.setAudioSource(
        uri: Uri.parse('https://example.com/audio.mp3'),
        mediaItem: const MediaItem(id: 'track-1', title: 'Desktop Track'),
      );
      await handler.play();
      expect(driver.playing, isTrue);

      await driver.seek(const Duration(seconds: 42));
      expect(driver.position, const Duration(seconds: 42));

      await driver.setVolume(0.5);
      await driver.setSkipSilence(true);

      await handler.pause();
      expect(driver.playing, isFalse);

      await handler.stop();
      expect(driver.position, Duration.zero);

      await handler.dispose();
      await handler.dispose();
      expect(player.disposeCalls, 1);
    });
  });
}
