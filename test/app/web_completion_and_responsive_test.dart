import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:boycott_subscription/Downloads/song_pipeline_service.dart';
import 'package:boycott_subscription/Ui/account_page.dart';
import 'package:boycott_subscription/Ui/downloads_page.dart';
import 'package:boycott_subscription/Ui/login_page.dart';
import 'package:boycott_subscription/Ui/miniPlayer.dart';
import 'package:boycott_subscription/Ui/player_page.dart';
import 'package:boycott_subscription/Ui/register_page.dart';
import 'package:boycott_subscription/Ui/settings_page.dart';
import 'package:boycott_subscription/app/app.dart';
import 'package:boycott_subscription/core/network/auth_api_service.dart';
import 'package:boycott_subscription/core/network/models/auth_models.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/core/platform/platform_capabilities.dart';
import 'package:boycott_subscription/core/storage/offline_media_storage.dart';
import 'package:boycott_subscription/core/storage/offline_media_storage_web.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_cubit.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_state.dart';
import 'package:boycott_subscription/features/downloads/cubit/downloads_cubit.dart';
import 'package:boycott_subscription/features/downloads/services/offline_download_service.dart';
import 'package:boycott_subscription/features/playback/bloc/player_bloc.dart';
import 'package:boycott_subscription/features/playback/bloc/player_event.dart';
import 'package:boycott_subscription/features/playback/bloc/player_state.dart'
    as playback;
import 'package:boycott_subscription/features/playback/models/playback_models.dart';
import 'package:boycott_subscription/features/playback/models/queue_item.dart';
import 'package:boycott_subscription/features/playback/repositories/playback_repository.dart';
import 'package:boycott_subscription/features/playback/services/audio_playback_driver.dart';
import 'package:boycott_subscription/features/playback/services/boycott_audio_handler.dart';
import 'package:boycott_subscription/features/playback/services/playback_queue_storage.dart';
import 'package:boycott_subscription/features/playback/services/playback_source_resolver.dart';
import 'package:boycott_subscription/features/playback/services/playback_telemetry_service.dart';
import 'package:dio/dio.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:material_ui/material_ui.dart';

class _FakeAudioPlayer extends Fake implements AudioPlayer {
  @override
  Future<void> dispose() async {}
}

class _FakeAuthApiService extends Fake implements AuthApiService {}

class _FakeAuthCubit extends Cubit<AuthState> implements AuthCubit {
  _FakeAuthCubit(super.initialState);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeDownloadCoordinator extends Fake
    implements OfflineDownloadCoordinator {
  @override
  Future<int> cleanupOrphanedStagingFiles() async => 0;

  @override
  Future<List<OfflineTrackRecord>> listOfflineTracks() async =>
      const <OfflineTrackRecord>[];

  @override
  Future<int> computeTotalSizeBytes() async => 0;
}

class _StubPlaybackRepo extends Fake implements PlaybackRepository {
  @override
  Future<PlaybackResolution> resolveStream(
    PlaybackResolveRequest request, {
    CancelToken? cancelToken,
  }) async => PlaybackResolution(
    providerId: request.providerId,
    streamUrl:
        'https://boycottsub-api.onrender.com/api/playback/stream/${request.providerId}/?st=t',
    resolvedStreamUri: Uri.parse(
      'https://boycottsub-api.onrender.com/api/playback/stream/${request.providerId}/?st=t',
    ),
    selectedQuality: '320',
    durationSeconds: 180,
  );

  @override
  Uri resolveStreamUri(String streamUrlOrPath) => Uri.parse(streamUrlOrPath);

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
}

class _NoopOfflineStorage extends Fake implements OfflineMediaStorage {
  @override
  bool get isSupported => false;

  @override
  Future<bool> hasAudio(String providerId) async => false;

  @override
  Future<bool> hasTrackByTitle(String title) async => false;

  @override
  Future<OfflineTrackRecord?> getTrack(String providerId) async => null;

  @override
  Future<String?> resolveAudioLocation(String providerId) async => null;

  @override
  Future<String?> resolveAudioLocationByTitle(String title) async => null;
}

class _FakeDriver implements AudioPlaybackDriver {
  final _snap = StreamController<DriverPlaybackSnapshot>.broadcast();
  final _pos = StreamController<Duration>.broadcast();
  final _dur = StreamController<Duration?>.broadcast();
  final _buf = StreamController<Duration>.broadcast();
  final _vol = StreamController<double>.broadcast();
  final _err = StreamController<DriverPlaybackError>.broadcast();

  bool _playing = false;
  double lastVolume = 1.0;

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
    _snap.add(
      const DriverPlaybackSnapshot(
        processingState: DriverProcessingState.ready,
        playing: false,
      ),
    );
  }

  @override
  Future<void> play() async {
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
    _snap.add(
      const DriverPlaybackSnapshot(
        processingState: DriverProcessingState.idle,
        playing: false,
      ),
    );
  }

