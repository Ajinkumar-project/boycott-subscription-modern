import 'dart:async';
import 'dart:io';

import 'package:boycott_subscription/Bloc/bloc_model.dart';
import 'package:boycott_subscription/Downloads/song_pipeline_service.dart';
import 'package:boycott_subscription/Lyrics/full_lyrics.dart';
import 'package:boycott_subscription/Lyrics/id&lrc_convertor.dart';
import 'package:boycott_subscription/Ui/miniPlayer.dart';
import 'package:boycott_subscription/Ui/player_page.dart';
import 'package:boycott_subscription/Ui/search.dart';
import 'package:boycott_subscription/Ui/settings_page.dart';
import 'package:boycott_subscription/app/app.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/core/platform/platform_capabilities.dart';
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

class _FakeAudioPlayer implements AudioPlayer {
  @override
  bool get playing => false;
  @override
  Future<void> dispose() async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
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
  Duration get position => const Duration(seconds: 42);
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
    _pos.add(const Duration(seconds: 42));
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
    final path = '/api/playback/stream/${request.providerId}/?st=w1';
    return PlaybackResolution(
      provider: 'jiosaavn',
      providerId: request.providerId,
      streamUrl: path,
      resolvedStreamUri: resolveStreamUri(path),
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
  }) async => const PlaybackTelemetryResponse(recorded: false);

  @override
  Future<PlaybackTelemetryResponse> recordProgress(
    PlaybackTelemetryRequest request, {
    CancelToken? cancelToken,
  }) async => const PlaybackTelemetryResponse(recorded: false);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubLyricsRepository implements LyricsRepository {
  @override
  Future<TrackLyrics> getSongLyrics(
    String providerSongId, {
    CancelToken? cancelToken,
  }) async {
    return TrackLyrics(
      songId: providerSongId,
      synced: true,
      syncedLyrics: '[00:05.00]First line',
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubAccountRepository implements AccountRepository {
  UserPreferences _prefs = const UserPreferences(
    settingsData: SettingsData(defaultVolume: 0.75, discoveryBalance: 50),
  );

  @override
  Future<UserPreferences> getPreferences({CancelToken? cancelToken}) async =>
      _prefs;

  @override
  Future<UserPreferences> updatePreferences(
    UpdatePreferencesRequest request, {
    CancelToken? cancelToken,
  }) async {
    final nextSettings = (_prefs.settingsData ?? const SettingsData()).copyWith(
      defaultVolume: request.settingsData?.defaultVolume,
      discoveryBalance: request.settingsData?.discoveryBalance,
    );
    _prefs = _prefs.copyWith(settingsData: nextSettings);
    return _prefs;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

QueueItem _sampleTrack() {
  return QueueItem.fromNormalizedSong(
    const NormalizedSong(
      id: 'jiosaavn:song:acc-1',
      provider: 'jiosaavn',
      providerId: 'acc-1',
      title: 'Accessible Song',
      artists: <SongArtistRef>[
        SongArtistRef(id: 'art-1', name: 'Accessible Artist'),
      ],
      durationSeconds: 180,
    ),
  );
}

void main() {
  late Directory tempDir;
  late _FakeDriver driver;
  late BoycottAudioHandler handler;
  late LyricsCubit lyricsCubit;
  late PlayerBloc playerBloc;
  late _FakeAudioPlayer fakePlayer;
  late _StubOfflineStorage offlineStorage;

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('boycott_a11y_');
    Hive.init(tempDir.path);
    await Hive.openBox('favorite');
    await Hive.openBox('settings');

    driver = _FakeDriver();
    handler = BoycottAudioHandler(driver: driver);
    fakePlayer = _FakeAudioPlayer();
    offlineStorage = _StubOfflineStorage();
    final repo = _StubPlaybackRepository();
    lyricsCubit = LyricsCubit(
      lyricsRepository: _StubLyricsRepository(),
      offlineStorage: offlineStorage,
    );
    playerBloc = PlayerBloc(
      audioHandler: handler,
      sourceResolver: PlaybackSourceResolver(
        offlineStorage: offlineStorage,
        playbackRepository: repo,
      ),
      telemetryService: PlaybackTelemetryService(
        playbackRepository: repo,
        queueStorage: InMemoryPlaybackTelemetryQueueStorage(),
      ),
      queueStorage: InMemoryPlaybackQueueStorage(),
      lyricsCubit: lyricsCubit,
    );
    playerBloc.add(PlayTrackRequested(track: _sampleTrack()));
    await Future<void>.delayed(const Duration(milliseconds: 20));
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
      offlineStorage: offlineStorage,
      child: MaterialApp(home: child),
    );
  }

  testWidgets(
    'PlayerPage exposes transport, slider, download, and favorite semantics',
    (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        wrapWithScope(PlayerPage(songdata: const [], player: fakePlayer)),
      );
      await tester.pump();

      expect(find.byTooltip('Previous'), findsOneWidget);
      expect(find.byTooltip('Next'), findsOneWidget);
      expect(find.byTooltip('Pause'), findsOneWidget);
      expect(find.byTooltip('Add to Favorites'), findsOneWidget);
      expect(find.byTooltip('Download Offline'), findsOneWidget);
      expect(find.bySemanticsLabel('Seek position'), findsOneWidget);
      expect(find.bySemanticsLabel('Volume'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('Open full lyrics')), findsOneWidget);

      final sliders = tester.widgetList<Slider>(find.byType(Slider)).toList();
      expect(sliders.length, greaterThanOrEqualTo(2));
      expect(sliders[0].semanticFormatterCallback?.call(65), '01:05');
      expect(sliders[1].semanticFormatterCallback?.call(0.6), '60%');

      semantics.dispose();
    },
  );

  testWidgets(
    'Miniplayer exposes open-player, play/pause, and next semantics',
    (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        wrapWithScope(
          Scaffold(
            body: Miniplayer(player: fakePlayer, color: Colors.purple),
          ),
        ),
      );
      await tester.pump();

      expect(
        find.bySemanticsLabel(
          'Open player for Accessible Song by Accessible Artist',
        ),
        findsOneWidget,
      );
      expect(find.byTooltip('Pause'), findsOneWidget);
      expect(find.byTooltip('Next'), findsOneWidget);

      semantics.dispose();
    },
  );

  testWidgets('Fulllyx exposes back, seek slider, and playback tooltips', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      wrapWithScope(
        Fulllyx(
          lyrics: [
            LyricLine(
              timestamp: const Duration(seconds: 5),
              text: 'First line',
            ),
          ],
          position: const Duration(seconds: 5),
          activeColor: Colors.purple,
          player: fakePlayer,
        ),
      ),
    );
    await tester.pump();

    expect(find.byTooltip('Back'), findsOneWidget);
    expect(find.byTooltip('Previous'), findsOneWidget);
    expect(find.byTooltip('Pause'), findsOneWidget);
    expect(find.byTooltip('Next'), findsOneWidget);
    expect(find.bySemanticsLabel('Seek position'), findsOneWidget);

    semantics.dispose();
  });

  testWidgets('Search delegate actions expose clear and back tooltips', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () {
                showSearch(
                  context: context,
                  delegate: Search(
                    player: fakePlayer,
                    colors: Colors.white,
                    color: Colors.purple,
                  ),
                );
              },
              child: const Text('Open Search'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open Search'));
    await tester.pumpAndSettle();

    expect(find.byTooltip('Back'), findsOneWidget);
    expect(find.byTooltip('Clear search'), findsOneWidget);
  });

  testWidgets('SettingsPage exposes back tooltip and slider semantics', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final settingsCubit = SettingsCubit(
      accountRepository: _StubAccountRepository(),
      capabilities: PlatformCapabilities.forPlatform(AppTargetPlatform.android),
    );
    await settingsCubit.loadPreferences();

    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider<Apptheam>(create: (_) => Apptheam()),
          BlocProvider<ActiveColor>(create: (_) => ActiveColor()),
          BlocProvider<SettingsCubit>.value(value: settingsCubit),
        ],
        child: MaterialApp(
          home: SettingsPage(
            player: fakePlayer,
            settingsCubit: settingsCubit,
            capabilities: PlatformCapabilities.forPlatform(
              AppTargetPlatform.android,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byTooltip('Back'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Discovery Balance'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Discovery Balance'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -150));
    await tester.pumpAndSettle();
    final discoverySliderNode = tester.getSemantics(find.byType(Slider).first);
    expect(discoverySliderNode.label, contains('Discovery balance'));

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey<String>('settings_default_volume_slider')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    final volumeSliderFinder = find.byKey(
      const ValueKey<String>('settings_default_volume_slider'),
    );
    expect(
      tester.getSemantics(volumeSliderFinder).label,
      contains('Default volume'),
    );

    final volumeSlider = tester.widget<Slider>(volumeSliderFinder);
    expect(volumeSlider.semanticFormatterCallback?.call(0.75), '75%');

    await settingsCubit.close();
    semantics.dispose();
  });
}
