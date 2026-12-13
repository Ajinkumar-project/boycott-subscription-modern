import 'dart:async';
import 'dart:io';

import 'package:boycott_subscription/Downloads/song_pipeline_service.dart';
import 'package:boycott_subscription/Song_Data/playingSong.dart';
import 'package:boycott_subscription/Song_Data/playlist_collection.dart';
import 'package:boycott_subscription/Ui/home.dart';
import 'package:boycott_subscription/Ui/search.dart';
import 'package:boycott_subscription/app/app.dart';
import 'package:boycott_subscription/app/di/injection.dart';
import 'package:boycott_subscription/core/config/app_config.dart';
import 'package:boycott_subscription/core/network/auth_api_service.dart';
import 'package:boycott_subscription/core/network/models/api_response.dart';
import 'package:boycott_subscription/core/network/models/auth_models.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/core/platform/platform_capabilities.dart';
import 'package:boycott_subscription/core/storage/preferences_storage.dart';
import 'package:boycott_subscription/features/account/models/user_preferences.dart';
import 'package:boycott_subscription/features/account/repositories/account_repository.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_cubit.dart';
import 'package:boycott_subscription/features/catalog/models/catalog_models.dart';
import 'package:boycott_subscription/features/catalog/repositories/catalog_repository.dart';
import 'package:boycott_subscription/features/history/models/history_models.dart';
import 'package:boycott_subscription/features/home/cubit/home_cubit.dart';
import 'package:boycott_subscription/features/home/models/home_models.dart';
import 'package:boycott_subscription/features/home/repositories/home_repository.dart';
import 'package:boycott_subscription/features/home/services/home_cache_storage.dart';
import 'package:boycott_subscription/features/playback/bloc/player_bloc.dart';
import 'package:boycott_subscription/features/playback/bloc/player_event.dart';
import 'package:boycott_subscription/features/playback/bloc/player_state.dart'
    as playback;
import 'package:boycott_subscription/features/search/cubit/search_cubit.dart';
import 'package:boycott_subscription/features/search/models/search_models.dart';
import 'package:boycott_subscription/features/search/repositories/search_repository.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:just_audio/just_audio.dart' as ja;
import 'package:material_ui/material_ui.dart';

class _NoopAudioPlayer implements ja.AudioPlayer {
  final StreamController<ja.PlayerState> _state =
      StreamController<ja.PlayerState>.broadcast();
  final StreamController<int?> _index = StreamController<int?>.broadcast();
  final StreamController<Duration> _pos =
      StreamController<Duration>.broadcast();
  final StreamController<Duration?> _dur =
      StreamController<Duration?>.broadcast();
  final StreamController<bool> _playing = StreamController<bool>.broadcast();