  @override
  Future<void> seek(Duration position) async {}

  @override
  Future<void> setVolume(double volume) async {
    lastVolume = volume;
    _vol.add(volume);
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

class _NoopQueueStorage implements PlaybackQueueStorage {
  @override
  Future<PlaybackQueueSnapshot?> loadSnapshot() async => null;

  @override
  Future<void> saveSnapshot(PlaybackQueueSnapshot snapshot) async {}

  @override
  Future<void> clear() async {}
}

class _NoOpTelemetry extends Fake implements PlaybackTelemetryService {
  @override
  bool get isLocallyPrivacySuppressed => false;

  @override
  bool get isPrivacySuppressedForSession => false;

  @override
  void setLocalPrivacySuppression(bool suppressed) {}

  @override
  Future<void> onTrackStarted(
    QueueItem track, {
    Duration position = Duration.zero,
  }) async {}

  @override
  Future<void> onPaused(Duration position) async {}

  @override
  Future<void> onResumed(Duration position) async {}

  @override
  Future<void> onPositionUpdated(
    Duration position, {
    required bool isPlaying,
  }) async {}

  @override
  Future<void> onCompleted(Duration position) async {}

  @override
  Future<void> onSkipped(Duration position) async {}

  @override
  void resetSession() {}

  @override
  Future<int> flushPending() async => 0;
}

class _FakePipeline extends Fake implements SongPipelineService {
  @override
  OfflineMediaStorage get offlineStorage => _NoopOfflineStorage();
}

Widget _wrapScreen({
  required Widget child,
  PlayerBloc? playerBloc,
  AuthCubit? authCubit,
  DownloadsCubit? downloadsCubit,
}) {
  return BoycottAppScope(
    songPipelineService: _FakePipeline(),
    playerBloc: playerBloc,
    authCubit: authCubit,
    downloadsCubit: downloadsCubit,
    child: MaterialApp(home: child),
  );
}

const _viewports = <Size>[
  Size(1440, 900),
  Size(1280, 800),
  Size(768, 1024),
  Size(390, 844),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Web runtime fixes', () {
    test('classifyPlaybackError maps browser autoplay NotAllowedError', () {
      final err = JustAudioPlaybackDriver.classifyPlaybackError(
        Exception(
          "NotAllowedError: play() failed because the user didn't interact with the document first.",
        ),
      );
      expect(
        err.message,
        'Browser blocked automatic playback. Tap Play to start listening.',
      );
      expect(err.isUnauthorized, isFalse);
      expect(err.isNetworkError, isFalse);
    });

    test(
      'WebOfflineMediaStorage resolves accurate MIME types for audio containers',
      () async {
        final storage = WebOfflineMediaStorage(
          metaBoxName: 'test_web_mime_meta',
          audioBoxName: 'test_web_mime_audio',
          lyricsBoxName: 'test_web_mime_lyrics',
        );
        Hive.init(
          '/tmp/boycott_web_mime_test_${DateTime.now().microsecondsSinceEpoch}',
        );
        for (final entry in <String, String>{
          'mp3': 'audio/mpeg',
          'flac': 'audio/flac',
          'ogg': 'audio/ogg',
          'opus': 'audio/ogg',
          'wav': 'audio/wav',
          'webm': 'audio/webm',
          'm4a': 'audio/mp4',
        }.entries) {
          final handle = await storage.beginStagedAudio(
            'track_${entry.key}',
            extension: entry.key,
          );
          await storage.writeStagedAudioBytes(
            handle,
            Uint8List.fromList(<int>[1, 2, 3, 4]),
          );
          await storage.commitStagedAudio(
            handle,
            metadata: OfflineTrackMetadata(
              providerId: 'track_${entry.key}',
              title: 'Sample ${entry.key}',
              quality: '320',
              container: entry.key,
            ),
          );
          final dataUri = await storage.resolveAudioLocation(
            'track_${entry.key}',
          );
          expect(dataUri, startsWith('data:${entry.value};'));
        }
        await Hive.close();
      },
    );
  });

