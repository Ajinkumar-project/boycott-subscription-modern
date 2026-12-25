import 'dart:async';

import 'package:audio_session/audio_session.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/core/platform/platform_capabilities.dart';
import 'package:boycott_subscription/core/storage/offline_media_storage.dart';
import 'package:boycott_subscription/features/playback/bloc/player_bloc.dart';
import 'package:boycott_subscription/features/playback/bloc/player_event.dart';
import 'package:boycott_subscription/features/playback/bloc/player_state.dart';
import 'package:boycott_subscription/features/playback/models/playback_models.dart';
import 'package:boycott_subscription/features/playback/models/queue_item.dart';
import 'package:boycott_subscription/features/playback/repositories/playback_repository.dart';
import 'package:boycott_subscription/features/playback/services/audio_playback_driver.dart';
import 'package:boycott_subscription/features/playback/services/audio_session_coordinator.dart';
import 'package:boycott_subscription/features/playback/services/boycott_audio_handler.dart';
import 'package:boycott_subscription/features/playback/services/playback_source_resolver.dart';
import 'package:boycott_subscription/features/playback/services/playback_telemetry_service.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio_background/just_audio_background.dart';

class _FakeAudioSessionAdapter implements AudioSessionAdapter {
  _FakeAudioSessionAdapter({this.configureError});

  final Object? configureError;
  int configureCalls = 0;

  final StreamController<AudioInterruptionEvent> interruptionController =
      StreamController<AudioInterruptionEvent>.broadcast();
  final StreamController<void> becomingNoisyController =
      StreamController<void>.broadcast();

  @override
  Future<void> configureMusicSession() async {
    configureCalls++;
    if (configureError != null) {
      throw configureError!;
    }
  }

  @override
  Stream<AudioInterruptionEvent> get interruptionEventStream =>
      interruptionController.stream;

  @override
  Stream<void> get becomingNoisyEventStream => becomingNoisyController.stream;

  void emitInterruption(AudioInterruptionEvent event) {
    interruptionController.add(event);
  }

  void emitBecomingNoisy() {
    becomingNoisyController.add(null);
  }

  Future<void> close() async {
    await interruptionController.close();
    await becomingNoisyController.close();
  }
}

class _FakeDriver implements AudioPlaybackDriver {
  final StreamController<DriverPlaybackSnapshot> _snap =
      StreamController<DriverPlaybackSnapshot>.broadcast();
  final StreamController<Duration> _pos =
      StreamController<Duration>.broadcast();
  final StreamController<Duration?> _dur =
      StreamController<Duration?>.broadcast();
  final StreamController<Duration> _buf =
      StreamController<Duration>.broadcast();
  final StreamController<double> _vol = StreamController<double>.broadcast();
  final StreamController<DriverPlaybackError> _err =
      StreamController<DriverPlaybackError>.broadcast();

  bool _playing = false;
  int playCalls = 0;
  int pauseCalls = 0;
  final List<double> volumeCalls = <double>[];

  @override
  Stream<DriverPlaybackSnapshot> get playbackSnapshotStream => _snap.stream;
  @override
  Stream<Duration> get positionStream => _pos.stream;
  @override
  Stream<Duration?> get durationStream => _dur.stream;
  @override
  Stream<Duration> get bufferedPositionStream => _buf.stream;
  @override
  Stream<double> get volumeStream => _vol.stream;
  @override
  Stream<DriverPlaybackError> get errorStream => _err.stream;
  @override
  bool get playing => _playing;
  @override
  Duration get position => Duration.zero;
  @override
  Duration? get duration => const Duration(seconds: 180);

  @override
  Future<void> setAudioSource({
    required Uri uri,
    required MediaItem mediaItem,
    Duration initialPosition = Duration.zero,
    bool preload = true,
  }) async {
    _dur.add(const Duration(seconds: 180));
  }

  @override
  Future<void> play() async {
    playCalls++;
    _playing = true;
    _snap.add(
      const DriverPlaybackSnapshot(
        processingState: DriverProcessingState.ready,
        playing: true,
      ),
    );
  }

