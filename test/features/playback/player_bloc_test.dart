import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/core/storage/auth_session_storage.dart';
import 'package:boycott_subscription/core/storage/offline_media_storage.dart';
import 'package:boycott_subscription/features/account/models/user_preferences.dart';
import 'package:boycott_subscription/features/lyrics/cubit/lyrics_cubit.dart';
import 'package:boycott_subscription/features/lyrics/models/lyrics_models.dart';
import 'package:boycott_subscription/features/lyrics/repositories/lyrics_repository.dart';
import 'package:boycott_subscription/features/playback/bloc/player_bloc.dart';
import 'package:boycott_subscription/features/playback/bloc/player_event.dart';
import 'package:boycott_subscription/features/playback/bloc/player_state.dart';
import 'package:boycott_subscription/features/playback/models/playback_models.dart';
import 'package:boycott_subscription/features/playback/models/queue_item.dart';
import 'package:boycott_subscription/features/playback/repositories/playback_repository.dart';
import 'package:boycott_subscription/features/playback/services/audio_playback_driver.dart';
import 'package:boycott_subscription/features/playback/services/boycott_audio_handler.dart';
import 'package:boycott_subscription/features/playback/services/playback_queue_storage.dart';
import 'package:boycott_subscription/features/playback/services/playback_source_resolver.dart';
import 'package:boycott_subscription/features/playback/services/playback_telemetry_service.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart' as ja;
import 'package:just_audio_background/just_audio_background.dart';

class _FakeAudioPlaybackDriver implements AudioPlaybackDriver {
  final StreamController<DriverPlaybackSnapshot> snapshotController =
      StreamController<DriverPlaybackSnapshot>.broadcast();
  final StreamController<Duration> positionController =
      StreamController<Duration>.broadcast();
  final StreamController<Duration?> durationController =
      StreamController<Duration?>.broadcast();
  final StreamController<Duration> bufferedController =
      StreamController<Duration>.broadcast();
  final StreamController<double> volumeController =
      StreamController<double>.broadcast();
  final StreamController<DriverPlaybackError> errorController =
      StreamController<DriverPlaybackError>.broadcast();

  final List<({Uri uri, MediaItem mediaItem, Duration initialPosition})>
  loadedSources =
      <({Uri uri, MediaItem mediaItem, Duration initialPosition})>[];

  int playCalls = 0;
  int pauseCalls = 0;
  int stopCalls = 0;
  int disposeCalls = 0;
  final List<Duration> seekCalls = <Duration>[];
  final List<double> volumeCalls = <double>[];

  DriverPlaybackError? nextSetAudioSourceError;
  DriverPlaybackError? nextPlayError;
  bool emitReadyOnLoad = true;

  bool _playing = false;
  Duration _position = Duration.zero;
  final Duration _duration = const Duration(seconds: 200);

  @override
  Stream<DriverPlaybackSnapshot> get playbackSnapshotStream =>
      snapshotController.stream;

  @override
  Stream<Duration> get positionStream => positionController.stream;

  @override
  Stream<Duration?> get durationStream => durationController.stream;

  @override
  Stream<Duration> get bufferedPositionStream => bufferedController.stream;

  @override
  Stream<double> get volumeStream => volumeController.stream;

  @override
  Stream<DriverPlaybackError> get errorStream => errorController.stream;

  @override
  bool get playing => _playing;

  @override
  Duration get position => _position;

  @override
  Duration? get duration => _duration;

  void emitPosition(Duration pos) {
    _position = pos;
    positionController.add(pos);
  }

  void emitCompleted() {
    _playing = false;
    snapshotController.add(
      const DriverPlaybackSnapshot(
        processingState: DriverProcessingState.completed,
        playing: false,
      ),
    );
  }

  void emitError(DriverPlaybackError error) {
    errorController.add(error);
  }

  @override
  Future<void> setAudioSource({
    required Uri uri,
    required MediaItem mediaItem,
    Duration initialPosition = Duration.zero,
    bool preload = true,
  }) async {
    if (nextSetAudioSourceError != null) {
      final err = nextSetAudioSourceError!;
      nextSetAudioSourceError = null;
      throw err;
    }
    loadedSources.add((
      uri: uri,
      mediaItem: mediaItem,
      initialPosition: initialPosition,
    ));
    _position = initialPosition;
    if (emitReadyOnLoad) {
      durationController.add(_duration);
      snapshotController.add(
        DriverPlaybackSnapshot(
          processingState: DriverProcessingState.ready,
          playing: _playing,
        ),
      );
    }
  }

