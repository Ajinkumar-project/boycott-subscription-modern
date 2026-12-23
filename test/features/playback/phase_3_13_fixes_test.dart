import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/core/platform/platform_capabilities.dart';
import 'package:boycott_subscription/core/storage/offline_media_storage.dart';
import 'package:boycott_subscription/core/storage/offline_media_storage_io.dart';
import 'package:boycott_subscription/core/storage/public_media_exporter_io.dart';
import 'package:boycott_subscription/core/storage/public_media_exporter_stub.dart';
import 'package:boycott_subscription/features/playback/bloc/player_bloc.dart';
import 'package:boycott_subscription/features/playback/bloc/player_event.dart';
import 'package:boycott_subscription/features/playback/bloc/player_state.dart';
import 'package:boycott_subscription/features/playback/models/playback_models.dart';
import 'package:boycott_subscription/features/playback/models/queue_item.dart';
import 'package:boycott_subscription/features/playback/repositories/playback_repository.dart';
import 'package:boycott_subscription/features/playback/services/audio_playback_driver.dart';
import 'package:boycott_subscription/features/playback/services/boycott_audio_handler.dart';
import 'package:boycott_subscription/features/playback/services/boycott_media_audio_handler.dart';
import 'package:boycott_subscription/features/playback/services/playback_media_bridge.dart';
import 'package:boycott_subscription/features/playback/services/playback_source_resolver.dart';
import 'package:boycott_subscription/features/playback/services/playback_telemetry_service.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _TrackingDriver implements AudioPlaybackDriver {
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

  final List<String> events = <String>[];
  bool _playing = false;
  Duration _position = Duration.zero;
  final Duration _duration = const Duration(seconds: 180);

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

  void emitSnapshot(DriverPlaybackSnapshot snapshot) {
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
    events.add('setAudioSource:${mediaItem.id}');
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
    events.add('play');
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
    events.add('pause');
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
    events.add('stop');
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
    events.add('seek:${position.inSeconds}');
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

class _DelayedPlaybackRepo implements PlaybackRepository {
  final Map<String, Completer<void>> gates = <String, Completer<void>>{};
  final List<String> resolvedIds = <String>[];

  @override
  Future<PlaybackResolution> resolveStream(
    PlaybackResolveRequest request, {
    CancelToken? cancelToken,
  }) async {
    resolvedIds.add(request.providerId);
    final gate = gates[request.providerId];
    if (gate != null) {
      await gate.future;
    }
    final path = '/api/playback/stream/${request.providerId}/?quality=160&st=t';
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
      Uri.parse('https://boycottsub-api.onrender.com').resolve(streamUrlOrPath);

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

class _NullOfflineStorage implements OfflineMediaStorage {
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

class _RecordingMediaBridge implements PlaybackMediaBridge {
  PlaybackMediaCallbacks? callbacks;
  final List<PlayerState> syncedStates = <PlayerState>[];

  @override
  void bindCallbacks(PlaybackMediaCallbacks callbacks) {
    this.callbacks = callbacks;
  }

  @override
  void unbindCallbacks() {
    callbacks = null;
  }

  @override
  void syncState(PlayerState state) {
    syncedStates.add(state);
  }
}

QueueItem _track(
  String id, {
  String? artworkUrl,
  String? artist = 'Singer',
  String? album = 'Album X',
}) {
  return QueueItem(
    providerId: id,
    song: NormalizedSong(
      id: 'jiosaavn:song:$id',
      provider: 'jiosaavn',
      providerId: id,
      title: 'Song $id',
      artists: artist != null
          ? <SongArtistRef>[SongArtistRef(id: 'a_$id', name: artist)]
          : const <SongArtistRef>[],
      album: album != null ? SongAlbumRef(id: 'alb', title: album) : null,
      artworkUrl: artworkUrl,
      durationSeconds: 180,
    ),
  );
}

Future<void> _pump([int ms = 25]) =>
    Future<void>.delayed(Duration(milliseconds: ms));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Phase 3.13 playback skip & play/pause synchronization', () {
    late _TrackingDriver driver;
    late BoycottAudioHandler handler;
    late _DelayedPlaybackRepo repo;
    late _RecordingMediaBridge bridge;
    late PlayerBloc bloc;

    setUp(() {
      driver = _TrackingDriver();
      handler = BoycottAudioHandler(driver: driver);
      repo = _DelayedPlaybackRepo();
      bridge = _RecordingMediaBridge();
      bloc = PlayerBloc(
        audioHandler: handler,
        sourceResolver: PlaybackSourceResolver(
          offlineStorage: _NullOfflineStorage(),
          playbackRepository: repo,
        ),
        telemetryService: PlaybackTelemetryService(
          playbackRepository: repo,
          queueStorage: InMemoryPlaybackTelemetryQueueStorage(),
        ),
        mediaBridge: bridge,
      );
    });

    tearDown(() async {
      await bloc.close();
      await handler.dispose();
    });

    test(
      'immediately stops previous track before resolving next track on skip',
      () async {
        final queue = <QueueItem>[_track('t1'), _track('t2')];
        bloc.add(SetQueueRequested(queue: queue, initialIndex: 0));
        await _pump();
        expect(bloc.state.status, PlaybackStatus.playing);
        expect(driver.playing, isTrue);

        driver.events.clear();
        final gate = Completer<void>();
        repo.gates['t2'] = gate;

        bloc.add(const NextTrackRequested());
        await _pump();

        // Previous track must be stopped immediately before t2 finishes resolving.
        expect(driver.events, contains('stop'));
        expect(driver.playing, isFalse);
        expect(bloc.state.status, PlaybackStatus.loading);
        expect(bloc.state.isResolvingSource, isTrue);

        // Buffering snapshots emitted while resolving surface cleanly.
        driver.emitSnapshot(
          const DriverPlaybackSnapshot(
            processingState: DriverProcessingState.buffering,
            playing: false,
          ),
        );
        await _pump();
        expect(bloc.state.status, PlaybackStatus.buffering);

        gate.complete();
        await _pump(40);
        expect(bloc.state.currentTrack?.providerId, 't2');
        expect(bloc.state.status, PlaybackStatus.playing);
        expect(driver.playing, isTrue);
      },
    );

    test(
      'rapid skips cancel superseded load and only play the latest selected track',
      () async {
        final queue = <QueueItem>[_track('t1'), _track('t2'), _track('t3')];
        bloc.add(SetQueueRequested(queue: queue, initialIndex: 0));
        await _pump();

        final g2 = Completer<void>();
        repo.gates['t2'] = g2;

        bloc.add(const NextTrackRequested());
        await _pump();
        bloc.add(const NextTrackRequested());
        await _pump(40);

        g2.complete();
        await _pump(40);

        expect(bloc.state.currentTrack?.providerId, 't3');
        expect(bloc.state.status, PlaybackStatus.playing);
        expect(driver.events.where((e) => e == 'setAudioSource:t2'), isEmpty);
      },
    );

    test(
      'pressing pause while resolving prevents track from auto-playing once loaded',
      () async {
        final gate = Completer<void>();
        repo.gates['t1'] = gate;

        bloc.add(PlayTrackRequested(track: _track('t1')));
        await _pump();
        expect(bloc.state.isResolvingSource, isTrue);

        bloc.add(const TogglePlayPauseRequested());
        await _pump();
        expect(bloc.state.status, PlaybackStatus.paused);

        gate.complete();
        await _pump(40);
        expect(bloc.state.status, PlaybackStatus.paused);
        expect(driver.playing, isFalse);
      },
    );

    test(
      'media notification callbacks dispatch play, pause, next, previous, seek, and stop to PlayerBloc',
      () async {
        final queue = <QueueItem>[_track('t1'), _track('t2')];
        bloc.add(SetQueueRequested(queue: queue, initialIndex: 0));
        await _pump();
        expect(bridge.callbacks, isNotNull);

        bridge.callbacks!.onPause();
        await _pump();
        expect(bloc.state.status, PlaybackStatus.paused);
        expect(driver.playing, isFalse);

        bridge.callbacks!.onPlay();
        await _pump();
        expect(bloc.state.status, PlaybackStatus.playing);
        expect(driver.playing, isTrue);

        bridge.callbacks!.onSeek(const Duration(seconds: 45));
        await _pump();
        expect(bloc.state.position, const Duration(seconds: 45));

        bridge.callbacks!.onSkipToNext();
        await _pump();
        expect(bloc.state.currentTrack?.providerId, 't2');

        bridge.callbacks!.onSkipToPrevious();
        await _pump();
        expect(bloc.state.currentTrack?.providerId, 't1');

        bridge.callbacks!.onStop();
        await _pump();
        expect(bloc.state.status, PlaybackStatus.paused);
        expect(driver.playing, isFalse);
      },
    );
  });

  group('BoycottMediaAudioHandler queue-aware controls & fallback artwork', () {
    test(
      'exposes Previous, Play/Pause, Next in compact indices and uses fallback artwork when missing',
      () async {
        final fallbackUri = Uri.file('/tmp/boycott_fallback.jpg');
        final mediaHandler = BoycottMediaAudioHandler(
          fallbackArtworkResolver: () async => fallbackUri,
        );
        final queue = <QueueItem>[
          _track('m1', artworkUrl: null, artist: '', album: null),
          _track('m2', artworkUrl: 'https://cdn.example.com/m2.jpg'),
          _track('m3', artworkUrl: 'https://cdn.example.com/m3.jpg'),
        ];

        mediaHandler.syncState(
          PlayerState.initial().copyWith(
            queue: queue,
            currentIndex: 1,
            status: PlaybackStatus.playing,
            duration: const Duration(seconds: 200),
          ),
        );

        final pbState = mediaHandler.playbackState.value;
        expect(pbState.playing, isTrue);
        expect(pbState.processingState, AudioProcessingState.ready);
        expect(
          pbState.controls,
          equals(<MediaControl>[
            MediaControl.skipToPrevious,
            MediaControl.pause,
            MediaControl.skipToNext,
            MediaControl.stop,
          ]),
        );
        expect(pbState.androidCompactActionIndices, equals(<int>[0, 1, 2]));
        expect(pbState.queueIndex, equals(1));
        expect(mediaHandler.queue.value, hasLength(3));
        expect(
          mediaHandler.mediaItem.value?.artUri,
          equals(Uri.parse('https://cdn.example.com/m2.jpg')),
        );

        // Switch to track with missing artwork & blank artist -> fallback art & defaults.
        mediaHandler.syncState(
          PlayerState.initial().copyWith(
            queue: queue,
            currentIndex: 0,
            status: PlaybackStatus.paused,
          ),
        );
        await _pump();

        expect(
          mediaHandler.playbackState.value.controls,
          contains(MediaControl.play),
        );
        expect(mediaHandler.mediaItem.value?.artist, equals('Unknown Artist'));
        expect(mediaHandler.mediaItem.value?.album, equals('Boycott Sub'));
        expect(mediaHandler.mediaItem.value?.artUri, equals(fallbackUri));
      },
    );
  });

  group('Android public Music/Boycott Sub audio & LRC export', () {
    late Directory tempDir;
    late NativeOfflineMediaStorage storage;
    const channel = MethodChannel('boycott_sub/public_media_export');

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('boycott_export_test_');
      storage = NativeOfflineMediaStorage(baseDirectoryPath: tempDir.path);
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test(
      'exports audio preserving extension and matching .lrc sidecar with timestamps, prevents duplicates, and preserves private files',
      () async {
        final calls = <Map<dynamic, dynamic>>[];
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              final args = call.arguments as Map<dynamic, dynamic>;
              calls.add(args);
              final already = args['existingAudioUri'] != null;
              return <String, dynamic>{
                'audioUri': 'content://media/external/audio/media/42',
                'audioFilename': args['audioFilename'],
                'audioRelativePath': 'Music/Boycott Sub',
                'alreadyExported': already,
                'lyricsExported': args['sourceLyricsPath'] != null,
                'lyricsUri': args['sourceLyricsPath'] != null
                    ? 'content://media/external/file/99'
                    : null,
                'lyricsFilename': args['lyricsFilename'],
                'lyricsRelativePath': args['sourceLyricsPath'] != null
                    ? 'Music/Boycott Sub'
                    : null,
              };
            });

        final stage = await storage.beginStagedAudio('exp1');
        await storage.writeStagedAudioBytes(
          stage,
          Uint8List.fromList(<int>[10, 20, 30, 40]),
        );
        const lrcContent = '[00:01.00]Hello\n[00:05.50]Boycott Sub';
        final record = await storage.commitStagedAudio(
          stage,
          metadata: const OfflineTrackMetadata(
            providerId: 'exp1',
            title: 'Song: One/Demo',
            artist: 'Artist 1',
            album: 'Album 1',
            container: 'm4a',
            durationSeconds: 120,
          ),
          lyrics: const OfflineLyricsPayload(
            content: lrcContent,
            format: OfflineLyricsFormat.lrc,
          ),
        );

        final exporter = AndroidPublicMediaExporter(
          offlineStorage: storage,
          capabilities: PlatformCapabilities.forPlatform(
            AppTargetPlatform.android,
          ),
        );

        final first = await exporter.exportTrack(record);
        expect(first.alreadyExported, isFalse);
        expect(first.audioRelativePath, equals('Music/Boycott Sub'));
        expect(first.audioFilename, equals('Song_ One_Demo.m4a'));
        expect(first.lyricsExported, isTrue);
        expect(first.lyricsFilename, equals('Song_ One_Demo.lrc'));
        expect(calls.single['audioMimeType'], equals('audio/mp4'));
        expect(
          File(calls.single['sourceLyricsPath'] as String).readAsStringSync(),
          equals(lrcContent),
        );

        // Private offline copy remains completely intact.
        expect(await File(record.audioLocation).exists(), isTrue);

        // Metadata persisted export URIs -> second export reports alreadyExported.
        final reloaded = await storage.getTrack('exp1');
        expect(reloaded?.isExportedToPublicStorage, isTrue);
        expect(
          reloaded?.exportedAudioUri,
          equals('content://media/external/audio/media/42'),
        );
        final second = await exporter.exportTrack(reloaded!);
        expect(second.alreadyExported, isTrue);
        expect(calls.last['existingAudioUri'], isNotNull);
        expect(
          calls.last['existingLyricsRelativePath'],
          equals('Music/Boycott Sub'),
        );
      },
    );

    test(
      'handles missing lyrics gracefully and maps storage/permission errors cleanly',
      () async {
        final stage = await storage.beginStagedAudio('nolrc');
        await storage.writeStagedAudioBytes(
          stage,
          Uint8List.fromList(<int>[1, 2, 3]),
        );
        final record = await storage.commitStagedAudio(
          stage,
          metadata: const OfflineTrackMetadata(
            providerId: 'nolrc',
            title: 'Instrumental',
            container: 'mp3',
          ),
        );

        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              final args = call.arguments as Map<dynamic, dynamic>;
              return <String, dynamic>{
                'audioUri': 'content://media/external/audio/media/77',
                'audioFilename': args['audioFilename'],
                'audioRelativePath': 'Music/Boycott Sub',
                'alreadyExported': false,
                'lyricsExported': false,
              };
            });

        final exporter = AndroidPublicMediaExporter(
          offlineStorage: storage,
          capabilities: PlatformCapabilities.forPlatform(
            AppTargetPlatform.android,
          ),
        );
        final ok = await exporter.exportTrack(record);
        expect(ok.audioFilename, equals('Instrumental.mp3'));
        expect(ok.lyricsExported, isFalse);

        // Insufficient storage error mapping.
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              throw PlatformException(
                code: 'INSUFFICIENT_STORAGE',
                message: 'No space left on device (ENOSPC)',
              );
            });
        await expectLater(
          () => exporter.exportTrack(record),
          throwsA(
            isA<StorageFailure>().having(
              (f) => f.isInsufficientSpace,
              'isInsufficientSpace',
              isTrue,
            ),
          ),
        );

        // Permission denied error mapping.
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              throw PlatformException(
                code: 'PERMISSION_DENIED',
                message: 'SecurityException',
              );
            });
        await expectLater(
          () => exporter.exportTrack(record),
          throwsA(isA<AuthorizationFailure>()),
        );
      },
    );

    test(
      'SAF folder export saves audio + matching .lrc, handles cancel/duplicates/unsupported format/errors',
      () async {
        final calls = <MethodCall>[];
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              calls.add(call);
              final args = call.arguments as Map<dynamic, dynamic>;
              if (call.method == 'exportTrackToPickedFolder') {
                return <String, dynamic>{
                  'cancelled': false,
                  'audioUri':
                      'content://com.android.externalstorage.documents/tree/primary%3AMusic/document/1',
                  'audioFilename': args['audioFilename'],
                  'audioRelativePath': 'Music/Saved',
                  'alreadyExported': false,
                  'lyricsExported': args['sourceLyricsPath'] != null,
                  'lyricsUri': args['sourceLyricsPath'] != null
                      ? 'content://com.android.externalstorage.documents/tree/primary%3AMusic/document/2'
                      : null,
                  'lyricsFilename': args['lyricsFilename'],
                  'lyricsRelativePath': args['sourceLyricsPath'] != null
                      ? 'Music/Saved'
                      : null,
                };
              }
              if (call.method == 'exportLyricsToPickedFolder') {
                return <String, dynamic>{
                  'cancelled': false,
                  'alreadyExported': false,
                  'lyricsExported': true,
                  'lyricsUri':
                      'content://com.android.externalstorage.documents/tree/primary%3AMusic/document/3',
                  'lyricsFilename': args['lyricsFilename'],
                  'lyricsRelativePath': 'Music/Saved',
                };
              }
              return null;
            });

        final stage = await storage.beginStagedAudio('saf1');
        await storage.writeStagedAudioBytes(
          stage,
          Uint8List.fromList(<int>[1, 2, 3, 4]),
        );
        const lrc = '[00:02.00]SAF line';
        final record = await storage.commitStagedAudio(
          stage,
          metadata: const OfflineTrackMetadata(
            providerId: 'saf1',
            title: 'Picked Track',
            container: 'flac',
          ),
          lyrics: const OfflineLyricsPayload(
            content: lrc,
            format: OfflineLyricsFormat.lrc,
          ),
        );

        final exporter = AndroidPublicMediaExporter(
          offlineStorage: storage,
          capabilities: PlatformCapabilities.forPlatform(
            AppTargetPlatform.android,
          ),
        );
        expect(exporter.supportsCustomDestinationPicker, isTrue);

        final safResult = await exporter.exportTrackToUserFolder(record);
        expect(safResult.cancelled, isFalse);
        expect(safResult.audioFilename, equals('Picked Track.flac'));
        expect(safResult.audioRelativePath, equals('Music/Saved'));
        expect(safResult.lyricsExported, isTrue);
        expect(safResult.lyricsFilename, equals('Picked Track.lrc'));
        expect(calls.first.method, equals('exportTrackToPickedFolder'));
        expect(
          (calls.first.arguments as Map<dynamic, dynamic>)['audioMimeType'],
          equals('audio/flac'),
        );

        final lyricsResult = await exporter.exportLyricsToUserFolder(record);
        expect(lyricsResult.cancelled, isFalse);
        expect(lyricsResult.lyricsExported, isTrue);
        expect(lyricsResult.lyricsFilename, equals('Picked Track.lrc'));

        // Unsupported audio extension rejected cleanly before opening picker.
        final badRecord = record.copyWith(container: 'exe');
        await expectLater(
          () => exporter.exportTrackToUserFolder(badRecord),
          throwsA(
            isA<ValidationFailure>().having(
              (f) => f.code,
              'code',
              'UNSUPPORTED_FORMAT',
            ),
          ),
        );

        // Missing lyrics throws NotFoundFailure (never writes fake/empty file).
        final stageNoLrc = await storage.beginStagedAudio('saf_nolrc');
        await storage.writeStagedAudioBytes(
          stageNoLrc,
          Uint8List.fromList(<int>[5, 6]),
        );
        final noLrcRecord = await storage.commitStagedAudio(
          stageNoLrc,
          metadata: const OfflineTrackMetadata(
            providerId: 'saf_nolrc',
            title: 'No Lyrics',
            container: 'mp3',
          ),
        );
        await expectLater(
          () => exporter.exportLyricsToUserFolder(noLrcRecord),
          throwsA(
            isA<NotFoundFailure>().having(
              (f) => f.code,
              'code',
              'LYRICS_NOT_FOUND',
            ),
          ),
        );

        // User cancellation maps cleanly without throwing.
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              return <String, dynamic>{'cancelled': true};
            });
        final cancelled = await exporter.exportTrackToUserFolder(record);
        expect(cancelled.cancelled, isTrue);

        // EXPORT_BUSY maps cleanly.
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              throw PlatformException(
                code: 'EXPORT_BUSY',
                message: 'Picker already open',
              );
            });
        await expectLater(
          () => exporter.exportTrackToUserFolder(record),
          throwsA(
            isA<ValidationFailure>().having(
              (f) => f.code,
              'code',
              'EXPORT_BUSY',
            ),
          ),
        );
      },
    );

    test('Web stub exporter cleanly reports unsupported platform', () async {
      const stub = UnsupportedPublicMediaExporter();
      expect(stub.isSupported, isFalse);
      expect(stub.supportsCustomDestinationPicker, isFalse);
      const webRecord = OfflineTrackRecord(
        providerId: 'w1',
        title: 'Web Track',
        audioLocation: 'indexeddb://audio/w1',
      );
      await expectLater(
        () => stub.exportTrack(webRecord),
        throwsA(isA<ConfigurationFailure>()),
      );
      await expectLater(
        () => stub.exportTrackToUserFolder(webRecord),
        throwsA(isA<ConfigurationFailure>()),
      );
      await expectLater(
        () => stub.exportLyricsToUserFolder(webRecord),
        throwsA(isA<ConfigurationFailure>()),
      );
    });
  });
}
