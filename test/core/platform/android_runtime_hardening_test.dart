import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:boycott_subscription/app/platform_bootstrap_io.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/core/storage/offline_media_storage.dart';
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
import 'package:just_audio_background/just_audio_background.dart';

class _FakeDriver implements AudioPlaybackDriver {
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

  bool _playing = false;
  Duration _position = Duration.zero;
  final Duration _duration = const Duration(seconds: 210);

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

  void emitExternalSnapshot(DriverPlaybackSnapshot snapshot) {
    _playing = snapshot.playing;
    snapshotController.add(snapshot);
  }

  @override
  Future<void> setAudioSource({
    required Uri uri,
    required MediaItem mediaItem,
    Duration initialPosition = Duration.zero,
    bool preload = true,
  }) async {
    _position = initialPosition;
    durationController.add(_duration);
    snapshotController.add(
      DriverPlaybackSnapshot(
        processingState: DriverProcessingState.ready,
        playing: _playing,
      ),
    );
  }

  @override
  Future<void> play() async {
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
    _position = position;
    positionController.add(position);
  }

  @override
  Future<void> setVolume(double volume) async {
    volumeController.add(volume);
  }

  @override
  Future<void> setSkipSilence(bool enabled) async {}

  @override
  Future<void> setEqualizerPreset(String preset, {List<num>? bands}) async {}

  @override
  Future<void> dispose() async {
    await snapshotController.close();
    await positionController.close();
    await durationController.close();
    await bufferedController.close();
    await volumeController.close();
    await errorController.close();
  }
}

class _FakePlaybackRepository implements PlaybackRepository {
  final List<PlaybackTelemetryRequest> recordedEvents =
      <PlaybackTelemetryRequest>[];

