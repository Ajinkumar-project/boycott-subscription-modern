import 'dart:async';
import 'dart:convert';

import 'package:boycott_subscription/core/constants/api_constants.dart';
import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/errors/app_failure_mapper.dart';
import 'package:boycott_subscription/core/network/models/api_response.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/core/storage/preferences_storage.dart';
import 'package:boycott_subscription/features/account/models/user_preferences.dart';
import 'package:boycott_subscription/features/account/repositories/account_repository.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_cubit.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_state.dart';
import 'package:boycott_subscription/features/playback/bloc/player_bloc.dart';
import 'package:boycott_subscription/features/playback/bloc/player_event.dart';
import 'package:boycott_subscription/features/playback/models/queue_item.dart';
import 'package:boycott_subscription/features/search/cubit/search_state.dart';
import 'package:boycott_subscription/features/search/models/search_models.dart';
import 'package:boycott_subscription/features/search/repositories/search_repository.dart';
import 'package:dio/dio.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// State manager for debounced autocomplete suggestions, backend-synced recent
/// searches (`recommendation_notes.recent_searches`), and independent paginated
/// results across songs, albums, artists, and playlists.
class SearchCubit extends Cubit<SearchState> {
  SearchCubit({
    required SearchRepository searchRepository,
    AccountRepository? accountRepository,
    PreferencesStorage? preferencesStorage,
    AuthCubit? authCubit,
    PlayerBloc? playerBloc,
    this.debounceDuration = const Duration(milliseconds: 350),
    this.defaultPageSize = 20,
    this.maxRecentSearches = 10,
  }) : _searchRepository = searchRepository,
       _accountRepository = accountRepository,
       _preferencesStorage = preferencesStorage,
       _authCubit = authCubit,
       _playerBloc = playerBloc,
       super(const SearchState.initial()) {
    _bindAuthLifecycle();
    _hydrateLocalRecentSearches();
  }

  static const String _recentSearchesStorageKey = 'boycott_recent_searches_v1';

  final SearchRepository _searchRepository;
  final AccountRepository? _accountRepository;
  final PreferencesStorage? _preferencesStorage;
  final AuthCubit? _authCubit;
  final PlayerBloc? _playerBloc;
  final Duration debounceDuration;
  final int defaultPageSize;
  final int maxRecentSearches;

  StreamSubscription<AuthState>? _authSubscription;

  Timer? _debounceTimer;
  int _suggestionsEpoch = 0;
  CancelToken? _suggestionsCancelToken;
  RecommendationNotes? _cachedRecommendationNotes;
  bool _explicitContentEnabled = true;

  bool get explicitContentEnabled => _explicitContentEnabled;

  /// Updates explicit-content filtering dynamically across subsequent and
  /// active search results without inventing undocumented API parameters.
  void setExplicitContentEnabled(bool enabled) {
    if (_explicitContentEnabled == enabled &&
        state.explicitContentEnabled == enabled) {
      return;
    }
    _explicitContentEnabled = enabled;
    _emitSafe(state.copyWith(explicitContentEnabled: enabled));
    if (state.query.trim().isNotEmpty &&
        state.stateForCategory(state.activeCategory).hasItems) {
      unawaited(refreshResults());
    }
  }

  final Map<SearchEntityType, int> _categoryEpochs = <SearchEntityType, int>{
    for (final type in SearchEntityType.values) type: 0,
  };
  final Map<SearchEntityType, CancelToken> _categoryCancelTokens =
      <SearchEntityType, CancelToken>{};
  final Map<SearchEntityType, Future<void>> _inFlightCategoryRequests =
      <SearchEntityType, Future<void>>{};
  final Map<SearchEntityType, String> _inFlightCategoryKeys =
      <SearchEntityType, String>{};

  void _bindAuthLifecycle() {
    final auth = _authCubit;
    if (auth == null) {
      return;
    }
    _authSubscription = auth.stream.listen((authState) {
      if (isClosed) {
        return;
      }
      if (authState is AuthUnauthenticated) {
        unawaited(_handleSignedOut());
      } else if (authState is AuthAuthenticated) {
        unawaited(loadRecentSearches());
      }
    });
  }