  @override
  Future<void> pause() async {
    pauseCalls++;
    _playing = false;
    _snap.add(
      const DriverPlaybackSnapshot(
        processingState: DriverProcessingState.ready,
        playing: false,
      ),
    );
  }

  @override
  Future<void> stop() async {
    _playing = false;
  }

  @override
  Future<void> seek(Duration position) async {}

  @override
  Future<void> setVolume(double volume) async {
    volumeCalls.add(volume);
  }

  @override
  Future<void> setSkipSilence(bool enabled) async {}

  @override
  Future<void> setEqualizerPreset(String preset, {List<num>? bands}) async {}

  @override
  Future<void> dispose() async {
    await _snap.close();
    await _pos.close();
    await _dur.close();
    await _buf.close();
    await _vol.close();
    await _err.close();
  }
}

class _StubOfflineStorage implements OfflineMediaStorage {
  @override
  bool get isSupported => true;
  @override
  bool get hasNativeFilesystemGuarantees => true;
  @override
  Future<OfflineTrackRecord?> getTrack(String providerId) async => null;
  @override
  Future<String?> resolveAudioLocation(String providerId) async => null;
  @override
  Future<String?> resolveAudioLocationByTitle(String title) async => null;
  @override
  Future<String?> readLyrics(String providerId) async => null;
  @override
  Future<bool> hasAudio(String providerId) async => false;
  @override
  Future<bool> hasTrackByTitle(String title) async => false;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubPlaybackRepository implements PlaybackRepository {
  @override
  Future<PlaybackResolution> resolveStream(
    PlaybackResolveRequest request, {
    CancelToken? cancelToken,
  }) async {
    final path = '/api/playback/stream/${request.providerId}/?st=test';
    return PlaybackResolution(
      provider: 'jiosaavn',
      providerId: request.providerId,
      streamUrl: path,
      resolvedStreamUri: resolveStreamUri(path),
      selectedQuality: '160',
      durationSeconds: 180,
    );
  }

  @override
  Uri resolveStreamUri(String streamUrlOrPath) =>
      Uri.parse('https://api.example.com').resolve(streamUrlOrPath);

  @override
  Future<PlaybackTelemetryResponse> recordEvent(
    PlaybackTelemetryRequest request, {
    CancelToken? cancelToken,
  }) async => const PlaybackTelemetryResponse(recorded: true);

  @override
  Future<PlaybackTelemetryResponse> recordProgress(
    PlaybackTelemetryRequest request, {
    CancelToken? cancelToken,
  }) async => const PlaybackTelemetryResponse(recorded: true);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

QueueItem _sampleTrack() {
  return QueueItem.fromNormalizedSong(
    const NormalizedSong(
      id: 'jiosaavn:song:1',
      provider: 'jiosaavn',
      providerId: 'song-1',
      title: 'Audio Focus Track',
      artists: <SongArtistRef>[SongArtistRef(id: 'art-1', name: 'Test Artist')],
      durationSeconds: 180,
    ),
  );
}

void main() {
  group('PlatformCapabilities.supportsAudioSession', () {
    test('enables audio session on Android, iOS, and macOS only', () {
      expect(
        PlatformCapabilities.forPlatform(
          AppTargetPlatform.android,
        ).supportsAudioSession,
        isTrue,
      );
      expect(
        PlatformCapabilities.forPlatform(
          AppTargetPlatform.ios,
        ).supportsAudioSession,
        isTrue,
      );
      expect(
        PlatformCapabilities.forPlatform(
          AppTargetPlatform.macos,
        ).supportsAudioSession,
        isTrue,
      );
      expect(
        PlatformCapabilities.forPlatform(
          AppTargetPlatform.web,
        ).supportsAudioSession,
        isFalse,
      );
      expect(
        PlatformCapabilities.forPlatform(
          AppTargetPlatform.windows,
        ).supportsAudioSession,
        isFalse,
      );
      expect(
        PlatformCapabilities.forPlatform(
          AppTargetPlatform.linux,
        ).supportsAudioSession,
        isFalse,
      );
    });
  });

  group('AudioSessionCoordinator', () {
    late _FakeAudioSessionAdapter adapter;

    setUp(() {
      adapter = _FakeAudioSessionAdapter();
    });

    tearDown(() async {
      await adapter.close();
    });

    test('is a safe no-op on Web, Windows, and Linux', () async {
      for (final platform in const <AppTargetPlatform>[
        AppTargetPlatform.web,
        AppTargetPlatform.windows,
        AppTargetPlatform.linux,
      ]) {
        final coordinator = AudioSessionCoordinator(
          capabilities: PlatformCapabilities.forPlatform(platform),
          adapter: adapter,
        );
        await coordinator.initialize(
          isPlaybackActive: () => true,
          getCurrentVolume: () => 1.0,
          onPauseRequested: () {},
          onResumeRequested: () {},
          onDuckVolumeChanged: (_) {},
        );
        expect(coordinator.isSupported, isFalse);
        expect(coordinator.isInitialized, isFalse);
        expect(adapter.configureCalls, 0);
        await coordinator.dispose();
      }
    });

    test(
      'pause interruption pauses active playback and resumes on end',
      () async {
        var active = true;
        var pauseCalls = 0;
        var resumeCalls = 0;
        final coordinator = AudioSessionCoordinator(
          capabilities: PlatformCapabilities.forPlatform(
            AppTargetPlatform.android,
          ),
          adapter: adapter,
        );
        await coordinator.initialize(
          isPlaybackActive: () => active,
          getCurrentVolume: () => 1.0,
          onPauseRequested: () {
            pauseCalls++;
            active = false;
          },
          onResumeRequested: () {
            resumeCalls++;
            active = true;
          },
          onDuckVolumeChanged: (_) {},
        );

        adapter.emitInterruption(
          AudioInterruptionEvent(true, AudioInterruptionType.pause),
        );
        await Future<void>.delayed(Duration.zero);
        expect(pauseCalls, 1);
        expect(resumeCalls, 0);
        expect(coordinator.pausedByInterruption, isTrue);

        adapter.emitInterruption(
          AudioInterruptionEvent(false, AudioInterruptionType.pause),
        );
        await Future<void>.delayed(Duration.zero);
        expect(resumeCalls, 1);
        expect(coordinator.pausedByInterruption, isFalse);

        await coordinator.dispose();
      },
    );

    test(
      'does not resume if already paused or user overrides intent',
      () async {
        var active = false;
        var pauseCalls = 0;
        var resumeCalls = 0;
        final coordinator = AudioSessionCoordinator(
          capabilities: PlatformCapabilities.forPlatform(AppTargetPlatform.ios),
          adapter: adapter,
        );
        await coordinator.initialize(
          isPlaybackActive: () => active,
          getCurrentVolume: () => 1.0,
          onPauseRequested: () {
            pauseCalls++;
            active = false;
          },
          onResumeRequested: () {
            resumeCalls++;
            active = true;
          },
          onDuckVolumeChanged: (_) {},
        );

        adapter.emitInterruption(
          AudioInterruptionEvent(true, AudioInterruptionType.pause),
        );
        adapter.emitInterruption(
          AudioInterruptionEvent(false, AudioInterruptionType.pause),
        );
        await Future<void>.delayed(Duration.zero);
        expect(pauseCalls, 0);
        expect(resumeCalls, 0);

        active = true;
        adapter.emitInterruption(
          AudioInterruptionEvent(true, AudioInterruptionType.pause),
        );
        await Future<void>.delayed(Duration.zero);
        expect(pauseCalls, 1);

        coordinator.notifyUserPlaybackIntentChanged();
        adapter.emitInterruption(
          AudioInterruptionEvent(false, AudioInterruptionType.pause),
        );
        await Future<void>.delayed(Duration.zero);
        expect(resumeCalls, 0);

        await coordinator.dispose();
      },
    );

    test(
      'unknown interruption and becomingNoisy pause without auto-resuming',
      () async {
        var active = true;
        var pauseCalls = 0;
        var resumeCalls = 0;
        final coordinator = AudioSessionCoordinator(
          capabilities: PlatformCapabilities.forPlatform(
            AppTargetPlatform.android,
          ),
          adapter: adapter,
        );
        await coordinator.initialize(
          isPlaybackActive: () => active,
          getCurrentVolume: () => 1.0,
          onPauseRequested: () {
            pauseCalls++;
            active = false;
          },
          onResumeRequested: () {
            resumeCalls++;
            active = true;
          },
          onDuckVolumeChanged: (_) {},
        );

        adapter.emitInterruption(
          AudioInterruptionEvent(true, AudioInterruptionType.unknown),
        );
        adapter.emitInterruption(
          AudioInterruptionEvent(false, AudioInterruptionType.unknown),
        );
        await Future<void>.delayed(Duration.zero);
        expect(pauseCalls, 1);
        expect(resumeCalls, 0);

        active = true;
        adapter.emitBecomingNoisy();
        adapter.emitInterruption(
          AudioInterruptionEvent(false, AudioInterruptionType.pause),
        );
        await Future<void>.delayed(Duration.zero);
        expect(pauseCalls, 2);
        expect(resumeCalls, 0);

        await coordinator.dispose();
      },
    );

    test(
      'ducks volume and restores unless user adjusts volume during duck',
      () async {
        var volume = 0.8;
        final duckCalls = <double>[];
        final coordinator = AudioSessionCoordinator(
          capabilities: PlatformCapabilities.forPlatform(
            AppTargetPlatform.android,
          ),
          adapter: adapter,
          duckVolumeFactor: 0.25,
        );
        await coordinator.initialize(
          isPlaybackActive: () => true,
          getCurrentVolume: () => volume,
          onPauseRequested: () {},
          onResumeRequested: () {},
          onDuckVolumeChanged: duckCalls.add,
        );

        adapter.emitInterruption(
          AudioInterruptionEvent(true, AudioInterruptionType.duck),
        );
        await Future<void>.delayed(Duration.zero);
        expect(duckCalls, <double>[0.2]);
        expect(coordinator.isDucked, isTrue);

        adapter.emitInterruption(
          AudioInterruptionEvent(false, AudioInterruptionType.duck),
        );
        await Future<void>.delayed(Duration.zero);
        expect(duckCalls, <double>[0.2, 0.8]);
        expect(coordinator.isDucked, isFalse);

        // User manual volume adjustment cancels pending duck restore.
        adapter.emitInterruption(
          AudioInterruptionEvent(true, AudioInterruptionType.duck),
        );
        await Future<void>.delayed(Duration.zero);
        coordinator.notifyUserVolumeChanged();
        adapter.emitInterruption(
          AudioInterruptionEvent(false, AudioInterruptionType.duck),
        );
        await Future<void>.delayed(Duration.zero);
        expect(duckCalls, <double>[0.2, 0.8, 0.2]);

        // Zero volume is never ducked.
        volume = 0.0;
        adapter.emitInterruption(
          AudioInterruptionEvent(true, AudioInterruptionType.duck),
        );
        await Future<void>.delayed(Duration.zero);
        expect(duckCalls.length, 3);

        await coordinator.dispose();
      },
    );

    test(
      'prevents duplicate initialization, ignores post-dispose events, and tolerates plugin errors',
      () async {
        var pauseCalls = 0;
        final coordinator = AudioSessionCoordinator(
          capabilities: PlatformCapabilities.forPlatform(
            AppTargetPlatform.macos,
          ),
          adapter: adapter,
        );
        await Future.wait(<Future<void>>[
          coordinator.initialize(
            isPlaybackActive: () => true,
            getCurrentVolume: () => 1.0,
            onPauseRequested: () => pauseCalls++,
            onResumeRequested: () {},
            onDuckVolumeChanged: (_) {},
          ),
          coordinator.initialize(
            isPlaybackActive: () => true,
            getCurrentVolume: () => 1.0,
            onPauseRequested: () => pauseCalls++,
            onResumeRequested: () {},
            onDuckVolumeChanged: (_) {},
          ),
        ]);
        expect(adapter.configureCalls, 1);
        expect(coordinator.isInitialized, isTrue);

        await coordinator.dispose();
        adapter.emitBecomingNoisy();
        await Future<void>.delayed(Duration.zero);
        expect(pauseCalls, 0);

        final failingAdapter = _FakeAudioSessionAdapter(
          configureError: MissingPluginException('No audio_session'),
        );
        final failingCoordinator = AudioSessionCoordinator(
          capabilities: PlatformCapabilities.forPlatform(
            AppTargetPlatform.android,
          ),
          adapter: failingAdapter,
        );
        await failingCoordinator.initialize(
          isPlaybackActive: () => true,
          getCurrentVolume: () => 1.0,
          onPauseRequested: () => pauseCalls++,
          onResumeRequested: () {},
          onDuckVolumeChanged: (_) {},
        );
        expect(failingCoordinator.isInitialized, isFalse);
        await failingCoordinator.dispose();
        await failingAdapter.close();
      },
    );
  });

  group('PlayerBloc + AudioSessionCoordinator integration', () {
    late _FakeAudioSessionAdapter adapter;
    late _FakeDriver driver;
    late AudioSessionCoordinator coordinator;
    late PlayerBloc bloc;

    setUp(() {
      adapter = _FakeAudioSessionAdapter();
      driver = _FakeDriver();
      coordinator = AudioSessionCoordinator(
        capabilities: PlatformCapabilities.forPlatform(
          AppTargetPlatform.android,
        ),
        adapter: adapter,
      );
      final repo = _StubPlaybackRepository();
      bloc = PlayerBloc(
        audioHandler: BoycottAudioHandler(driver: driver),
        sourceResolver: PlaybackSourceResolver(
          offlineStorage: _StubOfflineStorage(),
          playbackRepository: repo,
        ),
        telemetryService: PlaybackTelemetryService(playbackRepository: repo),
        audioSessionCoordinator: coordinator,
      );
    });

    tearDown(() async {
      await bloc.close();
      await driver.dispose();
      await adapter.close();
    });

    test(
      'handles pause interruption, user pause override, becomingNoisy, and ducking cleanly',
      () async {
        await Future<void>.delayed(Duration.zero);
        bloc.add(PlayTrackRequested(track: _sampleTrack()));
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(bloc.state.status, PlaybackStatus.playing);

        // Pause interruption -> pauses and resumes on end.
        adapter.emitInterruption(
          AudioInterruptionEvent(true, AudioInterruptionType.pause),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(bloc.state.status, PlaybackStatus.paused);

        adapter.emitInterruption(
          AudioInterruptionEvent(false, AudioInterruptionType.pause),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(bloc.state.status, PlaybackStatus.playing);

        // Ducking adjusts driver volume without mutating PlayerState.volume.
        adapter.emitInterruption(
          AudioInterruptionEvent(true, AudioInterruptionType.duck),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(bloc.state.volume, 1.0);
        expect(driver.volumeCalls.last, closeTo(0.35, 0.001));

        adapter.emitInterruption(
          AudioInterruptionEvent(false, AudioInterruptionType.duck),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(driver.volumeCalls.last, closeTo(1.0, 0.001));

        // User volume change during duck keeps the user's new volume.
        adapter.emitInterruption(
          AudioInterruptionEvent(true, AudioInterruptionType.duck),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        bloc.add(const VolumeChanged(0.6));
        await Future<void>.delayed(const Duration(milliseconds: 20));
        adapter.emitInterruption(
          AudioInterruptionEvent(false, AudioInterruptionType.duck),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(bloc.state.volume, closeTo(0.6, 0.001));
        expect(driver.volumeCalls.last, closeTo(0.6, 0.001));

        // Manual pause during interruption prevents auto-resume.
        adapter.emitInterruption(
          AudioInterruptionEvent(true, AudioInterruptionType.pause),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        bloc.add(const PauseRequested());
        await Future<void>.delayed(const Duration(milliseconds: 20));
        adapter.emitInterruption(
          AudioInterruptionEvent(false, AudioInterruptionType.pause),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(bloc.state.status, PlaybackStatus.paused);

        // Becoming noisy pauses playback and does not resume.
        bloc.add(const PlayRequested());
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(bloc.state.status, PlaybackStatus.playing);
        adapter.emitBecomingNoisy();
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(bloc.state.status, PlaybackStatus.paused);

        await bloc.close();
        expect(coordinator.isDisposed, isTrue);
      },
    );
  });
}