  group('Responsive Web viewport audit (1440 / 1280 / 768 / 390)', () {
    late Directory tempHiveDir;

    setUpAll(() async {
      tempHiveDir = await Directory.systemTemp.createTemp('boycott_resp_hive_');
      Hive.init(tempHiveDir.path);
      await Hive.openBox('favorite');
      await Hive.openBox('settings');
    });

    tearDownAll(() async {
      await Hive.close();
      if (await tempHiveDir.exists()) {
        await tempHiveDir.delete(recursive: true);
      }
    });

    for (final size in _viewports) {
      final label = '${size.width.toInt()}x${size.height.toInt()}';

      testWidgets(
        'AccountPage handles empty name and renders cleanly at $label',
        (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          final authCubit = _FakeAuthCubit(
            const AuthAuthenticated(
              user: UserProfile(
                id: 1,
                username: 'listener',
                email: '',
                displayName: '',
                avatarUrl: '',
              ),
            ),
          );

          await tester.pumpWidget(
            _wrapScreen(
              authCubit: authCubit,
              child: AccountPage(authCubit: authCubit),
            ),
          );
          await tester.pump();
          expect(find.text('?'), findsOneWidget);
          expect(tester.takeException(), isNull);
          await authCubit.close();
        },
      );

      testWidgets('LoginPage & RegisterPage render cleanly at $label', (
        tester,
      ) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final authCubit = AuthCubit(authApiService: _FakeAuthApiService());
        await tester.pumpWidget(
          _wrapScreen(
            authCubit: authCubit,
            child: LoginPage(authCubit: authCubit),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(
          _wrapScreen(
            authCubit: authCubit,
            child: RegisterPage(authCubit: authCubit),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
        await authCubit.close();
      });

      testWidgets(
        'PlayerPage shows Shuffle, Repeat, and Volume controls cleanly at $label',
        (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          final driver = _FakeDriver();
          final handler = BoycottAudioHandler(driver: driver);
          final playbackRepo = _StubPlaybackRepo();
          final playerBloc = PlayerBloc(
            audioHandler: handler,
            sourceResolver: PlaybackSourceResolver(
              playbackRepository: playbackRepo,
              offlineStorage: _NoopOfflineStorage(),
            ),
            queueStorage: _NoopQueueStorage(),
            telemetryService: _NoOpTelemetry(),
          );
          final player = _FakeAudioPlayer();
          addTearDown(() async {
            await playerBloc.close();
            await handler.dispose();
          });

          await tester.pumpWidget(
            _wrapScreen(
              playerBloc: playerBloc,
              child: PlayerPage(songdata: const [], player: player),
            ),
          );

          final track = QueueItem(
            providerId: 'w1',
            song: const NormalizedSong(
              id: 'jiosaavn:song:w1',
              provider: 'jiosaavn',
              providerId: 'w1',
              title: 'Web Track Title With Reasonably Long Name',
              artists: <SongArtistRef>[
                SongArtistRef(id: 'a1', name: 'Test Artist'),
              ],
              durationSeconds: 180,
            ),
          );
          playerBloc.add(SetQueueRequested(queue: <QueueItem>[track]));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 50));

          expect(find.byTooltip('Shuffle Off'), findsOneWidget);
          expect(find.byTooltip('Repeat Off'), findsOneWidget);
          expect(find.byTooltip('Mute'), findsOneWidget);

          await tester.tap(find.byTooltip('Shuffle Off'));
          await tester.pump(const Duration(milliseconds: 20));
          expect(playerBloc.state.shuffleEnabled, isTrue);

          await tester.tap(find.byTooltip('Repeat Off'));
          await tester.pump(const Duration(milliseconds: 20));
          expect(playerBloc.state.repeatMode, playback.RepeatMode.one);

          await tester.tap(find.byTooltip('Mute'));
          await tester.pump(const Duration(milliseconds: 20));
          expect(playerBloc.state.volume, 0.0);

          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'Miniplayer & DownloadsPage (Web storage warning) render cleanly at $label',
        (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          final player = _FakeAudioPlayer();
          final webStorage = WebOfflineMediaStorage(
            metaBoxName: 'dl_meta_${size.width.toInt()}',
            audioBoxName: 'dl_audio_${size.width.toInt()}',
            lyricsBoxName: 'dl_lyrics_${size.width.toInt()}',
          );
          final downloadsCubit = DownloadsCubit(
            coordinator: _FakeDownloadCoordinator(),
            offlineStorage: webStorage,
          );

          await tester.pumpWidget(
            _wrapScreen(
              downloadsCubit: downloadsCubit,
              child: Column(
                children: [
                  Expanded(
                    child: DownloadsPage(
                      player: player,
                      downloadsCubit: downloadsCubit,
                    ),
                  ),
                  Miniplayer(player: player, color: Colors.purple),
                ],
              ),
            ),
          );
          await tester.pump();
          expect(
            find.textContaining('Browser IndexedDB offline storage'),
            findsOneWidget,
          );
          expect(
            find.byTooltip('Export All to Music/Boycott Sub'),
            findsNothing,
          );
          expect(tester.takeException(), isNull);
          await downloadsCubit.close();
        },
      );

      testWidgets('SettingsPage renders cleanly at $label', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final authCubit = _FakeAuthCubit(const AuthUnauthenticated());
        await tester.pumpWidget(
          _wrapScreen(
            authCubit: authCubit,
            child: SettingsPage(
              authCubit: authCubit,
              capabilities: PlatformCapabilities.forPlatform(
                AppTargetPlatform.web,
              ),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
        await authCubit.close();
      });
    }
  });
}
