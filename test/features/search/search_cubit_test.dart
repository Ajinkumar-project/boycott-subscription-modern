import 'dart:async';

import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/network/models/api_response.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/core/storage/preferences_storage.dart';
import 'package:boycott_subscription/features/account/models/user_preferences.dart';
import 'package:boycott_subscription/features/account/repositories/account_repository.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_cubit.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_state.dart';
import 'package:boycott_subscription/features/playback/bloc/player_bloc.dart';
import 'package:boycott_subscription/features/playback/bloc/player_event.dart';
import 'package:boycott_subscription/features/search/cubit/search_cubit.dart';
import 'package:boycott_subscription/features/search/cubit/search_state.dart';
import 'package:boycott_subscription/features/search/models/search_models.dart';
import 'package:boycott_subscription/features/search/repositories/search_repository.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeSearchRepository implements SearchRepository {
  final List<({String query, CancelToken? token})> suggestionCalls =
      <({String query, CancelToken? token})>[];
  final List<({SearchEntityType type, String query, int page})> searchCalls =
      <({SearchEntityType type, String query, int page})>[];

  Future<SearchSuggestions> Function(String query, CancelToken? cancelToken)?
  onGetSuggestions;
  Future<PaginatedResponse<NormalizedSong>> Function(
    String query,
    int page,
    int pageSize,
    CancelToken? cancelToken,
  )?
  onSearchSongs;
  Future<PaginatedResponse<NormalizedAlbum>> Function(
    String query,
    int page,
    int pageSize,
    CancelToken? cancelToken,
  )?
  onSearchAlbums;
  Future<PaginatedResponse<NormalizedArtist>> Function(
    String query,
    int page,
    int pageSize,
    CancelToken? cancelToken,
  )?
  onSearchArtists;
  Future<PaginatedResponse<NormalizedPlaylist>> Function(
    String query,
    int page,
    int pageSize,
    CancelToken? cancelToken,
  )?
  onSearchPlaylists;

  @override
  Future<SearchSuggestions> getSuggestions({
    String query = '',
    CancelToken? cancelToken,
  }) async {
    suggestionCalls.add((query: query, token: cancelToken));
    if (onGetSuggestions != null) {
      return onGetSuggestions!(query, cancelToken);
    }
    return const SearchSuggestions();
  }

  @override
  Future<PaginatedResponse<NormalizedSong>> searchSongs({
    required String query,
    int page = 1,
    int pageSize = 20,
    CancelToken? cancelToken,
  }) async {
    searchCalls.add((type: SearchEntityType.songs, query: query, page: page));
    if (onSearchSongs != null) {
      return onSearchSongs!(query, page, pageSize, cancelToken);
    }
    return const PaginatedResponse<NormalizedSong>(
      items: <NormalizedSong>[],
      page: 1,
      pageSize: 20,
      total: 0,
    );
  }

  @override
  Future<PaginatedResponse<NormalizedAlbum>> searchAlbums({
    required String query,
    int page = 1,
    int pageSize = 20,
    CancelToken? cancelToken,
  }) async {
    searchCalls.add((type: SearchEntityType.albums, query: query, page: page));
    if (onSearchAlbums != null) {
      return onSearchAlbums!(query, page, pageSize, cancelToken);
    }
    return const PaginatedResponse<NormalizedAlbum>(
      items: <NormalizedAlbum>[],
      page: 1,
      pageSize: 20,
      total: 0,
    );
  }

  @override
  Future<PaginatedResponse<NormalizedArtist>> searchArtists({
    required String query,
    int page = 1,
    int pageSize = 20,
    CancelToken? cancelToken,
  }) async {
    searchCalls.add((type: SearchEntityType.artists, query: query, page: page));
    if (onSearchArtists != null) {
      return onSearchArtists!(query, page, pageSize, cancelToken);
    }
    return const PaginatedResponse<NormalizedArtist>(
      items: <NormalizedArtist>[],
      page: 1,
      pageSize: 20,
      total: 0,
    );
  }

  @override
  Future<PaginatedResponse<NormalizedPlaylist>> searchPlaylists({
    required String query,
    int page = 1,
    int pageSize = 20,
    CancelToken? cancelToken,
  }) async {
    searchCalls.add((
      type: SearchEntityType.playlists,
      query: query,
      page: page,
    ));
    if (onSearchPlaylists != null) {
      return onSearchPlaylists!(query, page, pageSize, cancelToken);
    }
    return const PaginatedResponse<NormalizedPlaylist>(
      items: <NormalizedPlaylist>[],
      page: 1,
      pageSize: 20,
      total: 0,
    );
  }

  @override
  Future<PaginatedResponse<NormalizedBrowseItem>> searchByType({
    required SearchEntityType entityType,
    required String query,
    int page = 1,
    int pageSize = 20,
    CancelToken? cancelToken,
  }) async {
    return const PaginatedResponse<NormalizedBrowseItem>(
      items: <NormalizedBrowseItem>[],
      page: 1,
      pageSize: 20,
      total: 0,
    );
  }
}

