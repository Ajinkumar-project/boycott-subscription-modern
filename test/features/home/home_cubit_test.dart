import 'dart:async';
import 'dart:io';

import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/network/auth_api_service.dart';
import 'package:boycott_subscription/core/network/models/auth_models.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_cubit.dart';
import 'package:boycott_subscription/features/history/models/history_models.dart';
import 'package:boycott_subscription/features/home/cubit/home_cubit.dart';
import 'package:boycott_subscription/features/home/cubit/home_state.dart';
import 'package:boycott_subscription/features/home/models/home_models.dart';
import 'package:boycott_subscription/features/home/repositories/home_repository.dart';
import 'package:boycott_subscription/features/home/services/home_cache_storage.dart';
import 'package:boycott_subscription/features/playback/bloc/player_bloc.dart';
import 'package:boycott_subscription/features/playback/bloc/player_event.dart';
import 'package:boycott_subscription/features/playlists/models/playlist_models.dart';
import 'package:boycott_subscription/features/recommendations/models/recommendation_models.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

class _FakeHomeRepository implements HomeRepository {
  int homeFeedCalls = 0;
  int browseCalls = 0;
  int trendingCalls = 0;
  int chartsCalls = 0;
  final List<String?> requestedLanguages = <String?>[];

  Future<HomeFeedResponse> Function(String? language, CancelToken? cancelToken)?
  onGetHomeFeed;
  Future<DiscoverBrowseResponse> Function(
    String? language,
    CancelToken? cancelToken,
  )?
  onGetBrowseModules;
  Future<DiscoverListResponse> Function(
    String? language,
    CancelToken? cancelToken,
  )?
  onGetTrending;
  Future<DiscoverListResponse> Function(
    String? language,
    CancelToken? cancelToken,
  )?
  onGetCharts;

  @override
  Future<HomeFeedResponse> getHomeFeed({
    String? language,
    CancelToken? cancelToken,
  }) async {
    homeFeedCalls++;
    requestedLanguages.add(language);
    if (onGetHomeFeed != null) {
      return onGetHomeFeed!(language, cancelToken);
    }
    return const HomeFeedResponse();
  }

  @override
  Future<DiscoverBrowseResponse> getBrowseModules({
    String? language,
    CancelToken? cancelToken,
  }) async {
    browseCalls++;
    if (onGetBrowseModules != null) {
      return onGetBrowseModules!(language, cancelToken);
    }
    return const DiscoverBrowseResponse(browse: BrowseModules());
  }

  @override
  Future<DiscoverListResponse> getTrending({
    String? language,
    CancelToken? cancelToken,
  }) async {
    trendingCalls++;
    if (onGetTrending != null) {
      return onGetTrending!(language, cancelToken);
    }
    return const DiscoverListResponse();
  }

  @override
  Future<DiscoverListResponse> getCharts({
    String? language,
    CancelToken? cancelToken,
  }) async {
    chartsCalls++;
    if (onGetCharts != null) {
      return onGetCharts!(language, cancelToken);
    }
    return const DiscoverListResponse();
  }
}

class _FakeAuthApiService implements AuthApiService {
  @override
  Future<AuthSessionResponse> login({
    required String email,
    required String password,
    CancelToken? cancelToken,
  }) async {
    return AuthSessionResponse(
      tokens: const AuthTokens(
        accessToken: 'access-1',
        refreshToken: 'refresh-1',
      ),
      user: UserProfile(id: 1, email: email),
    );
  }