  @override
  Future<void> play() async {
    playCalls++;
    if (nextPlayError != null) {
      final err = nextPlayError!;
      nextPlayError = null;
      throw err;
    }
    _playing = true;
    snapshotController.add(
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
    snapshotController.add(
      const DriverPlaybackSnapshot(
        processingState: DriverProcessingState.ready,
        playing: false,
      ),
    );
  }

  @override
  Future<void> stop() async {
    stopCalls++;
    _playing = false;
    _position = Duration.zero;
    snapshotController.add(
      const DriverPlaybackSnapshot(
        processingState: DriverProcessingState.idle,
        playing: false,
      ),
    );
  }

  @override
  Future<void> seek(Duration position) async {
    seekCalls.add(position);
    _position = position;
    positionController.add(position);
  }

  final List<bool> skipSilenceCalls = <bool>[];
  final List<String> equalizerCalls = <String>[];

  @override
  Future<void> setVolume(double volume) async {
    volumeCalls.add(volume);
    volumeController.add(volume);
  }

  @override
  Future<void> setSkipSilence(bool enabled) async {
    skipSilenceCalls.add(enabled);
  }

  @override
  Future<void> setEqualizerPreset(String preset, {List<num>? bands}) async {
    equalizerCalls.add(preset);
  }

  @override
  Future<void> dispose() async {
    disposeCalls++;
    await snapshotController.close();
    await positionController.close();
    await durationController.close();
    await bufferedController.close();
    await volumeController.close();
    await errorController.close();
  }
}

class _FakePlaybackRepository implements PlaybackRepository {
  int resolveCounter = 0;
  final List<PlaybackResolveRequest> resolveRequests =
      <PlaybackResolveRequest>[];
  final List<PlaybackTelemetryRequest> telemetryEvents =
      <PlaybackTelemetryRequest>[];
  Future<PlaybackResolution> Function(PlaybackResolveRequest request)?
  customResolve;

  @override
  Future<PlaybackResolution> resolveStream(
    PlaybackResolveRequest request, {
    CancelToken? cancelToken,
  }) async {
    resolveRequests.add(request);
    if (customResolve != null) {
      return customResolve!(request);
    }
    resolveCounter++;
    final quality = request.quality?.wireValue ?? '160';
    final path =
        '/api/playback/stream/${request.providerId}/?quality=$quality&st=ticket_$resolveCounter';
    return PlaybackResolution(
      provider: 'jiosaavn',
      providerId: request.providerId,
      streamUrl: path,
      resolvedStreamUri: resolveStreamUri(path),
      selectedQuality: quality,
      durationSeconds: 200,
    );
  }

  @override
  Uri resolveStreamUri(String streamUrlOrPath) =>
      Uri.parse('https://api.example.com').resolve(streamUrlOrPath);

  @override
  Future<PlaybackTelemetryResponse> recordEvent(
    PlaybackTelemetryRequest request, {
    CancelToken? cancelToken,
  }) async {
    telemetryEvents.add(request);
    return const PlaybackTelemetryResponse(recorded: true);
  }