  @override
  Future<PlaybackResolution> resolveStream(
    PlaybackResolveRequest request, {
    CancelToken? cancelToken,
  }) async {
    final quality = request.quality?.wireValue ?? '160';
    final path =
        '/api/playback/stream/${request.providerId}/?quality=$quality&st=signed_secret';
    return PlaybackResolution(
      provider: 'jiosaavn',
      providerId: request.providerId,
      streamUrl: path,
      resolvedStreamUri: resolveStreamUri(path),
      selectedQuality: quality,
      durationSeconds: 210,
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
    recordedEvents.add(request);
    return const PlaybackTelemetryResponse(recorded: true);
  }

  @override
  Future<PlaybackTelemetryResponse> recordProgress(
    PlaybackTelemetryRequest request, {
    CancelToken? cancelToken,
  }) async {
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
  @override
  Future<TrackLyrics> getSongLyrics(
    String providerSongId, {
    CancelToken? cancelToken,
  }) async {
    return TrackLyrics(songId: providerSongId, synced: false);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RecordingQueueStorage implements PlaybackQueueStorage {
  final List<PlaybackQueueSnapshot> savedSnapshots = <PlaybackQueueSnapshot>[];

  @override
  Future<void> saveSnapshot(PlaybackQueueSnapshot snapshot) async {
    savedSnapshots.add(snapshot);
  }

  @override
  Future<PlaybackQueueSnapshot?> loadSnapshot() async =>
      savedSnapshots.isNotEmpty ? savedSnapshots.last : null;

  @override
  Future<void> clear() async {
    savedSnapshots.clear();
  }
}

QueueItem _buildTrack(
  String id, {
  String? artworkUrl = 'https://cdn.example.com/art.jpg',
  String? albumTitle = 'Test Album',
  String? remoteStreamUrl,
}) {
  return QueueItem(
    providerId: id,
    song: NormalizedSong(
      id: 'jiosaavn:song:$id',
      provider: 'jiosaavn',
      providerId: id,
      title: 'Track $id',
      artists: const <SongArtistRef>[SongArtistRef(id: 'a1', name: 'Artist A')],
      album: albumTitle != null
          ? SongAlbumRef(id: 'alb1', title: albumTitle)
          : null,
      artworkUrl: artworkUrl,
      durationSeconds: 210,
    ),
    remoteStreamUrl: remoteStreamUrl,
    sourceContext: 'android_runtime_test',
  );
}

Future<void> _pumpEventQueue() =>
    Future<void>.delayed(const Duration(milliseconds: 20));

void main() {
  group('Android manifest runtime contracts', () {
    test(
      'main manifest declares required services, permissions, and hardening',
      () {
        final manifest = File(
          'android/app/src/main/AndroidManifest.xml',
        ).readAsStringSync();

        expect(manifest, contains('android.permission.POST_NOTIFICATIONS'));
        expect(manifest, contains('android.permission.FOREGROUND_SERVICE'));
        expect(
          manifest,
          contains('android.permission.FOREGROUND_SERVICE_MEDIA_PLAYBACK'),
        );
        expect(manifest, contains('android.permission.INTERNET'));
        expect(manifest, contains('android.permission.WAKE_LOCK'));
        expect(manifest, contains('android:allowBackup="false"'));
        expect(manifest, contains('android:usesCleartextTraffic="false"'));
        expect(manifest, contains('com.ryanheise.audioservice.AudioService'));
        expect(
          manifest,
          contains('android:foregroundServiceType="mediaPlayback"'),
        );
        expect(
          manifest,
          contains('com.ryanheise.audioservice.MediaButtonReceiver'),
        );
        expect(manifest, contains('android:name=".MainActivity"'));

        final mainActivity = File(
          'android/app/src/main/kotlin/com/example/boycott_subscription/MainActivity.kt',
        ).readAsStringSync();
        expect(mainActivity, contains('AudioServiceActivity'));
        expect(mainActivity, contains('boycott_sub/public_media_export'));
        expect(mainActivity, contains('MediaStore.Audio.Media'));

        // Phantom service and broad legacy storage permissions must stay absent.
        expect(manifest, isNot(contains('JustAudioBackgroundService')));
        expect(manifest, isNot(contains('READ_EXTERNAL_STORAGE')));
        expect(manifest, isNot(contains('WRITE_EXTERNAL_STORAGE')));
        expect(manifest, isNot(contains('MANAGE_EXTERNAL_STORAGE')));
      },
    );

    test(
      'debug manifest enables cleartext traffic with explicit tools override',
      () {
        final debugManifest = File(
          'android/app/src/debug/AndroidManifest.xml',
        ).readAsStringSync();

        expect(debugManifest, contains('android:usesCleartextTraffic="true"'));
        expect(
          debugManifest,
          contains('tools:replace="android:usesCleartextTraffic"'),
        );
      },
    );
  });

  group('Android notification channel & MediaItem sanitization', () {
    test('notification channel uses app-owned identifiers', () {
      expect(
        kAndroidNotificationChannelId,
        equals('com.example.boycott_subscription.channel.audio'),
      );
      expect(kAndroidNotificationChannelId, isNot(contains('bg_demo')));
      expect(kAndroidNotificationChannelName.trim(), isNotEmpty);
      expect(kAndroidNotificationChannelDescription.trim(), isNotEmpty);
    });

    test(
      'buildMediaItem keeps HTTPS artwork and excludes local paths and signed URLs',
      () {
        final remoteItem = _buildTrack(
          'song-1',
          artworkUrl: 'https://cdn.example.com/cover.jpg',
          remoteStreamUrl:
              'https://api.example.com/stream/song-1?st=secret_token',
        );
        final mediaItem = BoycottAudioHandler.buildMediaItem(remoteItem);

        expect(mediaItem.id, equals('song-1'));
        expect(mediaItem.title, equals('Track song-1'));
        expect(mediaItem.artist, equals('Artist A'));
        expect(mediaItem.album, equals('Test Album'));
        expect(mediaItem.duration, equals(const Duration(seconds: 210)));
        expect(
          mediaItem.artUri,
          equals(Uri.parse('https://cdn.example.com/cover.jpg')),
        );
        expect(mediaItem.extras.toString(), isNot(contains('secret_token')));
        expect(mediaItem.extras.toString(), isNot(contains('?st=')));

        final localArtItem = _buildTrack(
          'song-2',
          artworkUrl: 'file:///data/user/0/app/offline/cover.jpg',
        );
        final localMediaItem = BoycottAudioHandler.buildMediaItem(localArtItem);
        expect(localMediaItem.artUri, isNull);
      },
    );
  });

  group('PlayerBloc external Android pause & stop handling', () {
    late DateTime now;
    late _FakeDriver driver;
    late BoycottAudioHandler handler;
    late _FakePlaybackRepository playbackRepo;
    late _FakeOfflineMediaStorage offlineStorage;
    late _FakeLyricsRepository lyricsRepo;
    late LyricsCubit lyricsCubit;
    late _RecordingQueueStorage queueStorage;
    late PlaybackTelemetryService telemetryService;
    late PlayerBloc bloc;

    setUp(() {
      now = DateTime.utc(2026, 12, 19, 12, 0, 0);
      driver = _FakeDriver();
      handler = BoycottAudioHandler(driver: driver);
      playbackRepo = _FakePlaybackRepository();
      offlineStorage = _FakeOfflineMediaStorage();
      lyricsRepo = _FakeLyricsRepository();
      lyricsCubit = LyricsCubit(
        lyricsRepository: lyricsRepo,
        offlineStorage: offlineStorage,
      );
      queueStorage = _RecordingQueueStorage();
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
        random: Random(7),
      );
    });

    tearDown(() async {
      await bloc.close();
      await lyricsCubit.close();
      await handler.dispose();
    });

    test(
      'external pause (ready, playing=false) flushes telemetry and persists snapshot',
      () async {
        bloc.add(PlayTrackRequested(track: _buildTrack('ext-pause')));
        await _pumpEventQueue();

        expect(bloc.state.status, PlaybackStatus.playing);
        driver.emitPosition(const Duration(seconds: 42));
        await _pumpEventQueue();

        final eventsBefore = playbackRepo.recordedEvents.length;
        final savesBefore = queueStorage.savedSnapshots.length;

        driver.emitExternalSnapshot(
          const DriverPlaybackSnapshot(
            processingState: DriverProcessingState.ready,
            playing: false,
          ),
        );
        await _pumpEventQueue();

        expect(bloc.state.status, PlaybackStatus.paused);
        expect(playbackRepo.recordedEvents.length, equals(eventsBefore + 1));
        expect(playbackRepo.recordedEvents.last.positionSeconds, equals(42));
        expect(queueStorage.savedSnapshots.length, greaterThan(savesBefore));
        expect(
          queueStorage.savedSnapshots.last.position,
          equals(const Duration(seconds: 42)),
        );
      },
    );

    test(
      'external stop (idle, playing=false) flushes telemetry and persists snapshot',
      () async {
        bloc.add(PlayTrackRequested(track: _buildTrack('ext-stop')));
        await _pumpEventQueue();

        expect(bloc.state.status, PlaybackStatus.playing);
        driver.emitPosition(const Duration(seconds: 67));
        await _pumpEventQueue();

        final eventsBefore = playbackRepo.recordedEvents.length;
        final savesBefore = queueStorage.savedSnapshots.length;

        driver.emitExternalSnapshot(
          const DriverPlaybackSnapshot(
            processingState: DriverProcessingState.idle,
            playing: false,
          ),
        );
        await _pumpEventQueue();

        expect(bloc.state.status, PlaybackStatus.paused);
        expect(bloc.state.hasQueue, isTrue);
        expect(playbackRepo.recordedEvents.length, equals(eventsBefore + 1));
        expect(playbackRepo.recordedEvents.last.positionSeconds, equals(67));
        expect(queueStorage.savedSnapshots.length, greaterThan(savesBefore));
        expect(
          queueStorage.savedSnapshots.last.position,
          equals(const Duration(seconds: 67)),
        );
      },
    );
  });
}