class _FakeAccountRepository implements AccountRepository {
  UserPreferences stored = const UserPreferences(
    recommendationNotes: RecommendationNotes(
      recentSearches: <String>['arijit', 'ilayaraja'],
      preferredGenres: <String>['melody'],
      preferredMoods: <String>['chill'],
    ),
  );
  int updateCalls = 0;

  @override
  Future<UserPreferences> getPreferences({CancelToken? cancelToken}) async =>
      stored;

  @override
  Future<UserPreferences> updatePreferences(
    UpdatePreferencesRequest request, {
    CancelToken? cancelToken,
  }) async {
    updateCalls++;
    stored = UserPreferences(
      preferredLanguages:
          request.preferredLanguages ?? stored.preferredLanguages,
      playbackQuality: request.playbackQuality ?? stored.playbackQuality,
      recommendationNotes:
          request.recommendationNotes ?? stored.recommendationNotes,
    );
    return stored;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _InMemoryPreferencesStorage implements PreferencesStorage {
  final Map<String, Object> _values = <String, Object>{};

  @override
  bool readBool(String key, {bool defaultValue = false}) {
    final value = _values[key];
    return value is bool ? value : defaultValue;
  }

  @override
  Future<void> writeBool(String key, bool value) async {
    _values[key] = value;
  }

  @override
  int readInt(String key, {int defaultValue = 0}) {
    final value = _values[key];
    return value is int ? value : defaultValue;
  }

  @override
  Future<void> writeInt(String key, int value) async {
    _values[key] = value;
  }

  @override
  String? readString(String key) {
    final value = _values[key];
    return value is String ? value : null;
  }

  @override
  Future<void> writeString(String key, String value) async {
    _values[key] = value;
  }

  @override
  Future<void> remove(String key) async {
    _values.remove(key);
  }

  @override
  Future<void> clear() async {
    _values.clear();
  }
}

class _StubAuthCubit implements AuthCubit {
  final StreamController<AuthState> _controller =
      StreamController<AuthState>.broadcast();
  AuthState _state = const AuthInitial();

  @override
  AuthState get state => _state;

  @override
  Stream<AuthState> get stream => _controller.stream;

  void emitState(AuthState next) {
    _state = next;
    _controller.add(next);
  }

  @override
  Future<void> close() async {
    await _controller.close();
  }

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
);

void main() {
  group('SearchCubit', () {
    test(
      'debounces autocomplete suggestions (~350ms) and ignores stale out-of-order responses',
      () async {
        final slowFirstCompleter = Completer<SearchSuggestions>();
        final repo = _FakeSearchRepository()
          ..onGetSuggestions = (query, _) {
            if (query == 'ar') {
              return slowFirstCompleter.future;
            }
            return Future<SearchSuggestions>.value(
              const SearchSuggestions(
                songs: <NormalizedBrowseItem>[
                  NormalizedBrowseItem(
                    id: 'jiosaavn:song:s2',
                    type: 'song',
                    providerId: 's2',
                    title: 'Arijit Hits',
                  ),
                ],
              ),
            );
          };

        final cubit = SearchCubit(
          searchRepository: repo,
          debounceDuration: const Duration(milliseconds: 30),
        );

        cubit.onQueryChanged('a');
        cubit.onQueryChanged('ari');
        expect(repo.suggestionCalls, isEmpty);

        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(repo.suggestionCalls.map((e) => e.query), <String>['ari']);
        expect(cubit.state.suggestions.songs.single.title, 'Arijit Hits');

        // Trigger slow first query manually, then supersede with newer query.
        unawaited(cubit.fetchSuggestions('ar'));
        final firstToken = repo.suggestionCalls.last.token;
        cubit.onQueryChanged('arij');
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(firstToken?.isCancelled, isTrue);

        // Resolving stale query must not overwrite newer query suggestions.
        slowFirstCompleter.complete(
          const SearchSuggestions(
            songs: <NormalizedBrowseItem>[
              NormalizedBrowseItem(id: 'stale', title: 'Stale Result'),
            ],
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 10));
        expect(cubit.state.suggestions.songs.single.title, 'Arijit Hits');

        await cubit.close();
      },
    );

    test(
      'independent pagination across categories prevents duplicate next-page requests',
      () async {
        final page2Gate = Completer<PaginatedResponse<NormalizedSong>>();
        final repo = _FakeSearchRepository()
          ..onSearchSongs = (query, page, _, _) {
            if (page == 1) {
              return Future<PaginatedResponse<NormalizedSong>>.value(
                PaginatedResponse<NormalizedSong>(
                  items: <NormalizedSong>[_song('s1', 'Song 1')],
                  page: 1,
                  pageSize: 1,
                  total: 2,
                ),
              );
            }
            return page2Gate.future;
          }
          ..onSearchAlbums = (query, page, _, _) async =>
              const PaginatedResponse<NormalizedAlbum>(
                items: <NormalizedAlbum>[
                  NormalizedAlbum(id: 'al1', title: 'Album 1'),
                ],
                page: 1,
                pageSize: 20,
                total: 1,
              );

        final cubit = SearchCubit(searchRepository: repo, defaultPageSize: 1);

        await cubit.submitSearch('kesariya');
        expect(cubit.state.songsState.items, hasLength(1));
        expect(cubit.state.songsState.hasMore, isTrue);

        // Concurrent loadNextPage triggers only once while in-flight.
        final p1 = cubit.loadNextPage(SearchEntityType.songs);
        final p2 = cubit.loadNextPage(SearchEntityType.songs);
        expect(
          repo.searchCalls
              .where((c) => c.type == SearchEntityType.songs && c.page == 2)
              .length,
          1,
        );

        page2Gate.complete(
          PaginatedResponse<NormalizedSong>(
            items: <NormalizedSong>[_song('s2', 'Song 2')],
            page: 2,
            pageSize: 1,
            total: 2,
          ),
        );
        await Future.wait(<Future<void>>[p1, p2]);

        expect(cubit.state.songsState.items.map((s) => s.title), <String>[
          'Song 1',
          'Song 2',
        ]);
        expect(cubit.state.songsState.hasMore, isFalse);

        // Switching to albums searches albums without altering songs tab.
        await cubit.selectCategory(SearchEntityType.albums);
        expect(cubit.state.activeCategory, SearchEntityType.albums);
        expect(cubit.state.albumsState.items.single.title, 'Album 1');
        expect(cubit.state.songsState.items, hasLength(2));

        await cubit.close();
      },
    );

    test(
      'syncs recent searches via AccountRepository recommendation_notes and cleans up on sign-out',
      () async {
        final accountRepo = _FakeAccountRepository();
        final prefsStorage = _InMemoryPreferencesStorage();
        final authCubit = _StubAuthCubit();
        final repo = _FakeSearchRepository();
        final cubit = SearchCubit(
          searchRepository: repo,
          accountRepository: accountRepo,
          preferencesStorage: prefsStorage,
          authCubit: authCubit,
        );

        await cubit.loadRecentSearches();
        expect(cubit.state.recentSearches, <String>['arijit', 'ilayaraja']);

        await cubit.submitSearch('rahman');
        expect(cubit.state.recentSearches, <String>[
          'rahman',
          'arijit',
          'ilayaraja',
        ]);
        expect(
          accountRepo.stored.recommendationNotes?.preferredGenres,
          <String>['melody'],
        );
        expect(accountRepo.stored.recommendationNotes?.recentSearches, <String>[
          'rahman',
          'arijit',
          'ilayaraja',
        ]);

        await cubit.removeRecentSearch('arijit');
        expect(cubit.state.recentSearches, <String>['rahman', 'ilayaraja']);

        authCubit.emitState(const AuthUnauthenticated());
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(cubit.state.recentSearches, isEmpty);

        await cubit.close();
        await authCubit.close();
      },
    );

    test(
      'handles empty query validation, 429 rate-limit, offline error, and playback dispatch',
      () async {
        final repo = _FakeSearchRepository();
        final playerBloc = _SpyPlayerBloc();
        final cubit = SearchCubit(
          searchRepository: repo,
          playerBloc: playerBloc,
        );

        await cubit.submitSearch('   ');
        expect(
          cubit.state.songsState.status,
          SearchResultsStatus.validationError,
        );

        repo.onSearchSongs = (_, _, _, _) async => throw const RateLimitFailure(
          message: 'Too many requests',
          statusCode: 429,
        );
        await cubit.submitSearch('rock');
        expect(cubit.state.songsState.status, SearchResultsStatus.rateLimited);

        repo.onSearchSongs = (_, _, _, _) async =>
            throw const NetworkFailure(message: 'Offline');
        await cubit.retryCategory(SearchEntityType.songs);
        expect(cubit.state.songsState.status, SearchResultsStatus.offline);

        repo.onSearchSongs = (_, _, _, _) async =>
            PaginatedResponse<NormalizedSong>(
              items: <NormalizedSong>[_song('s10', 'Playable Song')],
              page: 1,
              pageSize: 20,
              total: 1,
            );
        await cubit.retryCategory(SearchEntityType.songs);
        expect(cubit.state.songsState.status, SearchResultsStatus.loaded);

        cubit.playSongResult(cubit.state.songsState.items.first, index: 0);
        cubit.addSongToQueue(_song('s11', 'Up Next'), playNext: true);

        expect(playerBloc.events[0], isA<SetQueueRequested>());
        final queued = playerBloc.events[1] as AddToQueueRequested;
        expect(queued.item.providerId, 's11');
        expect(queued.playNext, isTrue);

        await cubit.close();
      },
    );

    test(
      'filters explicit songs and albums client-side when explicitContentEnabled is false',
      () async {
        final repo = _FakeSearchRepository();
        repo.onSearchSongs = (query, page, _, _) async =>
            PaginatedResponse<NormalizedSong>(
              items: <NormalizedSong>[
                const NormalizedSong(
                  id: 'jiosaavn:song:clean',
                  provider: 'jiosaavn',
                  providerId: 'clean',
                  title: 'Clean Song',
                  explicit: false,
                ),
                const NormalizedSong(
                  id: 'jiosaavn:song:exp',
                  provider: 'jiosaavn',
                  providerId: 'exp',
                  title: 'Explicit Song',
                  explicit: true,
                ),
              ],
              page: 1,
              pageSize: 20,
              total: 2,
            );
        repo.onSearchAlbums = (query, page, _, _) async =>
            const PaginatedResponse<NormalizedAlbum>(
              items: <NormalizedAlbum>[
                NormalizedAlbum(
                  id: 'al_clean',
                  title: 'Clean Album',
                  explicit: false,
                ),
                NormalizedAlbum(
                  id: 'al_exp',
                  title: 'Explicit Album',
                  explicit: true,
                ),
              ],
              page: 1,
              pageSize: 20,
              total: 2,
            );

        final cubit = SearchCubit(searchRepository: repo);
        cubit.setExplicitContentEnabled(false);

        await cubit.submitSearch('hits');
        expect(
          cubit.state.songsState.items.map((s) => s.title).toList(),
          <String>['Clean Song'],
        );

        await cubit.selectCategory(SearchEntityType.albums);
        expect(
          cubit.state.albumsState.items.map((a) => a.title).toList(),
          <String>['Clean Album'],
        );

        // Re-enabling explicit content triggers refresh showing both items.
        cubit.setExplicitContentEnabled(true);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(cubit.state.albumsState.items, hasLength(2));

        await cubit.close();
      },
    );
  });
}