  @override
  Stream<ja.PlayerState> get playerStateStream => _state.stream;
  @override
  Stream<int?> get currentIndexStream => _index.stream;
  @override
  Stream<Duration> get positionStream => _pos.stream;
  @override
  Stream<Duration?> get durationStream => _dur.stream;
  @override
  Stream<bool> get playingStream => _playing.stream;
  @override
  bool get playing => false;
  @override
  Future<void> seekToNext() async {}
  @override
  Future<void> dispose() async {
    await _state.close();
    await _index.close();
    await _pos.close();
    await _dur.close();
    await _playing.close();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAuthApiService implements AuthApiService {
  @override
  Future<AuthSessionResponse> login({
    required String email,
    required String password,
    CancelToken? cancelToken,
  }) async {
    return AuthSessionResponse(
      tokens: const AuthTokens(accessToken: 'token', refreshToken: 'refresh'),
      user: UserProfile(id: 1, email: email),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeHomeRepo implements HomeRepository {
  @override
  Future<HomeFeedResponse> getHomeFeed({
    String? language,
    CancelToken? cancelToken,
  }) async {
    return HomeFeedResponse(
      language: 'hindi',
      browse: const BrowseModules(
        topPlaylists: <NormalizedBrowseItem>[
          NormalizedBrowseItem(
            id: 'jiosaavn:playlist:pl1',
            providerId: 'pl1',
            urlToken: 'backend-pl-token',
            type: 'playlist',
            title: 'Backend Playlist',
          ),
        ],
      ),
      personalized: HomePersonalizedShelves(
        recentlyPlayed: <HistoryTrackEntry>[
          HistoryTrackEntry(
            song: const NormalizedSong(
              id: 'jiosaavn:song:rec1',
              providerId: 'rec1',
              title: 'Recent Backend Song',
              artists: <SongArtistRef>[
                SongArtistRef(id: 'a1', name: 'Singer A'),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSearchRepo implements SearchRepository {
  @override
  Future<SearchSuggestions> getSuggestions({
    String query = '',
    CancelToken? cancelToken,
  }) async {
    return const SearchSuggestions(
      songs: <NormalizedBrowseItem>[
        NormalizedBrowseItem(
          id: 'jiosaavn:song:sg1',
          providerId: 'sg1',
          type: 'song',
          title: 'Suggested Track',
          subtitle: 'Artist Sug',
        ),
      ],
    );
  }

  @override
  Future<PaginatedResponse<NormalizedSong>> searchSongs({
    required String query,
    int page = 1,
    int pageSize = 20,
    CancelToken? cancelToken,
  }) async {
    return const PaginatedResponse<NormalizedSong>(
      items: <NormalizedSong>[
        NormalizedSong(
          id: 'jiosaavn:song:res1',
          providerId: 'res1',
          title: 'Backend Search Result',
          artists: <SongArtistRef>[
            SongArtistRef(id: 'a2', name: 'Search Singer'),
          ],
        ),
      ],
      page: 1,
      pageSize: 20,
      total: 1,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeCatalogRepo implements CatalogRepository {
  final List<String> requestedPlaylistTokens = <String>[];

  @override
  Future<NormalizedPlaylist> getProviderPlaylistDetail(
    String providerPlaylistToken, {
    int page = 1,
    int pageSize = 50,
    bool full = false,
    CancelToken? cancelToken,
  }) async {
    requestedPlaylistTokens.add(providerPlaylistToken);
    return const NormalizedPlaylist(
      id: 'jiosaavn:playlist:pl1',
      providerId: 'pl1',
      urlToken: 'backend-pl-token',
      title: 'Backend Playlist',
      songs: <NormalizedSong>[
        NormalizedSong(
          id: 'jiosaavn:song:pt1',
          providerId: 'pt1',
          title: 'Playlist Track One',
          artists: <SongArtistRef>[SongArtistRef(id: 'a3', name: 'Artist 3')],
        ),
      ],
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAccountRepo implements AccountRepository {
  @override
  Future<UserPreferences> getPreferences({CancelToken? cancelToken}) async =>
      const UserPreferences();

  @override
  Future<UserPreferences> updatePreferences(
    UpdatePreferencesRequest request, {
    CancelToken? cancelToken,
  }) async => UserPreferences(recommendationNotes: request.recommendationNotes);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SpyPlayerBloc implements PlayerBloc {
  final List<PlayerEvent> events = <PlayerEvent>[];

  @override
  playback.PlayerState get state => playback.PlayerState.initial();

  @override
  Stream<playback.PlayerState> get stream =>
      const Stream<playback.PlayerState>.empty();

  @override
  void add(PlayerEvent event) {
    events.add(event);
  }

  @override
  Future<void> close() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late Directory tempHiveDir;
  late _NoopAudioPlayer noopPlayer;
  late _SpyPlayerBloc spyPlayerBloc;
  late _FakeCatalogRepo fakeCatalogRepo;

  setUp(() async {
    tempHiveDir = Directory.systemTemp.createTempSync('boycott_w36_');
    Hive.init(tempHiveDir.path);
    await Hive.openBox('favorite');
    final settingsBox = await Hive.openBox('settings');
    noopPlayer = _NoopAudioPlayer();
    spyPlayerBloc = _SpyPlayerBloc();
    fakeCatalogRepo = _FakeCatalogRepo();

    final authCubit = AuthCubit(
      authApiService: _FakeAuthApiService(),
      clearLocalSession: () async {},
    );
    await authCubit.login(email: 'w@example.com', password: 'password123');

    final homeRepo = _FakeHomeRepo();
    final searchRepo = _FakeSearchRepo();

    await configureDependencies(
      config: AppConfig.validated(environmentRaw: 'development'),
      capabilities: PlatformCapabilities.forPlatform(AppTargetPlatform.linux),
      preferencesStorage: HivePreferencesStorage(settingsBox),
      homeCacheStorage: InMemoryHomeCacheStorage(),
      authCubit: authCubit,
      homeRepository: homeRepo,
      searchRepository: searchRepo,
      catalogRepository: fakeCatalogRepo,
      accountRepository: _FakeAccountRepo(),
      playerBloc: spyPlayerBloc,
      homeCubit: HomeCubit(
        homeRepository: homeRepo,
        cacheStorage: InMemoryHomeCacheStorage(),
        authCubit: authCubit,
        playerBloc: spyPlayerBloc,
      ),
      searchCubit: SearchCubit(
        searchRepository: searchRepo,
        debounceDuration: const Duration(milliseconds: 20),
        playerBloc: spyPlayerBloc,
      ),
      audioPlayer: noopPlayer,
      songPipelineService: SongPipelineService(),
    );
  });

  tearDown(() async {
    nowplayingdata = [];
    favoriteSongs = [];
    playlistcollection = [];
    await sl.reset();
    await noopPlayer.dispose();
    await Hive.close();
    if (tempHiveDir.existsSync()) {
      tempHiveDir.deleteSync(recursive: true);
    }
  });

  testWidgets(
    'Home renders backend shelves and navigates to SongListView using ProviderPlaylistDetailCubit',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        BoycottAppScope(
          songPipelineService: sl<SongPipelineService>(),
          child: MaterialApp(home: Home(player: sl<ja.AudioPlayer>())),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Recently Played'), findsOneWidget);
      expect(find.text('Recent Backend Song'), findsOneWidget);
      expect(find.text('Discover Playlists'), findsOneWidget);
      expect(find.text('Backend Playlist'), findsOneWidget);

      await tester.ensureVisible(find.text('Backend Playlist'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Backend Playlist'));
      await tester.pumpAndSettle();

      expect(fakeCatalogRepo.requestedPlaylistTokens, <String>[
        'backend-pl-token',
      ]);
      expect(find.text('Playlist Track One'), findsOneWidget);
    },
  );

  testWidgets(
    'SearchDelegate uses SearchCubit suggestions/results and plays via PlayerBloc without direct JioSaavn calls',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        BoycottAppScope(
          songPipelineService: sl<SongPipelineService>(),
          child: MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () {
                      showSearch(
                        context: context,
                        delegate: Search(
                          player: sl<ja.AudioPlayer>(),
                          colors: Colors.white,
                          color: Colors.pinkAccent,
                        ),
                      );
                    },
                    child: const Text('Open Search'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Search'));
      await tester.pumpAndSettle();

      expect(find.text('Type to search'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'arijit');
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpAndSettle();

      expect(find.text('Suggested Track'), findsOneWidget);

      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();

      expect(find.text('Backend Search Result'), findsOneWidget);

      await tester.tap(find.text('Backend Search Result'));
      await tester.pump(const Duration(milliseconds: 50));

      expect(spyPlayerBloc.events.whereType<SetQueueRequested>(), isNotEmpty);
      final event = spyPlayerBloc.events.whereType<SetQueueRequested>().last;
      expect(event.queue.single.providerId, 'res1');
      expect(event.sourceContext, 'search');
    },
  );
}
