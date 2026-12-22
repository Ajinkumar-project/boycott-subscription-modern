import 'dart:async';
import 'dart:io';

import 'package:boycott_subscription/Downloads/song_pipeline_service.dart';
import 'package:boycott_subscription/Ui/analytics_page.dart';
import 'package:boycott_subscription/Ui/home.dart';
import 'package:boycott_subscription/Ui/player_page.dart';
import 'package:boycott_subscription/Ui/recommendations_page.dart';
import 'package:boycott_subscription/app/app.dart';
import 'package:boycott_subscription/core/network/models/auth_models.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/core/storage/offline_media_storage.dart';
import 'package:boycott_subscription/features/account/models/user_preferences.dart';
import 'package:boycott_subscription/features/account/repositories/account_repository.dart';
import 'package:boycott_subscription/features/analytics/cubit/analytics_cubit.dart';
import 'package:boycott_subscription/features/analytics/models/analytics_models.dart';
import 'package:boycott_subscription/features/analytics/repositories/analytics_repository.dart';
import 'package:boycott_subscription/features/analytics/services/analytics_cache_storage.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_cubit.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_state.dart';
import 'package:boycott_subscription/features/home/cubit/home_cubit.dart';
import 'package:boycott_subscription/features/home/models/home_models.dart';
import 'package:boycott_subscription/features/home/repositories/home_repository.dart';
import 'package:boycott_subscription/features/home/services/home_cache_storage.dart';
import 'package:boycott_subscription/features/playback/bloc/player_bloc.dart';
import 'package:boycott_subscription/features/playback/bloc/player_event.dart';
import 'package:boycott_subscription/features/playback/cubit/smart_queue_cubit.dart';
import 'package:boycott_subscription/features/playback/models/playback_models.dart';
import 'package:boycott_subscription/features/playback/models/queue_item.dart';
import 'package:boycott_subscription/features/playback/repositories/playback_repository.dart';
import 'package:boycott_subscription/features/playback/services/audio_playback_driver.dart';
import 'package:boycott_subscription/features/playback/services/boycott_audio_handler.dart';
import 'package:boycott_subscription/features/playback/services/playback_queue_storage.dart';
import 'package:boycott_subscription/features/playback/services/playback_source_resolver.dart';
import 'package:boycott_subscription/features/playback/services/playback_telemetry_service.dart';
import 'package:boycott_subscription/features/recommendations/cubit/recommendations_cubit.dart';
import 'package:boycott_subscription/features/recommendations/models/recommendation_models.dart';
import 'package:boycott_subscription/features/recommendations/repositories/recommendations_repository.dart';
import 'package:boycott_subscription/features/recommendations/services/recommendations_cache_storage.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:material_ui/material_ui.dart';

