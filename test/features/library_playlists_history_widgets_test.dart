import 'dart:async';
import 'dart:io';

import 'package:boycott_subscription/Downloads/song_pipeline_service.dart';
import 'package:boycott_subscription/Song_Data/playingSong.dart';
import 'package:boycott_subscription/Ui/history_page.dart';
import 'package:boycott_subscription/Ui/home.dart';
import 'package:boycott_subscription/Ui/library_page.dart';
import 'package:boycott_subscription/Ui/player_page.dart';
import 'package:boycott_subscription/Ui/playlists_page.dart';
import 'package:boycott_subscription/Ui/song_list.dart';
import 'package:boycott_subscription/Ui/user_playlist_detail_page.dart';
import 'package:boycott_subscription/app/app.dart';
import 'package:boycott_subscription/app/di/injection.dart';
import 'package:boycott_subscription/core/config/app_config.dart';
import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/network/auth_api_service.dart';
import 'package:boycott_subscription/core/network/models/auth_models.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/core/platform/platform_capabilities.dart';
import 'package:boycott_subscription/core/storage/offline_media_storage.dart';
import 'package:boycott_subscription/core/storage/preferences_storage.dart';
import 'package:boycott_subscription/features/account/models/user_preferences.dart';
import 'package:boycott_subscription/features/account/repositories/account_repository.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_cubit.dart';
import 'package:boycott_subscription/features/downloads/models/download_models.dart';
import 'package:boycott_subscription/features/history/models/history_models.dart';
import 'package:boycott_subscription/features/history/repositories/history_repository.dart';
import 'package:boycott_subscription/features/history/services/history_cache_storage.dart';
import 'package:boycott_subscription/features/home/models/home_models.dart';
import 'package:boycott_subscription/features/home/repositories/home_repository.dart';
import 'package:boycott_subscription/features/home/services/home_cache_storage.dart';
import 'package:boycott_subscription/features/library/cubit/library_cubit.dart';
import 'package:boycott_subscription/features/library/models/library_models.dart';
import 'package:boycott_subscription/features/library/repositories/library_repository.dart';
import 'package:boycott_subscription/features/library/services/library_cache_storage.dart';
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
import 'package:boycott_subscription/features/playlists/cubit/playlists_cubit.dart';
import 'package:boycott_subscription/features/playlists/models/playlist_models.dart';
import 'package:boycott_subscription/features/playlists/repositories/playlists_repository.dart';
import 'package:boycott_subscription/features/playlists/services/playlists_cache_storage.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:just_audio/just_audio.dart' as ja;
import 'package:just_audio_background/just_audio_background.dart';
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

class _FakeAuthApi implements AuthApiService {
  @override
  Future<AuthSessionResponse> login({
    required String email,
    required String password,
    CancelToken? cancelToken,
  }) async {
    return AuthSessionResponse(
      tokens: const AuthTokens(accessToken: 'tok', refreshToken: 'ref'),
      user: UserProfile(id: 9, email: email),
    );
  }