  @override
  Future<void> logout({CancelToken? cancelToken}) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SpyPlayerBloc implements PlayerBloc {
  final List<PlayerEvent> events = <PlayerEvent>[];

  @override
  void add(PlayerEvent event) {
    events.add(event);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

NormalizedSong _song(String id, String title) => NormalizedSong(
  id: 'jiosaavn:song:$id',
  provider: 'jiosaavn',
  providerId: id,
  title: title,
  artists: const <SongArtistRef>[SongArtistRef(id: 'ar1', name: 'Artist 1')],
  durationSeconds: 180,
);

HomeFeedResponse _sampleFeed({String language = 'hindi'}) {
  return HomeFeedResponse(
    language: language,
    supportedLanguages: const <SupportedLanguage>[
      SupportedLanguage(code: 'hindi', label: 'Hindi'),
      SupportedLanguage(code: 'tamil', label: 'Tamil'),
    ],
    browse: BrowseModules(
      topPlaylists: const <NormalizedBrowseItem>[
        NormalizedBrowseItem(
          id: 'jiosaavn:playlist:pl1',
          type: 'playlist',
          providerId: 'pl1',
          urlToken: 'pl1-token',
          title: 'Top Playlist',
        ),
      ],
      charts: <NormalizedBrowseItem>[
        NormalizedBrowseItem(
          id: 'jiosaavn:playlist:ch1',
          type: 'playlist',
          providerId: 'ch1',
          urlToken: 'ch1-token',
          title: 'Chart $language',
        ),
      ],
    ),
    personalized: HomePersonalizedShelves(
      recentlyPlayed: <HistoryTrackEntry>[
        HistoryTrackEntry(song: _song('s_recent', 'Recent Song')),
      ],
      recommendedForYou: <RecommendedTrack>[
        RecommendedTrack(song: _song('s_rec_1', 'Recommended One')),
        RecommendedTrack(song: _song('s_rec_2', 'Recommended Two')),
      ],
      userPlaylists: const <UserPlaylist>[
        UserPlaylist(id: 10, title: 'My Mix'),
      ],
    ),
  );
}

void main() {
  group('HomeCubit', () {
    test(
      'loadInitial loads feed, avoids duplicate rebuild calls, and persists cache',
      () async {
        final repo = _FakeHomeRepository()
          ..onGetHomeFeed = (lang, _) async =>
              _sampleFeed(language: lang ?? 'hindi');
        final cache = InMemoryHomeCacheStorage();
        final cubit = HomeCubit(
          homeRepository: repo,
          cacheStorage: cache,
          clock: () => DateTime.utc(2026, 5, 1, 12),
        );

        await cubit.loadInitial(language: 'hindi');
        await cubit.loadInitial(language: 'hindi');

        expect(repo.homeFeedCalls, 1);
        expect(cubit.state.status, HomeStatus.loaded);
        expect(cubit.state.selectedLanguage, 'hindi');
        expect(cubit.state.recentlyPlayed, hasLength(1));
        expect(cubit.state.recommendedTracks, hasLength(2));
        expect(cubit.state.isFromCache, isFalse);

        final cached = await cache.loadSnapshot();
        expect(cached?.hasAnyContent, isTrue);
        expect(cached?.language, 'hindi');

        await cubit.close();
      },
    );

    test(
      'loadInitial surfaces cached content on offline failure and marks offline state',
      () async {
        final cache = InMemoryHomeCacheStorage();
        await cache.saveSnapshot(
          HomeCacheSnapshot(
            homeFeed: _sampleFeed(language: 'tamil'),
            language: 'tamil',
            cachedAt: DateTime.utc(2026, 5, 1, 10),
          ),
        );

        final repo = _FakeHomeRepository()
          ..onGetHomeFeed = (_, _) async =>
              throw const NetworkFailure(message: 'No internet connection');
        final cubit = HomeCubit(homeRepository: repo, cacheStorage: cache);

        await cubit.loadInitial();

        expect(cubit.state.status, HomeStatus.offline);
        expect(cubit.state.isFromCache, isTrue);
        expect(cubit.state.hasContent, isTrue);
        expect(cubit.state.error, isA<NetworkFailure>());

        await cubit.close();
      },
    );

    test(
      'refresh preserves existing feed during load and upon server failure',
      () async {
        final repo = _FakeHomeRepository()
          ..onGetHomeFeed = (_, _) async => _sampleFeed();
        final cubit = HomeCubit(homeRepository: repo);

        await cubit.loadInitial();
        expect(cubit.state.status, HomeStatus.loaded);

        final completer = Completer<HomeFeedResponse>();
        repo.onGetHomeFeed = (_, _) => completer.future;

        final refreshFuture = cubit.refresh();
        expect(cubit.state.isRefreshing, isTrue);
        expect(cubit.state.hasContent, isTrue);

        completer.completeError(
          const ServerFailure(message: 'Backend unavailable', statusCode: 503),
        );
        await refreshFuture;

        expect(cubit.state.isRefreshing, isFalse);
        expect(cubit.state.status, HomeStatus.loaded);
        expect(cubit.state.hasContent, isTrue);
        expect(cubit.state.error, isA<ServerFailure>());

        await cubit.close();
      },
    );

    test(
      'selectLanguage and loadDiscovery load language-filtered discovery modules',
      () async {
        final repo = _FakeHomeRepository();
        repo.onGetHomeFeed = (lang, _) async =>
            _sampleFeed(language: lang ?? 'hindi');
        repo.onGetBrowseModules = (lang, _) async => DiscoverBrowseResponse(
          language: lang ?? 'tamil',
          browse: const BrowseModules(
            newTrending: <NormalizedBrowseItem>[
              NormalizedBrowseItem(
                id: 'jiosaavn:song:tr1',
                type: 'song',
                providerId: 'tr1',
                title: 'Trending Track',
              ),
            ],
          ),
        );
        repo.onGetTrending = (_, _) async => const DiscoverListResponse(
          results: <NormalizedBrowseItem>[
            NormalizedBrowseItem(
              id: 'jiosaavn:song:tr1',
              type: 'song',
              providerId: 'tr1',
              title: 'Trending Track',
            ),
          ],
        );
        repo.onGetCharts = (lang, _) async => DiscoverListResponse(
          language: lang ?? 'tamil',
          results: const <NormalizedBrowseItem>[
            NormalizedBrowseItem(
              id: 'jiosaavn:playlist:c1',
              type: 'playlist',
              providerId: 'c1',
              urlToken: 'chart-token',
              title: 'Tamil Top 50',
            ),
          ],
        );
        final cubit = HomeCubit(homeRepository: repo);

        await cubit.selectLanguage('tamil', includeDiscovery: true);

        expect(repo.requestedLanguages, contains('tamil'));
        expect(repo.browseCalls, 1);
        expect(repo.trendingCalls, 1);
        expect(repo.chartsCalls, 1);
        expect(cubit.state.selectedLanguage, 'tamil');
        expect(cubit.state.trendingItems, hasLength(1));
        expect(cubit.state.chartItems, hasLength(1));
        expect(cubit.state.discoverBrowse?.newTrending, hasLength(1));

        await cubit.close();
      },
    );

    test('empty feed emits HomeStatus.empty without fabricated data', () async {
      final repo = _FakeHomeRepository()
        ..onGetHomeFeed = (_, _) async => const HomeFeedResponse();
      final cubit = HomeCubit(homeRepository: repo);

      await cubit.loadInitial();
      expect(cubit.state.status, HomeStatus.empty);
      expect(cubit.state.hasContent, isFalse);

      await cubit.close();
    });

    test(
      'auth lifecycle triggers load on sign-in and clears cache on sign-out',
      () async {
        final authCubit = AuthCubit(
          authApiService: _FakeAuthApiService(),
          clearLocalSession: () async {},
        );
        final repo = _FakeHomeRepository()
          ..onGetHomeFeed = (_, _) async => _sampleFeed();
        final cache = InMemoryHomeCacheStorage();
        final cubit = HomeCubit(
          homeRepository: repo,
          cacheStorage: cache,
          authCubit: authCubit,
        );

        await authCubit.login(
          email: 'user@example.com',
          password: 'password123',
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(cubit.state.status, HomeStatus.loaded);
        expect(await cache.loadSnapshot(), isNotNull);

        await authCubit.logout();
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(cubit.state.status, HomeStatus.unauthenticated);
        expect(await cache.loadSnapshot(), isNull);

        await cubit.close();
        await authCubit.close();
      },
    );

    test(
      'playback helpers dispatch SetQueueRequested and AddToQueueRequested to PlayerBloc',
      () async {
        final playerBloc = _SpyPlayerBloc();
        final repo = _FakeHomeRepository()
          ..onGetHomeFeed = (_, _) async => _sampleFeed();
        final cubit = HomeCubit(homeRepository: repo, playerBloc: playerBloc);

        await cubit.loadInitial();
        cubit.playRecommendedTrack(cubit.state.recommendedTracks[1]);
        cubit.playRecentlyPlayed(cubit.state.recentlyPlayed.first);
        cubit.addSongToQueue(_song('s99', 'Queued Song'), playNext: true);

        expect(playerBloc.events, hasLength(3));
        final first = playerBloc.events[0] as SetQueueRequested;
        expect(first.queue, hasLength(2));
        expect(first.initialIndex, 1);
        expect(first.sourceContext, 'home_recommended');

        final second = playerBloc.events[1] as SetQueueRequested;
        expect(second.queue.single.providerId, 's_recent');
        expect(second.sourceContext, 'home_recently_played');

        final third = playerBloc.events[2] as AddToQueueRequested;
        expect(third.item.providerId, 's99');
        expect(third.playNext, isTrue);

        await cubit.close();
      },
    );

    test('HiveHomeCacheStorage persists and restores snapshots', () async {
      final tempDir = Directory.systemTemp.createTempSync(
        'boycott_home_cache_',
      );
      try {
        Hive.init(tempDir.path);
        final storage = HiveHomeCacheStorage();
        final snapshot = HomeCacheSnapshot(
          homeFeed: _sampleFeed(language: 'english'),
          trending: const <NormalizedBrowseItem>[
            NormalizedBrowseItem(
              id: 'jiosaavn:song:t1',
              type: 'song',
              providerId: 't1',
              title: 'Trending 1',
            ),
          ],
          language: 'english',
          cachedAt: DateTime.utc(2026, 5, 1),
        );

        await storage.saveSnapshot(snapshot);
        final restored = await storage.loadSnapshot();
        expect(restored?.language, 'english');
        expect(restored?.trending.single.title, 'Trending 1');
        expect(
          restored?.homeFeed?.personalized.recommendedForYou.first.song.title,
          'Recommended One',
        );

        await storage.clear();
        expect(await storage.loadSnapshot(), isNull);
      } finally {
        await Hive.close();
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      }
    });
  });
}