  void _hydrateLocalRecentSearches() {
    final raw = _preferencesStorage?.readString(_recentSearchesStorageKey);
    if (raw == null || raw.trim().isEmpty) {
      return;
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        final items = decoded
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .take(maxRecentSearches)
            .toList(growable: false);
        if (items.isNotEmpty) {
          _emitSafe(state.copyWith(recentSearches: items));
        }
      }
    } catch (_) {
      // Ignore corrupt local recent search cache.
    }
  }

  Future<void> _handleSignedOut() async {
    _cancelDebounceAndRequests();
    _cachedRecommendationNotes = null;
    await _preferencesStorage?.remove(_recentSearchesStorageKey);
    if (!isClosed) {
      _emitSafe(
        state.copyWith(
          suggestions: const SearchSuggestions(),
          suggestionsStatus: SearchSuggestionsStatus.idle,
          clearSuggestionsError: true,
          recentSearches: const <String>[],
        ),
      );
    }
  }

  /// Updates the active search input, debounces autocomplete suggestions
  /// (~350ms), and cancels stale suggestion/result work cleanly.
  void onQueryChanged(String rawQuery, {bool fetchResultsImmediately = false}) {
    final trimmed = rawQuery.trim();
    _debounceTimer?.cancel();

    if (trimmed.isEmpty) {
      clearQuery();
      return;
    }

    _emitSafe(
      state.copyWith(
        query: rawQuery,
        suggestionsStatus: SearchSuggestionsStatus.loading,
        clearSuggestionsError: true,
      ),
    );

    _debounceTimer = Timer(debounceDuration, () {
      if (isClosed || state.query.trim() != trimmed) {
        return;
      }
      unawaited(fetchSuggestions(trimmed));
      if (fetchResultsImmediately) {
        unawaited(searchCategory(state.activeCategory, query: trimmed));
      }
    });
  }

  /// Clears the active query, cancels pending debounced timers/requests, and
  /// resets active suggestions and tab results while preserving recent searches.
  void clearQuery() {
    _cancelDebounceAndRequests();
    _emitSafe(
      state.copyWith(
        query: '',
        suggestionsStatus: SearchSuggestionsStatus.idle,
        suggestions: const SearchSuggestions(),
        clearSuggestionsError: true,
        songsState: SearchCategoryState<NormalizedSong>.idle(
          pageSize: defaultPageSize,
        ),
        albumsState: SearchCategoryState<NormalizedAlbum>.idle(
          pageSize: defaultPageSize,
        ),
        artistsState: SearchCategoryState<NormalizedArtist>.idle(
          pageSize: defaultPageSize,
        ),
        playlistsState: SearchCategoryState<NormalizedPlaylist>.idle(
          pageSize: defaultPageSize,
        ),
      ),
    );
  }

  /// Executes an immediate search submission, cancels pending debounce timers,
  /// saves the search term to recent searches, and loads results for the active
  /// (or all requested) categories.
  Future<void> submitSearch(
    String rawQuery, {
    SearchEntityType? category,
    bool loadSuggestions = false,
    bool recordRecent = true,
  }) async {
    _debounceTimer?.cancel();
    final trimmed = rawQuery.trim();
    final targetCategory = category ?? state.activeCategory;

    if (trimmed.isEmpty) {
      final validationError = const ValidationFailure(
        message: 'Enter a search term to search.',
        code: ApiErrorCodes.providerBadRequest,
        statusCode: 400,
      );
      _emitCategoryState(
        targetCategory,
        _categoryStateFor(targetCategory).copyWith(
          query: '',
          clearItems: true,
          currentPage: 0,
          clearTotal: true,
          hasMore: false,
          status: SearchResultsStatus.validationError,
          error: validationError,
        ),
      );
      return;
    }

    _emitSafe(state.copyWith(query: trimmed, activeCategory: targetCategory));

    if (recordRecent) {
      unawaited(_recordRecentSearch(trimmed));
    }

    final futures = <Future<void>>[
      searchCategory(targetCategory, query: trimmed, forceRefresh: true),
      if (loadSuggestions) fetchSuggestions(trimmed),
    ];
    await Future.wait(futures);
  }

  /// Switches the active search tab and automatically loads page 1 if this
  /// category has not yet searched the current [state.query].
  Future<void> selectCategory(SearchEntityType category) async {
    if (state.activeCategory != category) {
      _emitSafe(state.copyWith(activeCategory: category));
    }
    final trimmed = state.query.trim();
    if (trimmed.isEmpty) {
      return;
    }
    final currentCatState = _categoryStateFor(category);
    if (currentCatState.query != trimmed ||
        currentCatState.status == SearchResultsStatus.idle) {
      await searchCategory(category, query: trimmed);
    }
  }

  /// Fetches autocomplete suggestions (`GET /api/search/suggestions/?q=...`)
  /// cancelling any older suggestion request and guarding against stale writes.
  Future<void> fetchSuggestions(String rawQuery) async {
    final trimmed = rawQuery.trim();
    if (trimmed.isEmpty) {
      _cancelSuggestionsRequest();
      _emitSafe(
        state.copyWith(
          suggestionsStatus: SearchSuggestionsStatus.idle,
          suggestions: const SearchSuggestions(),
          clearSuggestionsError: true,
        ),
      );
      return;
    }

    _cancelSuggestionsRequest();
    final epoch = ++_suggestionsEpoch;
    final cancelToken = CancelToken();
    _suggestionsCancelToken = cancelToken;

    _emitSafe(
      state.copyWith(
        suggestionsStatus: SearchSuggestionsStatus.loading,
        clearSuggestionsError: true,
      ),
    );

    try {
      final result = await _searchRepository.getSuggestions(
        query: trimmed,
        cancelToken: cancelToken,
      );
      if (_isSuggestionsStale(epoch, cancelToken, trimmed)) {
        return;
      }

      _emitSafe(
        state.copyWith(
          suggestionsStatus: result.isEmpty
              ? SearchSuggestionsStatus.empty
              : SearchSuggestionsStatus.loaded,
          suggestions: result,
          clearSuggestionsError: true,
        ),
      );
    } catch (error, stackTrace) {
      if (_isSuggestionsStale(epoch, cancelToken, trimmed)) {
        return;
      }
      final failure = AppFailureMapper.mapError(error, stackTrace);
      if (failure.code == 'REQUEST_CANCELLED') {
        return;
      }
      _emitSafe(
        state.copyWith(
          suggestionsStatus: _mapSuggestionsFailureStatus(failure),
          suggestionsError: failure,
        ),
      );
    } finally {
      if (identical(_suggestionsCancelToken, cancelToken)) {
        _suggestionsCancelToken = null;
      }
    }
  }

  /// Loads page 1 for [category], cancelling any older in-flight search for
  /// that category and preserving isolation across tabs.
  Future<void> searchCategory(
    SearchEntityType category, {
    String? query,
    bool forceRefresh = false,
  }) async {
    final trimmed = (query ?? state.query).trim();
    if (trimmed.isEmpty) {
      return;
    }

    final existingState = _categoryStateFor(category);
    final requestKey = '$trimmed::1';
    if (!forceRefresh &&
        _inFlightCategoryRequests[category] != null &&
        _inFlightCategoryKeys[category] == requestKey) {
      return _inFlightCategoryRequests[category]!;
    }
    if (!forceRefresh &&
        existingState.query == trimmed &&
        (existingState.status == SearchResultsStatus.loaded ||
            existingState.status == SearchResultsStatus.empty)) {
      return;
    }

    return _runCategoryPageLoad(
      category: category,
      query: trimmed,
      page: 1,
      isRefresh: existingState.query == trimmed && existingState.hasItems,
      isLoadMore: false,
    );
  }

  /// Loads the next 1-indexed page for [category], preventing duplicate calls
  /// when a load is already in progress or all items are loaded.
  Future<void> loadNextPage(SearchEntityType category) {
    final catState = _categoryStateFor(category);
    final trimmed = catState.query.trim();
    if (trimmed.isEmpty ||
        !catState.hasMore ||
        catState.isLoading ||
        catState.isLoadingMore ||
        catState.isRefreshing) {
      return Future<void>.value();
    }

    final nextPage = catState.currentPage + 1;
    final requestKey = '$trimmed::$nextPage';
    if (_inFlightCategoryRequests[category] != null &&
        _inFlightCategoryKeys[category] == requestKey) {
      return _inFlightCategoryRequests[category]!;
    }

    return _runCategoryPageLoad(
      category: category,
      query: trimmed,
      page: nextPage,
      isRefresh: false,
      isLoadMore: true,
    );
  }

  /// Refreshes the active category (or all searched categories) preserving
  /// visible results while reloading.
  Future<void> refreshResults({SearchEntityType? category}) {
    final target = category ?? state.activeCategory;
    final trimmed = state.query.trim();
    if (trimmed.isEmpty) {
      return Future<void>.value();
    }
    return _runCategoryPageLoad(
      category: target,
      query: trimmed,
      page: 1,
      isRefresh: _categoryStateFor(target).hasItems,
      isLoadMore: false,
    );
  }

  /// Retries the latest failed category search or pagination request.
  Future<void> retryCategory(SearchEntityType category) {
    final catState = _categoryStateFor(category);
    if (catState.hasItems && catState.hasMore) {
      return loadNextPage(category);
    }
    return refreshResults(category: category);
  }

  Future<void> _runCategoryPageLoad({
    required SearchEntityType category,
    required String query,
    required int page,
    required bool isRefresh,
    required bool isLoadMore,
  }) {
    if (!isLoadMore) {
      _cancelCategoryRequest(category);
    }
    final epoch = (_categoryEpochs[category] ?? 0) + 1;
    _categoryEpochs[category] = epoch;
    final cancelToken = CancelToken();
    _categoryCancelTokens[category] = cancelToken;

    final requestKey = '$query::$page';
    late final Future<void> future;

    future = () async {
      final previous = _categoryStateFor(category);
      _emitCategoryState(
        category,
        previous.copyWith(
          query: query,
          status: isLoadMore || isRefresh
              ? previous.status
              : SearchResultsStatus.loading,
          isRefreshing: isRefresh,
          isLoadingMore: isLoadMore,
          clearError: true,
        ),
      );

      try {
        switch (category) {
          case SearchEntityType.songs:
            final response = await _searchRepository.searchSongs(
              query: query,
              page: page,
              pageSize: defaultPageSize,
              cancelToken: cancelToken,
            );
            if (_isCategoryStale(category, epoch, cancelToken, query)) {
              return;
            }
            _applyPageResponse<NormalizedSong>(
              category: category,
              current: state.songsState,
              response: response,
              query: query,
              requestedPage: page,
              append: isLoadMore,
              idSelector: (s) => s.id,
              assign: (next) => _emitSafe(state.copyWith(songsState: next)),
            );
          case SearchEntityType.albums:
            final response = await _searchRepository.searchAlbums(
              query: query,
              page: page,
              pageSize: defaultPageSize,
              cancelToken: cancelToken,
            );
            if (_isCategoryStale(category, epoch, cancelToken, query)) {
              return;
            }
            _applyPageResponse<NormalizedAlbum>(
              category: category,
              current: state.albumsState,
              response: response,
              query: query,
              requestedPage: page,
              append: isLoadMore,
              idSelector: (a) => a.id,
              assign: (next) => _emitSafe(state.copyWith(albumsState: next)),
            );
          case SearchEntityType.artists:
            final response = await _searchRepository.searchArtists(
              query: query,
              page: page,
              pageSize: defaultPageSize,
              cancelToken: cancelToken,
            );
            if (_isCategoryStale(category, epoch, cancelToken, query)) {
              return;
            }
            _applyPageResponse<NormalizedArtist>(
              category: category,
              current: state.artistsState,
              response: response,
              query: query,
              requestedPage: page,
              append: isLoadMore,
              idSelector: (a) => a.id,
              assign: (next) => _emitSafe(state.copyWith(artistsState: next)),
            );
          case SearchEntityType.playlists:
            final response = await _searchRepository.searchPlaylists(
              query: query,
              page: page,
              pageSize: defaultPageSize,
              cancelToken: cancelToken,
            );
            if (_isCategoryStale(category, epoch, cancelToken, query)) {
              return;
            }
            _applyPageResponse<NormalizedPlaylist>(
              category: category,
              current: state.playlistsState,
              response: response,
              query: query,
              requestedPage: page,
              append: isLoadMore,
              idSelector: (p) => p.id,
              assign: (next) => _emitSafe(state.copyWith(playlistsState: next)),
            );
        }
      } catch (error, stackTrace) {
        if (_isCategoryStale(category, epoch, cancelToken, query)) {
          return;
        }
        final failure = AppFailureMapper.mapError(error, stackTrace);
        if (failure.code == 'REQUEST_CANCELLED') {
          return;
        }

        final latest = _categoryStateFor(category);
        final nextStatus = latest.hasItems
            ? latest.status
            : _mapResultsFailureStatus(failure);
        _emitCategoryState(
          category,
          latest.copyWith(
            status: nextStatus,
            isRefreshing: false,
            isLoadingMore: false,
            error: failure,
          ),
        );
      } finally {
        if (identical(_categoryCancelTokens[category], cancelToken)) {
          _categoryCancelTokens.remove(category);
        }
        if (identical(_inFlightCategoryRequests[category], future)) {
          _inFlightCategoryRequests.remove(category);
          _inFlightCategoryKeys.remove(category);
        }
      }
    }();

    _inFlightCategoryRequests[category] = future;
    _inFlightCategoryKeys[category] = requestKey;
    return future;
  }

  void _applyPageResponse<T>({
    required SearchEntityType category,
    required SearchCategoryState<T> current,
    required PaginatedResponse<T> response,
    required String query,
    required int requestedPage,
    required bool append,
    required String Function(T item) idSelector,
    required void Function(SearchCategoryState<T> next) assign,
  }) {
    final filteredResponseItems = _filterExplicitItems<T>(response.items);
    final List<T> merged;
    if (append) {
      final seen = <String>{for (final item in current.items) idSelector(item)};
      merged = <T>[
        ...current.items,
        for (final item in filteredResponseItems)
          if (seen.add(idSelector(item))) item,
      ];
    } else {
      merged = filteredResponseItems;
    }

    final totalCount = response.total ?? current.total;
    final hasMore =
        response.items.isNotEmpty &&
        (response.hasMore ||
            (totalCount != null && merged.length < totalCount));

    assign(
      current.copyWith(
        query: query,
        items: merged,
        currentPage: response.page ?? requestedPage,
        pageSize: response.pageSize ?? defaultPageSize,
        total: totalCount,
        hasMore: hasMore,
        status: merged.isEmpty
            ? SearchResultsStatus.empty
            : SearchResultsStatus.loaded,
        isRefreshing: false,
        isLoadingMore: false,
        clearError: true,
      ),
    );
  }

  /// Loads recent searches from backend `preferences.recommendation_notes` via
  /// `GET /api/auth/preferences/`. Falls back gracefully when unauthenticated
  /// or offline.
  Future<void> loadRecentSearches() async {
    final accountRepo = _accountRepository;
    if (accountRepo == null || _authCubit?.state is AuthUnauthenticated) {
      return;
    }
    _emitSafe(state.copyWith(isLoadingRecentSearches: true));
    try {
      final prefs = await accountRepo.getPreferences();
      if (isClosed) {
        return;
      }
      _cachedRecommendationNotes = prefs.recommendationNotes;
      final remoteList = prefs.recommendationNotes?.recentSearches;
      if (remoteList != null) {
        final cleaned = _dedupeTerms(remoteList);
        _emitSafe(
          state.copyWith(
            recentSearches: cleaned,
            isLoadingRecentSearches: false,
          ),
        );
        await _persistLocalRecentSearches(cleaned);
        return;
      }
      _emitSafe(state.copyWith(isLoadingRecentSearches: false));
    } catch (_) {
      if (!isClosed) {
        _emitSafe(state.copyWith(isLoadingRecentSearches: false));
      }
    }
  }

  /// Removes a single entry from recent searches and syncs via
  /// `PATCH /api/auth/preferences/` when authenticated.
  Future<void> removeRecentSearch(String term) async {
    final normalized = term.trim().toLowerCase();
    final updated = state.recentSearches
        .where((item) => item.trim().toLowerCase() != normalized)
        .toList(growable: false);
    _emitSafe(state.copyWith(recentSearches: updated));
    await _persistRecentSearchesEverywhere(updated);
  }

  /// Clears all recent searches locally and via `PATCH /api/auth/preferences/`.
  Future<void> clearRecentSearches() async {
    _emitSafe(state.copyWith(recentSearches: const <String>[]));
    await _persistRecentSearchesEverywhere(const <String>[], lastQuery: '');
  }

  Future<void> _recordRecentSearch(String query) async {
    final updated = _dedupeTerms(<String>[query, ...state.recentSearches]);
    _emitSafe(state.copyWith(recentSearches: updated));
    await _persistRecentSearchesEverywhere(updated, lastQuery: query);
  }

  Future<void> _persistRecentSearchesEverywhere(
    List<String> searches, {
    String? lastQuery,
  }) async {
    await _persistLocalRecentSearches(searches);

    final accountRepo = _accountRepository;
    if (accountRepo == null || _authCubit?.state is AuthUnauthenticated) {
      return;
    }

    try {
      final existingNotes = _cachedRecommendationNotes;
      final nextNotes = RecommendationNotes(
        recentSearches: searches,
        preferredGenres: existingNotes?.preferredGenres,
        preferredMoods: existingNotes?.preferredMoods,
        lastSearchQuery: lastQuery ?? existingNotes?.lastSearchQuery,
        extra: existingNotes?.extra ?? const <String, dynamic>{},
      );
      final updatedPrefs = await accountRepo.updatePreferences(
        UpdatePreferencesRequest(recommendationNotes: nextNotes),
      );
      _cachedRecommendationNotes =
          updatedPrefs.recommendationNotes ?? nextNotes;
    } catch (_) {
      // Best-effort preferences sync; search results must remain unaffected.
    }
  }

  Future<void> _persistLocalRecentSearches(List<String> searches) async {
    try {
      await _preferencesStorage?.writeString(
        _recentSearchesStorageKey,
        jsonEncode(searches),
      );
    } catch (_) {}
  }

  List<String> _dedupeTerms(List<String> raw) {
    final seen = <String>{};
    final result = <String>[];
    for (final item in raw) {
      final trimmed = item.trim();
      if (trimmed.isEmpty) continue;
      if (seen.add(trimmed.toLowerCase())) {
        result.add(trimmed);
        if (result.length >= maxRecentSearches) {
          break;
        }
      }
    }
    return result;
  }

  /// Plays a searched song via [PlayerBloc], keeping the loaded songs list as
  /// active queue context.
  void playSongResult(NormalizedSong song, {int? index}) {
    final bloc = _playerBloc;
    if (bloc == null) {
      return;
    }
    final songs = state.songsState.items;
    if (songs.isNotEmpty) {
      final queue = songs
          .map((s) => QueueItem.fromNormalizedSong(s, sourceContext: 'search'))
          .toList(growable: false);
      final resolvedIdx =
          index ??
          queue.indexWhere((q) => q.providerId == song.effectiveProviderId);
      bloc.add(
        SetQueueRequested(
          queue: queue,
          initialIndex: resolvedIdx >= 0 ? resolvedIdx : 0,
          autoPlay: true,
          sourceContext: 'search',
        ),
      );
      return;
    }

    bloc.add(
      PlayTrackRequested(
        track: QueueItem.fromNormalizedSong(song, sourceContext: 'search'),
        sourceContext: 'search',
      ),
    );
  }

  /// Adds a searched song to the active queue (or plays it next).
  void addSongToQueue(NormalizedSong song, {bool playNext = false}) {
    _playerBloc?.add(
      AddToQueueRequested(
        QueueItem.fromNormalizedSong(song, sourceContext: 'search'),
        playNext: playNext,
      ),
    );
  }

  SearchCategoryState<dynamic> _categoryStateFor(SearchEntityType category) =>
      state.stateForCategory(category);

  void _emitCategoryState(
    SearchEntityType category,
    SearchCategoryState<dynamic> next,
  ) {
    switch (category) {
      case SearchEntityType.songs:
        _emitSafe(
          state.copyWith(
            songsState: next as SearchCategoryState<NormalizedSong>,
          ),
        );
      case SearchEntityType.albums:
        _emitSafe(
          state.copyWith(
            albumsState: next as SearchCategoryState<NormalizedAlbum>,
          ),
        );
      case SearchEntityType.artists:
        _emitSafe(
          state.copyWith(
            artistsState: next as SearchCategoryState<NormalizedArtist>,
          ),
        );
      case SearchEntityType.playlists:
        _emitSafe(
          state.copyWith(
            playlistsState: next as SearchCategoryState<NormalizedPlaylist>,
          ),
        );
    }
  }

  List<T> _filterExplicitItems<T>(List<T> items) {
    if (_explicitContentEnabled) {
      return items;
    }
    return items
        .where((item) {
          if (item is NormalizedSong) {
            return item.explicit != true;
          }
          if (item is NormalizedAlbum) {
            return item.explicit != true;
          }
          return true;
        })
        .toList(growable: false);
  }

  static SearchSuggestionsStatus _mapSuggestionsFailureStatus(
    AppFailure failure,
  ) {
    if (failure is AuthenticationFailure) {
      return SearchSuggestionsStatus.unauthenticated;
    }
    if (failure is RateLimitFailure) {
      return SearchSuggestionsStatus.rateLimited;
    }
    if (failure is NetworkFailure) {
      return SearchSuggestionsStatus.offline;
    }
    return SearchSuggestionsStatus.error;
  }

  static SearchResultsStatus _mapResultsFailureStatus(AppFailure failure) {
    if (failure is AuthenticationFailure) {
      return SearchResultsStatus.unauthenticated;
    }
    if (failure is RateLimitFailure) {
      return SearchResultsStatus.rateLimited;
    }
    if (failure is ValidationFailure) {
      return SearchResultsStatus.validationError;
    }
    if (failure is NetworkFailure) {
      return SearchResultsStatus.offline;
    }
    return SearchResultsStatus.error;
  }

  bool _isSuggestionsStale(int epoch, CancelToken token, String expectedQuery) {
    return isClosed ||
        epoch != _suggestionsEpoch ||
        token.isCancelled ||
        state.query.trim() != expectedQuery;
  }

  bool _isCategoryStale(
    SearchEntityType category,
    int epoch,
    CancelToken token,
    String expectedQuery,
  ) {
    return isClosed ||
        epoch != (_categoryEpochs[category] ?? 0) ||
        token.isCancelled ||
        state.query.trim() != expectedQuery;
  }

  void _cancelSuggestionsRequest() {
    _suggestionsEpoch++;
    if (_suggestionsCancelToken != null &&
        !_suggestionsCancelToken!.isCancelled) {
      _suggestionsCancelToken!.cancel('Superseded by newer search query.');
    }
    _suggestionsCancelToken = null;
  }

  void _cancelCategoryRequest(SearchEntityType category) {
    _categoryEpochs[category] = (_categoryEpochs[category] ?? 0) + 1;
    final token = _categoryCancelTokens.remove(category);
    if (token != null && !token.isCancelled) {
      token.cancel('Superseded by newer search query.');
    }
    _inFlightCategoryRequests.remove(category);
    _inFlightCategoryKeys.remove(category);
  }

  void _cancelDebounceAndRequests() {
    _debounceTimer?.cancel();
    _debounceTimer = null;
    _cancelSuggestionsRequest();
    for (final category in SearchEntityType.values) {
      _cancelCategoryRequest(category);
    }
  }

  void _emitSafe(SearchState nextState) {
    if (!isClosed) {
      emit(nextState);
    }
  }

  @override
  Future<void> close() async {
    _cancelDebounceAndRequests();
    await _authSubscription?.cancel();
    _authSubscription = null;
    return super.close();
  }
}