  @override
  Future<void> logout({CancelToken? cancelToken}) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubHomeRepo implements HomeRepository {
  @override
  Future<HomeFeedResponse> getHomeFeed({
    String? language,
    CancelToken? cancelToken,
  }) async {
    return const HomeFeedResponse(
      personalized: HomePersonalizedShelves(
        userPlaylists: <UserPlaylist>[
          UserPlaylist(id: 50, title: 'Home User Mix', trackCount: 1),
        ],
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeLibraryRepo implements LibraryRepository {
  final List<LibraryFavoriteItem> favorites = <LibraryFavoriteItem>[
    const LibraryFavoriteItem(
      id: 1,
      song: NormalizedSong(
        id: 'jiosaavn:song:fav1',
        provider: 'jiosaavn',
        providerId: 'fav1',
        title: 'Liked Melody',
        artists: <SongArtistRef>[SongArtistRef(id: 'ar1', name: 'Artist One')],
      ),
    ),
  ];

  final List<LibraryAlbumItem> albums = <LibraryAlbumItem>[
    const LibraryAlbumItem(
      id: 11,
      album: NormalizedAlbum(
        id: 'jiosaavn:album:alb1',
        provider: 'jiosaavn',
        providerId: 'alb1',
        title: 'Midnight Album',
        subtitle: 'Artist One',
      ),
    ),
  ];
  final List<LibraryArtistItem> artists = <LibraryArtistItem>[
    const LibraryArtistItem(
      id: 21,
      artist: NormalizedArtist(
        id: 'jiosaavn:artist:art1',
        provider: 'jiosaavn',
        providerId: 'art1',
        name: 'Featured Singer',
        followerCount: 1200,
      ),
    ),
  ];
  final List<LibraryProviderPlaylistItem> providerPlaylists =
      <LibraryProviderPlaylistItem>[
        const LibraryProviderPlaylistItem(
          id: 31,
          playlist: NormalizedPlaylist(
            id: 'jiosaavn:playlist:pp1',
            provider: 'jiosaavn',
            providerId: 'pp1',
            urlToken: 'chill-waves',
            title: 'Chill Waves',
            trackCount: 12,
          ),
        ),
      ];

  @override
  Future<LibraryOverviewResponse> getLibraryOverview({
    CancelToken? cancelToken,
  }) async {
    return LibraryOverviewResponse(
      favorites: favorites,
      albums: albums,
      artists: artists,
      providerPlaylists: providerPlaylists,
    );
  }

  @override
  Future<SaveLibraryItemResult<LibraryFavoriteItem>> saveFavorite(
    SaveFavoriteRequest request, {
    CancelToken? cancelToken,
  }) async {
    final item = LibraryFavoriteItem(
      id: 2,
      song:
          request.song ??
          const NormalizedSong(
            id: 'jiosaavn:song:p1',
            providerId: 'p1',
            title: 'Player Song',
          ),
    );
    favorites.add(item);
    return SaveLibraryItemResult<LibraryFavoriteItem>(
      item: item,
      alreadySaved: false,
    );
  }

  @override
  Future<DeleteResourceResponse> removeFavorite(
    String itemId, {
    CancelToken? cancelToken,
  }) async {
    favorites.removeWhere(
      (f) => f.id?.toString() == itemId || f.song.effectiveProviderId == itemId,
    );
    return const DeleteResourceResponse(deleted: true);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakePlaylistsRepo implements PlaylistsRepository {
  final List<UserPlaylist> items = <UserPlaylist>[
    const UserPlaylist(
      id: 50,
      title: 'Home User Mix',
      trackCount: 2,
      visibility: PlaylistVisibility.private,
      tracks: <UserPlaylistTrack>[
        UserPlaylistTrack(
          trackId: 10,
          position: 1,
          song: NormalizedSong(
            id: 'jiosaavn:song:t1',
            providerId: 't1',
            title: 'First Track',
          ),
        ),
        UserPlaylistTrack(
          trackId: 20,
          position: 2,
          song: NormalizedSong(
            id: 'jiosaavn:song:t2',
            providerId: 't2',
            title: 'Second Track',
          ),
        ),
      ],
    ),
  ];

  bool failReorder = false;

  @override
  Future<List<UserPlaylist>> listPlaylists({CancelToken? cancelToken}) async =>
      items;

  @override
  Future<UserPlaylist> createPlaylist(
    CreatePlaylistRequest request, {
    CancelToken? cancelToken,
  }) async {
    final created = UserPlaylist(
      id: 51,
      title: request.title,
      description: request.description,
      visibility: request.visibility,
      trackCount: 0,
      tracks: const <UserPlaylistTrack>[],
    );
    items.insert(0, created);
    return created;
  }

  @override
  Future<UserPlaylist> getPlaylist(
    int playlistId, {
    CancelToken? cancelToken,
  }) async {
    return items.firstWhere((p) => p.id == playlistId);
  }

  @override
  Future<UserPlaylist> reorderTracks(
    int playlistId,
    ReorderPlaylistTracksRequest request, {
    CancelToken? cancelToken,
  }) async {
    if (failReorder) {
      throw const ServerFailure(message: 'Unable to save track order');
    }
    return items.firstWhere((p) => p.id == playlistId);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeHistoryRepo implements HistoryRepository {
  List<HistoryTrackEntry> entries = <HistoryTrackEntry>[
    const HistoryTrackEntry(
      id: 70,
      song: NormalizedSong(
        id: 'jiosaavn:song:h70',
        providerId: 'h70',
        title: 'Played Recently',
      ),
    ),
  ];

  @override
  Future<RecentlyPlayedResponse> getRecentlyPlayed({
    CancelToken? cancelToken,
  }) async {
    return RecentlyPlayedResponse(results: entries);
  }

  @override
  Future<ClearHistoryResponse> clearHistory({CancelToken? cancelToken}) async {
    final count = entries.length;
    entries = <HistoryTrackEntry>[];
    return ClearHistoryResponse(cleared: true, deletedCount: count);
  }
}

class _FakeAccountRepo implements AccountRepository {
  @override
  Future<UserPreferences> getPreferences({CancelToken? cancelToken}) async {
    return const UserPreferences(
      settingsData: SettingsData(privateListeningMode: true),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakePlaybackRepo implements PlaybackRepository {
  @override
  Future<PlaybackResolution> resolveStream(
    PlaybackResolveRequest request, {
    CancelToken? cancelToken,
  }) async {
    return const PlaybackResolution(
      providerId: 'fav1',
      streamUrl: '/api/playback/stream/fav1/?st=signed',
    );
  }

  @override
  Future<PlaybackTelemetryResponse> recordEvent(
    PlaybackTelemetryRequest request, {
    CancelToken? cancelToken,
  }) async {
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

class _NoopDriver implements AudioPlaybackDriver {
  final _snapshot = StreamController<DriverPlaybackSnapshot>.broadcast();
  final _pos = StreamController<Duration>.broadcast();
  final _dur = StreamController<Duration?>.broadcast();
  final _buffered = StreamController<Duration>.broadcast();
  final _volume = StreamController<double>.broadcast();
  final _error = StreamController<DriverPlaybackError>.broadcast();

  @override
  Stream<DriverPlaybackSnapshot> get playbackSnapshotStream => _snapshot.stream;
  @override
  Stream<Duration> get positionStream => _pos.stream;
  @override
  Stream<Duration?> get durationStream => _dur.stream;
  @override
  Stream<Duration> get bufferedPositionStream => _buffered.stream;
  @override
  Stream<double> get volumeStream => _volume.stream;
  @override
  Stream<DriverPlaybackError> get errorStream => _error.stream;
  @override
  Duration get position => Duration.zero;
  @override
  Duration? get duration => Duration.zero;
  @override
  bool get playing => false;
  @override
  Future<void> setAudioSource({
    required Uri uri,
    required MediaItem mediaItem,
    Duration initialPosition = Duration.zero,
    bool preload = true,
  }) async {}
  @override
  Future<void> play() async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> stop() async {}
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
    await _snapshot.close();
    await _pos.close();
    await _dur.close();
    await _buffered.close();
    await _volume.close();
    await _error.close();
  }
}

void main() {
  late Directory tempDir;
  late _NoopAudioPlayer noopPlayer;
  late _FakeLibraryRepo libraryRepo;
  late _FakePlaylistsRepo playlistsRepo;
  late _FakeHistoryRepo historyRepo;

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('boycott_37_widgets_');
    Hive.init(tempDir.path);
    await Hive.openBox('favorite');
    final settingsBox = await Hive.openBox('settings');

    noopPlayer = _NoopAudioPlayer();
    libraryRepo = _FakeLibraryRepo();
    playlistsRepo = _FakePlaylistsRepo();
    historyRepo = _FakeHistoryRepo();

    final driver = _NoopDriver();
    final handler = BoycottAudioHandler(driver: driver);
    final playbackRepo = _FakePlaybackRepo();
    final authCubit = AuthCubit(
      authApiService: _FakeAuthApi(),
      clearLocalSession: () async {},
    );
    await authCubit.login(email: 'listener@example.com', password: 'secret');

    await configureDependencies(
      config: AppConfig.validated(environmentRaw: 'development'),
      capabilities: PlatformCapabilities.forPlatform(AppTargetPlatform.linux),
      preferencesStorage: HivePreferencesStorage(settingsBox),
      playbackQueueStorage: InMemoryPlaybackQueueStorage(),
      telemetryQueueStorage: InMemoryPlaybackTelemetryQueueStorage(),
      homeCacheStorage: InMemoryHomeCacheStorage(),
      libraryCacheStorage: InMemoryLibraryCacheStorage(),
      playlistsCacheStorage: InMemoryPlaylistsCacheStorage(),
      historyCacheStorage: InMemoryHistoryCacheStorage(),
      authCubit: authCubit,
      homeRepository: _StubHomeRepo(),
      libraryRepository: libraryRepo,
      playlistsRepository: playlistsRepo,
      historyRepository: historyRepo,
      accountRepository: _FakeAccountRepo(),
      playbackRepository: playbackRepo,
      audioPlayer: noopPlayer,
      audioPlaybackDriver: driver,
      audioHandler: handler,
      playbackTelemetryService: PlaybackTelemetryService(
        playbackRepository: playbackRepo,
        queueStorage: InMemoryPlaybackTelemetryQueueStorage(),
      ),
      playbackSourceResolver: PlaybackSourceResolver(
        offlineStorage: InMemoryOfflineMediaStoragePlaceholder(),
        playbackRepository: playbackRepo,
      ),
      songPipelineService: SongPipelineService(),
    );
  });

  tearDown(() async {
    nowplayingdata = [];
    favoriteSongs = [];
    await sl.reset();
    await noopPlayer.dispose();
    await Hive.close();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  testWidgets('Home Drawer opens Library, Playlists, and History screens', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      BoycottAppScope(
        songPipelineService: sl<SongPipelineService>(),
        child: MaterialApp(home: Home(player: sl<ja.AudioPlayer>())),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));

    // Drawer contains Phase 3.7 links.
    await tester.tap(find.byIcon(Icons.menu_rounded));
    await tester.pumpAndSettle();

    expect(find.text('Personal Library'), findsOneWidget);
    expect(find.text('My Playlists'), findsOneWidget);
    expect(find.text('Listening History'), findsOneWidget);

    await tester.tap(find.text('Personal Library'));
    await tester.pumpAndSettle();

    expect(find.byType(LibraryPage), findsOneWidget);
    expect(find.text('Liked Melody'), findsOneWidget);

    await tester.tap(find.text('Albums'));
    await tester.pumpAndSettle();
    expect(find.text('Midnight Album'), findsOneWidget);

    await tester.tap(find.text('Artists'));
    await tester.pumpAndSettle();
    expect(find.text('Featured Singer'), findsOneWidget);
    expect(find.text('1200 followers'), findsOneWidget);

    await tester.tap(find.text('Saved Playlists'));
    await tester.pumpAndSettle();
    expect(find.text('Chill Waves'), findsOneWidget);
    expect(find.text('12 songs'), findsOneWidget);
  });

  testWidgets(
    'PlaylistsPage and UserPlaylistDetailPage support creation and track reorder rollback',
    (WidgetTester tester) async {
      playlistsRepo.failReorder = true;
      await tester.pumpWidget(
        BoycottAppScope(
          songPipelineService: sl<SongPipelineService>(),
          child: MaterialApp(home: PlaylistsPage(player: sl<ja.AudioPlayer>())),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Home User Mix'), findsOneWidget);

      // Open playlist detail.
      await tester.tap(find.text('Home User Mix'));
      await tester.pumpAndSettle();

      expect(find.byType(UserPlaylistDetailPage), findsOneWidget);
      expect(find.text('First Track'), findsOneWidget);
      expect(find.text('Second Track'), findsOneWidget);

      // Trigger reorder failure via cubit and observe rollback + SnackBar.
      final ok = await sl<PlaylistsCubit>().reorderTracks(
        50,
        oldIndex: 0,
        newIndex: 2,
      );
      expect(ok, isFalse);
      await tester.pump();
      expect(find.text('Unable to save track order'), findsOneWidget);
      expect(sl<PlaylistsCubit>().state.selectedTracks.map((t) => t.trackId), [
        10,
        20,
      ]);
    },
  );

  testWidgets(
    'HistoryPage displays privacy banner and clears history on confirmation',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        BoycottAppScope(
          songPipelineService: sl<SongPipelineService>(),
          child: MaterialApp(home: HistoryPage(player: sl<ja.AudioPlayer>())),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Played Recently'), findsOneWidget);
      expect(
        find.textContaining('Private listening mode is enabled'),
        findsOneWidget,
      );

      await tester.tap(find.byIcon(Icons.delete_sweep_outlined));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Clear'));
      await tester.pumpAndSettle();

      expect(find.text('No recently played tracks yet'), findsOneWidget);
    },
  );

  testWidgets('SongListView FAV and PlayerPage use authenticated LibraryCubit', (
    WidgetTester tester,
  ) async {
    await sl<LibraryCubit>().loadLibrary();

    await tester.pumpWidget(
      BoycottAppScope(
        songPipelineService: sl<SongPipelineService>(),
        child: MaterialApp(
          home: SongListView(
            playlistid: 'FAV',
            playlistTitle: 'Favorite Songs',
            player: sl<ja.AudioPlayer>(),
            searchdata: const [],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Liked Melody'), findsOneWidget);

    // Dispatch a queue item into PlayerBloc and toggle favorite on PlayerPage.
    sl<PlayerBloc>().add(
      SetQueueRequested(
        queue: <QueueItem>[
          QueueItem.fromNormalizedSong(
            libraryRepo.favorites.first.song,
            sourceContext: 'library_favorites',
          ),
        ],
        autoPlay: false,
        sourceContext: 'library_favorites',
      ),
    );
    await tester.pump();

    await tester.pumpWidget(
      BoycottAppScope(
        songPipelineService: sl<SongPipelineService>(),
        child: MaterialApp(
          home: PlayerPage(songdata: const [], player: sl<ja.AudioPlayer>()),
        ),
      ),
    );
    await tester.pump();
    final favoriteIcon = find.byIcon(Icons.favorite);
    expect(favoriteIcon, findsOneWidget);

    await tester.ensureVisible(favoriteIcon);
    await tester.pumpAndSettle();
    await tester.tap(favoriteIcon);
    await tester.pumpAndSettle();
    expect(sl<LibraryCubit>().state.isFavoriteSong('fav1'), isFalse);
  });
}

class InMemoryOfflineMediaStoragePlaceholder implements OfflineMediaStorage {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
