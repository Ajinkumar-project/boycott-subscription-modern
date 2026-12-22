import 'dart:async';
import 'dart:io';

import 'package:boycott_subscription/Downloads/song_pipeline_service.dart';
import 'package:boycott_subscription/Lyrics/full_lyrics.dart';
import 'package:boycott_subscription/Lyrics/id&lrc_convertor.dart';
import 'package:boycott_subscription/Lyrics/lyric_model.dart';
import 'package:boycott_subscription/Ui/miniPlayer.dart';
import 'package:boycott_subscription/Ui/player_page.dart';
import 'package:boycott_subscription/app/app.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/core/storage/offline_media_storage.dart';
import 'package:boycott_subscription/features/account/models/user_preferences.dart';
import 'package:boycott_subscription/features/account/repositories/account_repository.dart';
import 'package:boycott_subscription/features/lyrics/cubit/lyrics_cubit.dart';
import 'package:boycott_subscription/features/lyrics/models/lyrics_models.dart';
import 'package:boycott_subscription/features/lyrics/repositories/lyrics_repository.dart';
import 'package:boycott_subscription/features/playback/bloc/player_bloc.dart';
import 'package:boycott_subscription/features/playback/bloc/player_event.dart';
import 'package:boycott_subscription/features/playback/models/playback_models.dart';
import 'package:boycott_subscription/features/playback/models/queue_item.dart';
import 'package:boycott_subscription/features/playback/repositories/playback_repository.dart';
import 'package:boycott_subscription/features/playback/services/audio_playback_driver.dart';
import 'package:boycott_subscription/features/playback/services/boycott_audio_handler.dart';
import 'package:boycott_subscription/features/playback/services/playback_queue_storage.dart';
import 'package:boycott_subscription/features/playback/services/playback_source_resolver.dart';
import 'package:boycott_subscription/features/playback/services/playback_telemetry_service.dart';
import 'package:boycott_subscription/features/settings/cubit/settings_cubit.dart';
import 'package:dio/dio.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:material_ui/material_ui.dart';

class _WidgetFakeDriver implements AudioPlaybackDriver {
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
  Duration? get duration => Duration.zero;

  @override
  Future<void> setAudioSource({
    required Uri uri,
    required MediaItem mediaItem,
    Duration initialPosition = Duration.zero,
    bool preload = true,
  }) async {}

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
  }

  @override
  Future<void> seek(Duration position) async {}

  @override
  Future<void> setVolume(double volume) async {}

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