class _FakeAudioPlayer implements AudioPlayer {
  @override
  Future<void> dispose() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubDriver implements AudioPlaybackDriver {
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

  bool _playing = false;

  @override
  bool get playing => _playing;

  @override
  Duration get position => Duration.zero;

  @override
  Duration? get duration => const Duration(seconds: 180);

  @override
  Future<void> setVolume(double volume) async {}

  @override
  Future<void> setSkipSilence(bool enabled) async {}

  @override
  Future<void> setEqualizerPreset(String preset, {List<num>? bands}) async {}

  @override
  Future<void> setAudioSource({
    required Uri uri,
    required MediaItem mediaItem,
    Duration initialPosition = Duration.zero,
    bool preload = true,
  }) async {
    _dur.add(duration);
    _snap.add(
      DriverPlaybackSnapshot(
        processingState: DriverProcessingState.ready,
        playing: _playing,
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
  Future<void> seek(Duration position) async {}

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
  Future<void> dispose() async {
    await _snap.close();
    await _pos.close();
    await _dur.close();
    await _buf.close();
    await _vol.close();
    await _err.close();
  }
}

class _StubPlaybackRepo extends Fake implements PlaybackRepository {
  @override
  Future<PlaybackResolution> resolveStream(
    PlaybackResolveRequest request, {
    CancelToken? cancelToken,
  }) async => PlaybackResolution(
    providerId: request.providerId,
    streamUrl: 'https://stream.example.com/${request.providerId}.mp3?st=t',
    resolvedStreamUri: Uri.parse(
      'https://stream.example.com/${request.providerId}.mp3?st=t',
    ),
    selectedQuality: '160',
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
  Future<OfflineTrackRecord?> getTrack(String providerId) async => null;

  @override
  Future<String?> resolveAudioLocation(String providerId) async => null;

  @override
  Future<String?> resolveAudioLocationByTitle(String title) async => null;
}

class _NoopQueueStorage implements PlaybackQueueStorage {
  @override
  Future<PlaybackQueueSnapshot?> loadSnapshot() async => null;

  @override
  Future<void> saveSnapshot(PlaybackQueueSnapshot snapshot) async {}

  @override
  Future<void> clear() async {}
}

class _FakeAuthCubit extends Fake implements AuthCubit {
  final StreamController<AuthState> _controller =
      StreamController<AuthState>.broadcast();

  @override
  AuthState get state => const AuthAuthenticated(
    user: UserProfile(id: 1, email: 'tester@example.com'),
  );

  @override
  Stream<AuthState> get stream => _controller.stream;

  @override
  Future<void> close() async => _controller.close();
}

class _StubHomeRepo implements HomeRepository {
  @override
  Future<HomeFeedResponse> getHomeFeed({
    String? language,
    CancelToken? cancelToken,
  }) async => HomeFeedResponse(
    supportedLanguages: const <SupportedLanguage>[
      SupportedLanguage(code: 'hindi', label: 'Hindi'),
      SupportedLanguage(code: 'english', label: 'English'),
    ],
    personalized: HomePersonalizedShelves(
      recommendedForYou: <RecommendedTrack>[
        RecommendedTrack(
          song: _song('r1', 'Home Rec Track', 'Artist H'),
          reason: 'Trending in Hindi',
        ),
      ],
    ),
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubRecommendationsRepo implements RecommendationsRepository {
  List<String> dismissed = <String>[];
  List<String> moreLike = <String>[];

  @override
  Future<RecommendationsResponse> getRecommendations({
    String? language,
    CancelToken? cancelToken,
  }) async => RecommendationsResponse(
    label: 'Recommended For You',
    results: <RecommendedTrack>[
      RecommendedTrack(
        song: _song('r1', 'Discovery Song', 'Artist One'),
        reason: 'Matches your taste',
      ),
    ],
  );

  @override
  Future<RecommendationMixesResponse> getMixes({
    CancelToken? cancelToken,
  }) async => RecommendationMixesResponse(
    mixes: <CuratedMix>[
      CuratedMix(
        id: 'daily_discovery',
        title: 'Daily Discovery Mix',
        subtitle: 'Refreshed every morning',
        songs: <NormalizedSong>[_song('m1', 'Mix Track One', 'Artist Mix')],
      ),
    ],
  );

  @override
  Future<RecommendationFeedbackSummary> getFeedback({
    CancelToken? cancelToken,
  }) async => RecommendationFeedbackSummary(
    dismissedIds: dismissed,
    moreLikeIds: moreLike,
  );

  @override
  Future<RecommendationFeedbackSummary> submitFeedback(
    RecommendationFeedbackRequest request, {
    CancelToken? cancelToken,
  }) async {
    if (request.feedbackType == RecommendationFeedbackType.dismiss) {
      dismissed = <String>[request.providerId];
    } else if (request.feedbackType == RecommendationFeedbackType.moreLike) {
      moreLike = <String>[request.providerId];
    }
    return RecommendationFeedbackSummary(
      dismissedIds: dismissed,
      moreLikeIds: moreLike,
      items: <RecommendationFeedbackItem>[
        RecommendationFeedbackItem(
          providerId: request.providerId,
          feedbackType: request.feedbackType,
          title: request.song?.title,
        ),
      ],
    );
  }

  @override
  Future<RecommendationFeedbackSummary> deleteFeedback(
    String providerId, {
    CancelToken? cancelToken,
  }) async {
    dismissed = <String>[];
    moreLike = <String>[];
    return const RecommendationFeedbackSummary(deleted: true);
  }

  @override
  Future<SimilarTracksResponse> getSimilarTracks(
    String providerSongId, {
    SimilarTracksQuery query = const SimilarTracksQuery(),
    CancelToken? cancelToken,
  }) async => SimilarTracksResponse(
    seedSong: _song(providerSongId, 'Seed Song', 'Seed Artist'),
    results: <NormalizedSong>[
      _song('sim_next', 'Similar Vibe Track', 'Artist Sim'),
    ],
    reasons: const <String, String>{'sim_next': 'Shared mood & tempo'},
  );
}

class _StubAnalyticsRepo implements AnalyticsRepository {
  int calls = 0;

  @override
  Future<AnalyticsSummary> getSummary({CancelToken? cancelToken}) async {
    calls++;
    return const AnalyticsSummary(
      qualifiedPlays: 28,
      listeningMinutes: 94.0,
      favoritesCount: 9,
      savedAlbumsCount: 3,
      followedArtistsCount: 5,
      topLanguages: <LanguagePlayStat>[
        LanguagePlayStat(language: 'hindi', plays: 18),
      ],
      topArtists: <ArtistPlayStat>[
        ArtistPlayStat(name: 'Artist Top', plays: 12),
      ],
    );
  }
}

class _StubAccountRepo implements AccountRepository {
  @override
  Future<UserPreferences> getPreferences({CancelToken? cancelToken}) async =>
      const UserPreferences(
        settingsData: SettingsData(
          smartQueueEnabled: true,
          discoveryBalance: 50,
        ),
      );

  @override
  Future<UserPreferences> updatePreferences(
    UpdatePreferencesRequest request, {
    CancelToken? cancelToken,
  }) async => UserPreferences(settingsData: request.settingsData);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

NormalizedSong _song(String id, String title, String artist) => NormalizedSong(
  id: 'jiosaavn:song:$id',
  provider: 'jiosaavn',
  providerId: id,
  title: title,
  artists: <SongArtistRef>[SongArtistRef(id: 'art-$id', name: artist)],
  durationSeconds: 180,
);

void main() {
  late Directory tempHiveDir;
  late _FakeAudioPlayer fakeAudioPlayer;
  late _StubDriver driver;
  late PlayerBloc playerBloc;
  late _FakeAuthCubit authCubit;
  late _StubRecommendationsRepo recRepo;
  late _StubAnalyticsRepo analyticsRepo;
  late HomeCubit homeCubit;
  late RecommendationsCubit recCubit;
  late SmartQueueCubit smartQueueCubit;
  late AnalyticsCubit analyticsCubit;

  setUp(() async {
    tempHiveDir = Directory.systemTemp.createTempSync('boycott_p38_widgets_');
    Hive.init(tempHiveDir.path);
    await Hive.openBox('favorite');
    await Hive.openBox('settings');

    fakeAudioPlayer = _FakeAudioPlayer();
    driver = _StubDriver();
    playerBloc = PlayerBloc(
      audioHandler: BoycottAudioHandler(driver: driver),
      sourceResolver: PlaybackSourceResolver(
        offlineStorage: _NoopOfflineStorage(),
        playbackRepository: _StubPlaybackRepo(),
      ),
      telemetryService: PlaybackTelemetryService(
        playbackRepository: _StubPlaybackRepo(),
        queueStorage: InMemoryPlaybackTelemetryQueueStorage(),
      ),
      queueStorage: _NoopQueueStorage(),
    );
    authCubit = _FakeAuthCubit();
    recRepo = _StubRecommendationsRepo();
    analyticsRepo = _StubAnalyticsRepo();
    homeCubit = HomeCubit(
      homeRepository: _StubHomeRepo(),
      cacheStorage: InMemoryHomeCacheStorage(),
      authCubit: authCubit,
      playerBloc: playerBloc,
    );
    recCubit = RecommendationsCubit(
      recommendationsRepository: recRepo,
      cacheStorage: InMemoryRecommendationsCacheStorage(),
      authCubit: authCubit,
      playerBloc: playerBloc,
    );
    smartQueueCubit = SmartQueueCubit(
      recommendationsRepository: recRepo,
      playerBloc: playerBloc,
      accountRepository: _StubAccountRepo(),
      recommendationsCubit: recCubit,
      authCubit: authCubit,
      autoTriggerOnQueueTail: false,
    );
    analyticsCubit = AnalyticsCubit(
      analyticsRepository: analyticsRepo,
      cacheStorage: InMemoryAnalyticsCacheStorage(),
      authCubit: authCubit,
    );
  });

  tearDown(() async {
    await smartQueueCubit.close();
    await analyticsCubit.close();
    await recCubit.close();
    await homeCubit.close();
    await playerBloc.close();
    await authCubit.close();
    await driver.dispose();
    await fakeAudioPlayer.dispose();
    await Hive.close();
    if (tempHiveDir.existsSync()) {
      tempHiveDir.deleteSync(recursive: true);
    }
  });

  Widget wrapScope(Widget home) {
    return BoycottAppScope(
      songPipelineService: SongPipelineService(),
      authCubit: authCubit,
      playerBloc: playerBloc,
      homeCubit: homeCubit,
      recommendationsCubit: recCubit,
      smartQueueCubit: smartQueueCubit,
      analyticsCubit: analyticsCubit,
      child: MaterialApp(home: home),
    );
  }

  testWidgets(
    'RecommendationsPage displays mixes, tracks, dismiss + undo feedback',
    (tester) async {
      await tester.pumpWidget(
        wrapScope(
          RecommendationsPage(
            player: fakeAudioPlayer,
            recommendationsCubit: recCubit,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Daily Discovery Mix'), findsOneWidget);
      expect(find.text('Discovery Song'), findsOneWidget);
      expect(find.text('Matches your taste'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.more_vert).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dismiss'));
      await tester.pumpAndSettle();

      expect(find.text('Track dismissed'), findsOneWidget);
      expect(find.text('Matches your taste'), findsNothing);
      expect(find.text('Recommendation Feedback'), findsOneWidget);
      expect(find.text('Dismissed'), findsOneWidget);

      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(find.text('Matches your taste'), findsOneWidget);
      expect(find.text('Discovery Song'), findsOneWidget);
    },
  );

  testWidgets(
    'AnalyticsPage renders metrics, top languages, top artists, and refreshes',
    (tester) async {
      await tester.pumpWidget(
        wrapScope(
          AnalyticsPage(
            player: fakeAudioPlayer,
            analyticsCubit: analyticsCubit,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Qualified Plays'), findsOneWidget);
      expect(find.text('28'), findsOneWidget);
      expect(find.text('94'), findsOneWidget);
      expect(find.text('Top Languages'), findsOneWidget);
      expect(find.text('hindi'), findsOneWidget);
      expect(find.text('Top Artists'), findsOneWidget);
      expect(find.text('Artist Top'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.refresh));
      await tester.pumpAndSettle();
      expect(analyticsRepo.calls, 2);
    },
  );

  testWidgets(
    'PlayerPage opens SmartQueueSheet, fills Smart Queue, and renders similar songs',
    (tester) async {
      playerBloc.add(
        PlayTrackRequested(
          track: QueueItem.fromNormalizedSong(
            _song('cur1', 'Active Song', 'Active Artist'),
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpWidget(
        wrapScope(PlayerPage(songdata: const [], player: fakeAudioPlayer)),
      );
      // Bounded pump because _PlaybackVisualizerBars animates continuously
      // while playback status is playing.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.byIcon(Icons.queue_music));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('Queue & Smart Queue'), findsOneWidget);
      expect(find.text('Similar to Active Song'), findsOneWidget);
      expect(find.text('Similar Vibe Track'), findsOneWidget);

      await tester.tap(find.text('Fill Queue'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(
        playerBloc.state.queue.map((q) => q.providerId),
        containsAll(['cur1', 'sim_next']),
      );
    },
  );

  testWidgets(
    'Home Drawer exposes Recommendations & Mixes and Listening Stats links',
    (tester) async {
      await tester.pumpWidget(wrapScope(Home(player: fakeAudioPlayer)));
      await tester.pumpAndSettle();

      expect(find.text('Curated Mixes'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.menu_rounded));
      await tester.pumpAndSettle();

      expect(find.text('Recommendations & Mixes'), findsOneWidget);
      expect(find.text('Listening Stats'), findsOneWidget);
    },
  );
}