  @override
  Future<PlaybackTelemetryResponse> recordProgress(
    PlaybackTelemetryRequest request, {
    CancelToken? cancelToken,
  }) async {
    telemetryEvents.add(request);
    return const PlaybackTelemetryResponse(recorded: true);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeOfflineMediaStorage implements OfflineMediaStorage {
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
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeLyricsRepository implements LyricsRepository {
  final List<String> requestedIds = <String>[];

  @override
  Future<TrackLyrics> getSongLyrics(
    String providerSongId, {
    CancelToken? cancelToken,
  }) async {
    requestedIds.add(providerSongId);
    return TrackLyrics(
      songId: providerSongId,
      synced: true,
      syncedLyrics: '[00:01.00]Lyrics for $providerSongId',
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TestAuthCredentialStorage implements AuthCredentialStorage {
  String? credential = 'refresh_secret_123';
  bool clearCalled = false;

  @override
  AuthSessionMechanism get mechanism =>
      AuthSessionMechanism.nativeSecureAndCookieStore;

  @override
  bool get persistsClientRefreshCredentials => true;

  @override
  Future<void> clearSession() async {
    clearCalled = true;
    credential = null;
  }

  @override
  Future<String?> readRefreshCredential() async => credential;

  @override
  Future<void> writeRefreshCredential(String? value) async {
    credential = value;
  }
}

class _UnsupportedSkipSilenceAudioPlayer implements ja.AudioPlayer {
  final StreamController<ja.PlayerState> _stateController =
      StreamController<ja.PlayerState>.broadcast();
  final StreamController<Duration> _positionController =
      StreamController<Duration>.broadcast();
  final StreamController<Duration?> _durationController =
      StreamController<Duration?>.broadcast();
  final StreamController<Duration> _bufferedController =
      StreamController<Duration>.broadcast();
  final StreamController<double> _volumeController =
      StreamController<double>.broadcast();
  final StreamController<ja.PlaybackEvent> _eventController =
      StreamController<ja.PlaybackEvent>.broadcast();

  @override
  Stream<ja.PlayerState> get playerStateStream => _stateController.stream;

  @override
  Stream<Duration> get positionStream => _positionController.stream;

  @override
  Stream<Duration?> get durationStream => _durationController.stream;

  @override
  Stream<Duration> get bufferedPositionStream => _bufferedController.stream;

  @override
  Stream<double> get volumeStream => _volumeController.stream;

  @override
  Stream<ja.PlaybackEvent> get playbackEventStream => _eventController.stream;

  @override
  bool get playing => false;

  @override
  Duration get position => Duration.zero;

  @override
  Duration? get duration => Duration.zero;

  @override
  Future<void> setSkipSilenceEnabled(bool enabled) async {
    throw UnsupportedError('Skip silence unsupported on non-Android platform');
  }

  @override
  Future<void> dispose() async {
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

QueueItem _track(String id, {String title = 'Track'}) {
  return QueueItem.fromNormalizedSong(
    NormalizedSong(
      id: 'jiosaavn:song:$id',
      provider: 'jiosaavn',
      providerId: id,
      title: '$title $id',
      artists: const <SongArtistRef>[SongArtistRef(id: 'a1', name: 'Artist')],
      durationSeconds: 200,
    ),
    sourceContext: 'test_queue',
  );
}

Future<void> _pumpEventQueue() =>
    Future<void>.delayed(const Duration(milliseconds: 10));

void main() {
  group('PlayerBloc & BoycottAudioHandler', () {
    late DateTime now;
    late _FakeAudioPlaybackDriver driver;
    late BoycottAudioHandler handler;
    late _FakePlaybackRepository playbackRepo;
    late _FakeOfflineMediaStorage offlineStorage;
    late _FakeLyricsRepository lyricsRepo;
    late LyricsCubit lyricsCubit;
    late InMemoryPlaybackQueueStorage queueStorage;
    late PlaybackTelemetryService telemetryService;
    late PlayerBloc bloc;

    setUp(() {
      now = DateTime.utc(2026, 12, 12, 12, 0, 0);
      driver = _FakeAudioPlaybackDriver();
      handler = BoycottAudioHandler(driver: driver);
      playbackRepo = _FakePlaybackRepository();
      offlineStorage = _FakeOfflineMediaStorage();
      lyricsRepo = _FakeLyricsRepository();
      lyricsCubit = LyricsCubit(
        lyricsRepository: lyricsRepo,
        offlineStorage: offlineStorage,
      );
      queueStorage = InMemoryPlaybackQueueStorage();
      telemetryService = PlaybackTelemetryService(
        playbackRepository: playbackRepo,
        queueStorage: InMemoryPlaybackTelemetryQueueStorage(),
        clock: () => now,
      );
      bloc = PlayerBloc(
        audioHandler: handler,
        sourceResolver: PlaybackSourceResolver(
          offlineStorage: offlineStorage,
          playbackRepository: playbackRepo,
          clock: () => now,
        ),
        telemetryService: telemetryService,
        queueStorage: queueStorage,
        lyricsCubit: lyricsCubit,
        clock: () => now,
        random: Random(42),
      );
    });

    tearDown(() async {
      await bloc.close();
      await lyricsCubit.close();
      await handler.dispose();
    });

    test(
      'handles empty queue cleanly without index or range crashes',
      () async {
        expect(bloc.state.currentTrack, isNull);
        expect(bloc.state.currentIndex, isNull);
        expect(bloc.state.hasNext, isFalse);
        expect(bloc.state.hasPrevious, isFalse);

        bloc.add(const PlayRequested());
        bloc.add(const NextTrackRequested());
        bloc.add(const PreviousTrackRequested());
        bloc.add(const SeekRequested(Duration(seconds: 30)));
        bloc.add(const RemoveFromQueueRequested(0));
        bloc.add(const PlayItemAtIndexRequested(3));
        await _pumpEventQueue();

        expect(bloc.state.status, PlaybackStatus.idle);
        expect(bloc.state.queue, isEmpty);
        expect(driver.loadedSources, isEmpty);
      },
    );

    test(
      'supports full queue operations: set, add next/end, remove, reorder, and clear',
      () async {
        final t1 = _track('1');
        final t2 = _track('2');
        final t3 = _track('3');
        final t4 = _track('4');

        bloc.add(
          SetQueueRequested(queue: <QueueItem>[t1, t2], initialIndex: 0),
        );
        await _pumpEventQueue();
        expect(bloc.state.currentTrack?.providerId, '1');
        expect(bloc.state.currentIndex, 0);
        expect(bloc.state.status, PlaybackStatus.playing);

        // Add next inserts directly after currentIndex (at index 1).
        bloc.add(AddToQueueRequested(t3, playNext: true));
        // Add end appends at tail.
        bloc.add(AddToQueueRequested(t4, playNext: false));
        await _pumpEventQueue();
        expect(bloc.state.queue.map((e) => e.providerId).toList(), <String>[
          '1',
          '3',
          '2',
          '4',
        ]);

        // Reorder active item 0 -> 3 updates currentIndex accordingly.
        bloc.add(const ReorderQueueRequested(0, 3));
        await _pumpEventQueue();
        expect(bloc.state.queue.map((e) => e.providerId).toList(), <String>[
          '3',
          '2',
          '4',
          '1',
        ]);
        expect(bloc.state.currentTrack?.providerId, '1');
        expect(bloc.state.currentIndex, 3);

        // Move active item 3 -> 2 places it between 2 and 4.
        bloc.add(const ReorderQueueRequested(3, 2));
        await _pumpEventQueue();
        expect(bloc.state.queue.map((e) => e.providerId).toList(), <String>[
          '3',
          '2',
          '1',
          '4',
        ]);
        expect(bloc.state.currentIndex, 2);

        // Remove item before currentIndex shifts currentIndex down to 1.
        bloc.add(const RemoveFromQueueRequested(0));
        await _pumpEventQueue();
        expect(bloc.state.queue.map((e) => e.providerId).toList(), <String>[
          '2',
          '1',
          '4',
        ]);
        expect(bloc.state.currentIndex, 1);

        // Clear stops playback and resets cleanly.
        bloc.add(const ClearQueueRequested());
        await _pumpEventQueue();
        expect(bloc.state.queue, isEmpty);
        expect(bloc.state.currentIndex, isNull);
        expect(bloc.state.status, PlaybackStatus.idle);
        expect(driver.stopCalls, greaterThanOrEqualTo(1));
      },
    );

    test(
      'supports transport controls, previous >3s restart, shuffle, repeat modes, volume, and quality reload preserving position',
      () async {
        final t1 = _track('1');
        final t2 = _track('2');
        final t3 = _track('3');

        bloc.add(
          SetQueueRequested(queue: <QueueItem>[t1, t2, t3], initialIndex: 1),
        );
        await _pumpEventQueue();
        expect(bloc.state.currentTrack?.providerId, '2');

        // Seek clamps < 0 and > duration.
        bloc.add(const SeekRequested(Duration(seconds: -5)));
        await _pumpEventQueue();
        expect(driver.seekCalls.last, Duration.zero);

        bloc.add(const SeekRequested(Duration(seconds: 999)));
        await _pumpEventQueue();
        expect(driver.seekCalls.last, const Duration(seconds: 200));

        // Previous when position > 3s restarts track instead of going to track 1.
        driver.emitPosition(const Duration(seconds: 12));
        await _pumpEventQueue();
        bloc.add(const PreviousTrackRequested());
        await _pumpEventQueue();
        expect(bloc.state.currentTrack?.providerId, '2');
        expect(driver.seekCalls.last, Duration.zero);

        // Previous when position <= 3s goes to previous track.
        driver.emitPosition(const Duration(seconds: 2));
        await _pumpEventQueue();
        bloc.add(const PreviousTrackRequested());
        await _pumpEventQueue();
        expect(bloc.state.currentTrack?.providerId, '1');

        // Shuffle keeps active track first and preserves originalQueue.
        bloc.add(const ShuffleToggled(true));
        await _pumpEventQueue();
        expect(bloc.state.shuffleEnabled, isTrue);
        expect(bloc.state.currentTrack?.providerId, '1');
        expect(
          bloc.state.originalQueue.map((e) => e.providerId).toList(),
          <String>['1', '2', '3'],
        );

        // Disable shuffle restores original queue and tracks active track index.
        bloc.add(const ShuffleToggled(false));
        await _pumpEventQueue();
        expect(bloc.state.shuffleEnabled, isFalse);
        expect(bloc.state.queue.map((e) => e.providerId).toList(), <String>[
          '1',
          '2',
          '3',
        ]);
        expect(bloc.state.currentIndex, 0);

        // Repeat One restarts same track on completion.
        bloc.add(const RepeatModeCycled(RepeatMode.one));
        await _pumpEventQueue();
        driver.emitCompleted();
        await _pumpEventQueue();
        expect(bloc.state.currentTrack?.providerId, '1');
        expect(driver.seekCalls.last, Duration.zero);

        // Repeat Off stops at last track; Repeat All wraps to 0.
        bloc.add(const PlayItemAtIndexRequested(2));
        bloc.add(const RepeatModeCycled(RepeatMode.all));
        await _pumpEventQueue();
        driver.emitCompleted();
        await _pumpEventQueue();
        expect(bloc.state.currentIndex, 0);

        // Volume clamped cleanly.
        bloc.add(const VolumeChanged(1.4));
        await _pumpEventQueue();
        expect(bloc.state.volume, 1.0);
        expect(driver.volumeCalls.last, 1.0);

        // Quality change reloads active remote track preserving current position.
        driver.emitPosition(const Duration(seconds: 64));
        await _pumpEventQueue();
        bloc.add(
          const QualityChanged(
            PlaybackQuality.kbps320,
            reloadActiveTrack: true,
          ),
        );
        await _pumpEventQueue();
        expect(driver.loadedSources.last.uri.queryParameters['quality'], '320');
        expect(
          driver.loadedSources.last.initialPosition,
          const Duration(seconds: 64),
        );
      },
    );

    test(
      'suppresses duplicate taps and discards stale async resolution on rapid track switching',
      () async {
        final completerA = Completer<PlaybackResolution>();
        final completerB = Completer<PlaybackResolution>();

        playbackRepo.customResolve = (request) {
          if (request.providerId == 'slow_a') {
            return completerA.future;
          }
          return completerB.future;
        };

        final trackA = _track('slow_a');
        final trackB = _track('fast_b');

        // Duplicate rapid tap on same track is ignored while loading.
        bloc.add(PlayTrackRequested(track: trackA));
        bloc.add(PlayTrackRequested(track: trackA));
        await _pumpEventQueue();
        expect(
          playbackRepo.resolveRequests.where((r) => r.providerId == 'slow_a'),
          hasLength(1),
        );

        // Switching quickly to trackB supersedes slow_a.
        bloc.add(PlayTrackRequested(track: trackB));
        await _pumpEventQueue();

        completerB.complete(
          PlaybackResolution(
            providerId: 'fast_b',
            streamUrl: '/api/playback/stream/fast_b/?st=b1',
            resolvedStreamUri: playbackRepo.resolveStreamUri(
              '/api/playback/stream/fast_b/?st=b1',
            ),
          ),
        );
        await _pumpEventQueue();

        // Stale resolution for A finishes later -> must NOT overwrite trackB.
        completerA.complete(
          PlaybackResolution(
            providerId: 'slow_a',
            streamUrl: '/api/playback/stream/slow_a/?st=a1',
            resolvedStreamUri: playbackRepo.resolveStreamUri(
              '/api/playback/stream/slow_a/?st=a1',
            ),
          ),
        );
        await _pumpEventQueue();

        expect(bloc.state.currentTrack?.providerId, 'fast_b');
        expect(driver.loadedSources.single.mediaItem.id, 'fast_b');
      },
    );

    test(
      'recovers from HTTP 401 ?st= ticket expiry mid-playback by re-resolving and resuming at exact preserved position without clearing auth',
      () async {
        final tokenStore = InMemoryAccessTokenStore()
          ..writeAccessToken('user_jwt_keep_me');
        final credStorage = _TestAuthCredentialStorage();

        bloc.add(PlayTrackRequested(track: _track('stream_1')));
        await _pumpEventQueue();
        expect(
          driver.loadedSources.single.uri.queryParameters['st'],
          'ticket_1',
        );

        // User advances to 75 seconds, then stream hits 401 ticket expiration.
        driver.emitPosition(const Duration(seconds: 75));
        await _pumpEventQueue();
        driver.emitError(
          const DriverPlaybackError(
            message: '401 Unauthorized',
            httpStatusCode: 401,
            isUnauthorized: true,
          ),
        );
        await _pumpEventQueue();

        expect(driver.loadedSources, hasLength(2));
        expect(driver.loadedSources.last.uri.queryParameters['st'], 'ticket_2');
        expect(
          driver.loadedSources.last.initialPosition,
          const Duration(seconds: 75),
        );
        expect(bloc.state.status, PlaybackStatus.playing);
        // Auth tokens must NEVER be touched by stream 401 recovery!
        expect(tokenStore.readAccessToken(), 'user_jwt_keep_me');
        expect(credStorage.clearCalled, isFalse);
      },
    );

    test(
      'bounds HTTP 401 retries to maxTicketRefreshAttempts without infinite loop or clearing user auth',
      () async {
        final tokenStore = InMemoryAccessTokenStore()
          ..writeAccessToken('user_jwt_keep_me');
        final credStorage = _TestAuthCredentialStorage();

        bloc.add(PlayTrackRequested(track: _track('stream_fail')));
        await _pumpEventQueue();

        driver.emitPosition(const Duration(seconds: 40));
        await _pumpEventQueue();

        // First 401 recovery re-loads with ticket_2, then immediate second 401 hits cap.
        driver.nextSetAudioSourceError = const DriverPlaybackError(
          message: '401 Unauthorized',
          httpStatusCode: 401,
          isUnauthorized: true,
        );
        driver.emitError(
          const DriverPlaybackError(
            message: '401 Unauthorized',
            httpStatusCode: 401,
            isUnauthorized: true,
          ),
        );
        await _pumpEventQueue();

        // Resolving happened once initially + once for bounded retry = 2 total calls.
        expect(playbackRepo.resolveRequests, hasLength(2));
        expect(bloc.state.status, PlaybackStatus.error);
        expect(bloc.state.error, isA<AuthenticationFailure>());
        expect(bloc.state.position, const Duration(seconds: 40));
        expect(tokenStore.readAccessToken(), 'user_jwt_keep_me');
        expect(credStorage.clearCalled, isFalse);
      },
    );

    test(
      'proactively refreshes ?st= ticket when resuming after pause near/past 900s TTL',
      () async {
        bloc.add(PlayTrackRequested(track: _track('long_pause')));
        await _pumpEventQueue();
        driver.emitPosition(const Duration(seconds: 55));
        await _pumpEventQueue();

        bloc.add(const PauseRequested());
        await _pumpEventQueue();
        expect(bloc.state.status, PlaybackStatus.paused);

        // Advance clock by 880s (within 30s margin of 900s TTL).
        now = now.add(const Duration(seconds: 880));
        bloc.add(const PlayRequested());
        await _pumpEventQueue();

        expect(playbackRepo.resolveRequests, hasLength(2));
        expect(driver.loadedSources.last.uri.queryParameters['st'], 'ticket_2');
        expect(
          driver.loadedSources.last.initialPosition,
          const Duration(seconds: 55),
        );
        expect(bloc.state.status, PlaybackStatus.playing);
      },
    );

    test(
      'distinguishes network error from 401 expiry without retrying ticket resolution',
      () async {
        bloc.add(PlayTrackRequested(track: _track('net_err')));
        await _pumpEventQueue();

        driver.emitError(
          const DriverPlaybackError(
            message: 'Socket connection timed out',
            isNetworkError: true,
          ),
        );
        await _pumpEventQueue();

        expect(playbackRepo.resolveRequests, hasLength(1));
        expect(bloc.state.status, PlaybackStatus.error);
        expect(bloc.state.error, isA<NetworkFailure>());
      },
    );

    test(
      'persists queue metadata without signed ?st= URLs and restores saved queue paused at saved position',
      () async {
        final t1 = _track('persist_1');
        final t2 = _track('persist_2');
        bloc.add(
          SetQueueRequested(queue: <QueueItem>[t1, t2], initialIndex: 1),
        );
        await _pumpEventQueue();

        driver.emitPosition(const Duration(seconds: 42));
        await _pumpEventQueue();
        bloc.add(const PauseRequested());
        await _pumpEventQueue();

        final snapshot = await queueStorage.loadSnapshot();
        expect(snapshot, isNotNull);
        final serialized = jsonEncode(snapshot!.toJson());
        expect(serialized.contains('st='), isFalse);
        expect(serialized.contains('ticket_'), isFalse);

        // Create a fresh PlayerBloc instance and restore snapshot without auto-playing.
        final freshDriver = _FakeAudioPlaybackDriver();
        final freshHandler = BoycottAudioHandler(driver: freshDriver);
        final freshBloc = PlayerBloc(
          audioHandler: freshHandler,
          sourceResolver: PlaybackSourceResolver(
            offlineStorage: offlineStorage,
            playbackRepository: playbackRepo,
          ),
          telemetryService: telemetryService,
          queueStorage: queueStorage,
        );
        addTearDown(() async {
          await freshBloc.close();
          await freshHandler.dispose();
        });

        freshBloc.add(const RestoreSavedQueueRequested());
        await _pumpEventQueue();

        expect(freshBloc.state.queue, hasLength(2));
        expect(freshBloc.state.currentIndex, 1);
        expect(freshBloc.state.currentTrack?.providerId, 'persist_2');
        expect(freshBloc.state.status, PlaybackStatus.paused);
        expect(freshBloc.state.position, const Duration(seconds: 42));
        expect(freshDriver.loadedSources, isEmpty);
      },
    );

    test('single close disposes cleanly without errors', () async {
      await bloc.close();
      await handler.dispose();
      expect(bloc.isClosed, isTrue);
      expect(driver.disposeCalls, 1);
    });

    test(
      'preloads next queue track when enabled and forwards DSP commands safely',
      () async {
        final t1 = _track('pre_1');
        final t2 = _track('pre_2');

        bloc.add(const PreloadNextTrackChanged(true));
        bloc.add(
          SetQueueRequested(queue: <QueueItem>[t1, t2], initialIndex: 0),
        );
        await _pumpEventQueue();

        expect(
          playbackRepo.resolveRequests.any(
            (r) =>
                r.providerId == 'pre_2' &&
                r.mode == PlaybackResolveMode.preload,
          ),
          isTrue,
        );

        bloc.add(const SkipSilenceChanged(true));
        bloc.add(const EqualizerChanged('rock', bands: <num>[4, 2, -1, 2, 4]));
        await _pumpEventQueue();

        expect(driver.skipSilenceCalls, <bool>[true]);
        expect(driver.equalizerCalls, <String>['rock']);
      },
    );

    test(
      'JustAudioPlaybackDriver degrades gracefully on UnsupportedError skip silence and null AndroidEqualizer',
      () async {
        final mockPlayer = _UnsupportedSkipSilenceAudioPlayer();
        final justAudioDriver = JustAudioPlaybackDriver(
          player: mockPlayer,
          ownsPlayer: true,
        );

        await expectLater(justAudioDriver.setSkipSilence(true), completes);
        await expectLater(
          justAudioDriver.setEqualizerPreset('bass_boost'),
          completes,
        );

        await justAudioDriver.dispose();
      },
    );
  });
}