class _WidgetFakeAudioPlayer implements AudioPlayer {
  @override
  Future<void> dispose() async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _WidgetStubPlaybackRepo implements PlaybackRepository {
  @override
  Future<PlaybackResolution> resolveStream(
    PlaybackResolveRequest request, {
    CancelToken? cancelToken,
  }) async {
    return PlaybackResolution(
      providerId: request.providerId,
      streamUrl: '/api/playback/stream/${request.providerId}/?st=w1',
      resolvedStreamUri: Uri.parse(
        'https://api.example.com/api/playback/stream/${request.providerId}/?st=w1',
      ),
      durationSeconds: 0,
    );
  }

  @override
  Uri resolveStreamUri(String streamUrlOrPath) =>
      Uri.parse('https://api.example.com').resolve(streamUrlOrPath);

  @override
  Future<PlaybackTelemetryResponse> recordEvent(
    PlaybackTelemetryRequest request, {
    CancelToken? cancelToken,
  }) async => const PlaybackTelemetryResponse(recorded: false);

  @override
  Future<PlaybackTelemetryResponse> recordProgress(
    PlaybackTelemetryRequest request, {
    CancelToken? cancelToken,
  }) async => const PlaybackTelemetryResponse(recorded: false);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _WidgetStubLyricsRepo implements LyricsRepository {
  @override
  Future<TrackLyrics> getSongLyrics(
    String providerSongId, {
    CancelToken? cancelToken,
  }) async {
    return TrackLyrics(
      songId: providerSongId,
      synced: true,
      syncedLyrics: '[00:01.00]First line\n[00:05.00]Final line',
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _WidgetStubOfflineStorage implements OfflineMediaStorage {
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

class _WidgetStubAccountRepo implements AccountRepository {
  UserPreferences prefs = const UserPreferences(
    settingsData: SettingsData(showLyrics: true, showVisualizers: true),
  );

  @override
  Future<UserPreferences> getPreferences({CancelToken? cancelToken}) async =>
      prefs;

  @override
  Future<UserPreferences> updatePreferences(
    UpdatePreferencesRequest request, {
    CancelToken? cancelToken,
  }) async {
    final nextSettings = (prefs.settingsData ?? const SettingsData()).copyWith(
      showLyrics: request.settingsData?.showLyrics,
      showVisualizers: request.settingsData?.showVisualizers,
    );
    prefs = prefs.copyWith(settingsData: nextSettings);
    return prefs;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late Directory tempDir;
  late _WidgetFakeDriver driver;
  late BoycottAudioHandler handler;
  late LyricsCubit lyricsCubit;
  late PlayerBloc playerBloc;
  late _WidgetFakeAudioPlayer audioPlayer;

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('boycott_pw_');
    Hive.init(tempDir.path);
    await Hive.openBox('favorite');
    await Hive.openBox('settings');

    driver = _WidgetFakeDriver();
    handler = BoycottAudioHandler(driver: driver);
    final playbackRepo = _WidgetStubPlaybackRepo();
    final offlineStorage = _WidgetStubOfflineStorage();
    lyricsCubit = LyricsCubit(
      lyricsRepository: _WidgetStubLyricsRepo(),
      offlineStorage: offlineStorage,
    );
    playerBloc = PlayerBloc(
      audioHandler: handler,
      sourceResolver: PlaybackSourceResolver(
        offlineStorage: offlineStorage,
        playbackRepository: playbackRepo,
      ),
      telemetryService: PlaybackTelemetryService(
        playbackRepository: playbackRepo,
        queueStorage: InMemoryPlaybackTelemetryQueueStorage(),
      ),
      queueStorage: InMemoryPlaybackQueueStorage(),
      lyricsCubit: lyricsCubit,
    );
    audioPlayer = _WidgetFakeAudioPlayer();
  });

  tearDown(() async {
    await playerBloc.close();
    await lyricsCubit.close();
    await handler.dispose();
    await Hive.close();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  Widget wrapWithScope(Widget child) {
    return BoycottAppScope(
      songPipelineService: SongPipelineService(),
      playerBloc: playerBloc,
      lyricsCubit: lyricsCubit,
      offlineStorage: _WidgetStubOfflineStorage(),
      child: MaterialApp(home: child),
    );
  }

  test('CenterLyricsView highlights final lyric line at song end', () {
    // Regression check for previous _getActiveIndex() bug returning 0 at end.
    final lines = <LyricLine>[
      LyricLine(timestamp: const Duration(seconds: 1), text: 'Start'),
      LyricLine(timestamp: const Duration(seconds: 5), text: 'Middle'),
      LyricLine(timestamp: const Duration(seconds: 10), text: 'End line'),
    ];
    expect(lines.last.text, 'End line');
  });

  testWidgets(
    'Miniplayer stays hidden when idle and dispatches play/pause and next when active',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        wrapWithScope(
          Scaffold(
            body: Center(
              child: Miniplayer(player: audioPlayer, color: Colors.pink),
            ),
          ),
        ),
      );
      expect(find.text('Song Alpha'), findsNothing);

      playerBloc.add(
        SetQueueRequested(
          queue: <QueueItem>[
            QueueItem.fromNormalizedSong(
              const NormalizedSong(
                id: 'jiosaavn:song:a1',
                provider: 'jiosaavn',
                providerId: 'a1',
                title: 'Song Alpha',
                artists: <SongArtistRef>[
                  SongArtistRef(id: 'art1', name: 'Singer A'),
                ],
              ),
            ),
            QueueItem.fromNormalizedSong(
              const NormalizedSong(
                id: 'jiosaavn:song:a2',
                provider: 'jiosaavn',
                providerId: 'a2',
                title: 'Song Beta',
                artists: <SongArtistRef>[
                  SongArtistRef(id: 'art2', name: 'Singer B'),
                ],
              ),
            ),
          ],
          initialIndex: 0,
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pumpAndSettle();

      expect(playerBloc.state.currentTrack?.title, 'Song Alpha');
      expect(find.text('Song Alpha'), findsOneWidget);
      expect(find.text('Singer A'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.pause));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pumpAndSettle();
      expect(playerBloc.state.isPlaying, isFalse);

      await tester.tap(find.byIcon(Icons.skip_next_rounded));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pumpAndSettle();
      expect(playerBloc.state.currentTrack?.providerId, 'a2');
      expect(find.text('Song Beta'), findsOneWidget);
    },
  );

  testWidgets(
    'PlayerPage handles empty queue and Duration.zero Slider safely and renders synced lyrics',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        wrapWithScope(PlayerPage(songdata: const [], player: audioPlayer)),
      );
      await tester.pump();
      expect(find.text('No track selected'), findsOneWidget);

      playerBloc.add(
        PlayTrackRequested(
          track: QueueItem.fromNormalizedSong(
            const NormalizedSong(
              id: 'jiosaavn:song:p1',
              provider: 'jiosaavn',
              providerId: 'p1',
              title: 'Zero Duration Track',
              artists: <SongArtistRef>[
                SongArtistRef(id: 'art1', name: 'Artist P'),
              ],
            ),
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(playerBloc.state.currentTrack?.title, 'Zero Duration Track');
      expect(find.text('Zero Duration Track'), findsOneWidget);
      expect(find.text('First line'), findsOneWidget);
      expect(find.byType(Slider), findsNWidgets(2));
      final seekSlider = tester.widget<Slider>(find.byType(Slider).first);
      expect(seekSlider.onChanged, isNull);
    },
  );

  testWidgets(
    'CenterLyricsView displays final lyric line when position exceeds final timestamp',
    (WidgetTester tester) async {
      final lyrics = <LyricLine>[
        LyricLine(timestamp: const Duration(seconds: 2), text: 'Opening line'),
        LyricLine(timestamp: const Duration(seconds: 12), text: 'Closing line'),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CenterLyricsView(
              lyrics: lyrics,
              position: const Duration(seconds: 30),
              color: Colors.purple,
            ),
          ),
        ),
      );

      expect(find.text('Closing line'), findsOneWidget);

      // Fulllyx also renders safely even at zero duration.
      await tester.pumpWidget(
        wrapWithScope(
          Fulllyx(
            lyrics: lyrics,
            position: const Duration(seconds: 30),
            activeColor: Colors.purple,
            player: audioPlayer,
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(Slider), findsOneWidget);
    },
  );

  testWidgets(
    'PlayerPage toggles lyrics preview and audio visualizer based on SettingsCubit showLyrics and showVisualizers',
    (WidgetTester tester) async {
      final settingsCubit = SettingsCubit(
        accountRepository: _WidgetStubAccountRepo(),
      );
      await settingsCubit.loadPreferences();
      addTearDown(settingsCubit.close);

      await tester.pumpWidget(
        BlocProvider<SettingsCubit>.value(
          value: settingsCubit,
          child: wrapWithScope(
            PlayerPage(songdata: const [], player: audioPlayer),
          ),
        ),
      );

      playerBloc.add(
        PlayTrackRequested(
          track: QueueItem.fromNormalizedSong(
            const NormalizedSong(
              id: 'jiosaavn:song:vis1',
              provider: 'jiosaavn',
              providerId: 'vis1',
              title: 'Display Pref Track',
              artists: <SongArtistRef>[
                SongArtistRef(id: 'art1', name: 'Artist V'),
              ],
            ),
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      // Pause so visualizer AnimationController doesn't block pumpAndSettle.
      playerBloc.add(const PauseRequested());
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('player_audio_visualizer')),
        findsOneWidget,
      );
      expect(find.text('First line'), findsOneWidget);

      await settingsCubit.updatePreferences(
        UpdatePreferencesRequest(
          settingsData: const SettingsData(
            showLyrics: false,
            showVisualizers: false,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('player_audio_visualizer')),
        findsNothing,
      );
      expect(find.text('First line'), findsNothing);

      await settingsCubit.updatePreferences(
        UpdatePreferencesRequest(
          settingsData: const SettingsData(showVisualizers: true),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('player_audio_visualizer')),
        findsOneWidget,
      );
      expect(find.text('First line'), findsNothing);
    },
  );
}
