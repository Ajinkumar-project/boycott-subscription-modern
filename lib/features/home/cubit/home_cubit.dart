import 'dart:async';

import 'package:boycott_subscription/core/constants/api_constants.dart';
import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/errors/app_failure_mapper.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_cubit.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_state.dart';
import 'package:boycott_subscription/features/history/models/history_models.dart';
import 'package:boycott_subscription/features/home/cubit/home_state.dart';
import 'package:boycott_subscription/features/home/models/home_models.dart';
import 'package:boycott_subscription/features/home/repositories/home_repository.dart';
import 'package:boycott_subscription/features/home/services/home_cache_storage.dart';
import 'package:boycott_subscription/features/playback/bloc/player_bloc.dart';
import 'package:boycott_subscription/features/playback/bloc/player_event.dart';
import 'package:boycott_subscription/features/playback/models/queue_item.dart';
import 'package:boycott_subscription/features/recommendations/models/recommendation_models.dart';
import 'package:dio/dio.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// State manager for the authenticated personalized Home feed (`/api/home/`),
/// Browse modules (`/api/discover/browse/`), Trending (`/api/discover/trending/`),
/// and language-filtered Charts (`/api/discover/charts/`).
class HomeCubit extends Cubit<HomeState> {
  HomeCubit({
    required HomeRepository homeRepository,
    HomeCacheStorage? cacheStorage,
    AuthCubit? authCubit,
    PlayerBloc? playerBloc,
    DateTime Function()? clock,
  }) : _homeRepository = homeRepository,
       _cacheStorage = cacheStorage,
       _authCubit = authCubit,
       _playerBloc = playerBloc,
       _clock = clock ?? DateTime.now,
       super(const HomeState.initial()) {
    _bindAuthLifecycle();
  }

  final HomeRepository _homeRepository;
  final HomeCacheStorage? _cacheStorage;
  final AuthCubit? _authCubit;
  final PlayerBloc? _playerBloc;
  final DateTime Function() _clock;

  StreamSubscription<AuthState>? _authSubscription;

  int _homeEpoch = 0;
  int _discoverEpoch = 0;
  CancelToken? _homeCancelToken;
  CancelToken? _discoverCancelToken;
  Future<void>? _inFlightHomeLoad;
  String? _inFlightHomeLanguage;
  Future<void>? _inFlightDiscoverLoad;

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
      } else if (authState is AuthAuthenticated &&
          (state.status == HomeStatus.unauthenticated ||
              state.status == HomeStatus.initial)) {
        unawaited(loadInitial(language: state.selectedLanguage));
      }
    });
  }

  Future<void> _handleSignedOut() async {
    _cancelHomeRequest();
    _cancelDiscoverRequest();
    _homeEpoch++;
    _discoverEpoch++;
    await _cacheStorage?.clear();
    if (!isClosed) {
      emit(
        HomeState(
          status: HomeStatus.unauthenticated,
          error: const AuthenticationFailure(
            message: 'Sign in to load your personalized home feed.',
            code: ApiErrorCodes.unauthorized,
            statusCode: 401,
          ),
        ),
      );
    }
  }

  /// Loads initial Home content once, preserving any non-sensitive cached
  /// content when offline and preventing duplicate requests across rebuilds.
  Future<void> loadInitial({
    String? language,
    bool includeDiscovery = false,
  }) async {
    final normalizedLang = _normalizeLanguage(language);

    if (_inFlightHomeLoad != null && _inFlightHomeLanguage == normalizedLang) {
      return _inFlightHomeLoad!;
    }

    if (!state.isFromCache &&
        (state.status == HomeStatus.loaded ||
            state.status == HomeStatus.empty) &&
        normalizedLang == _normalizeLanguage(state.selectedLanguage)) {
      if (includeDiscovery &&
          state.trendingItems.isEmpty &&
          state.chartItems.isEmpty &&
          state.discoverBrowse == null) {
        await loadDiscovery(language: normalizedLang);
      }
      return;
    }

    return _executeHomeLoad(
      language: normalizedLang,
      forceRefresh: false,
      includeDiscovery: includeDiscovery,
    );
  }

  /// Refreshes Home (and optionally Discovery) without discarding existing
  /// content while the request is in flight or if the refresh fails.
  Future<void> refresh({bool includeDiscovery = false}) {
    return _executeHomeLoad(
      language: _normalizeLanguage(state.selectedLanguage),
      forceRefresh: true,
      includeDiscovery: includeDiscovery,
    );
  }

  /// Switches the active language and loads updated Home and Chart content.
  Future<void> selectLanguage(
    String language, {
    bool includeDiscovery = false,
  }) async {
    final normalized = _normalizeLanguage(language);
    if (normalized == null) {
      return;
    }
    if (!state.isFromCache &&
        normalized == _normalizeLanguage(state.selectedLanguage) &&
        state.status == HomeStatus.loaded &&
        _inFlightHomeLoad == null) {
      return;
    }
    await _executeHomeLoad(
      language: normalized,
      forceRefresh: true,
      includeDiscovery: includeDiscovery,
    );
  }

  Future<void> _executeHomeLoad({
    required String? language,
    required bool forceRefresh,
    required bool includeDiscovery,
  }) {
    if (_inFlightHomeLoad != null && _inFlightHomeLanguage == language) {
      return _inFlightHomeLoad!;
    }

    final authState = _authCubit?.state;
    if (authState is AuthUnauthenticated) {
      _emitSafe(
        HomeState(
          status: HomeStatus.unauthenticated,
          error: const AuthenticationFailure(
            message: 'Sign in to load your personalized home feed.',
            code: ApiErrorCodes.unauthorized,
            statusCode: 401,
          ),
        ),
      );
      return Future<void>.value();
    }

    _cancelHomeRequest();
    final epoch = ++_homeEpoch;
    final cancelToken = CancelToken();
    _homeCancelToken = cancelToken;
    _inFlightHomeLanguage = language;

    late final Future<void> future;
    future = () async {
      try {
        HomeState workingState = state;
        if (!forceRefresh && !workingState.hasContent) {
          final cached = await _cacheStorage?.loadSnapshot();
          if (_isHomeStale(epoch, cancelToken)) {
            return;
          }
          if (cached != null &&
              cached.hasAnyContent &&
              cached.homeFeed != null) {
            workingState = _applyCachedSnapshot(workingState, cached);
          }
        }

        final keepContent = workingState.hasContent;
        _emitSafe(
          workingState.copyWith(
            status: keepContent ? workingState.status : HomeStatus.loading,
            isRefreshing: keepContent,
            selectedLanguage: language ?? workingState.selectedLanguage,
            clearError: true,
          ),
        );

        final response = await _homeRepository.getHomeFeed(
          language: language,
          cancelToken: cancelToken,
        );
        if (_isHomeStale(epoch, cancelToken)) {
          return;
        }

        final resolvedLanguage = response.language ?? language;
        final updatedAt = _clock().toUtc();
        final nextState = workingState.copyWith(
          status: _hasFeedContent(response)
              ? HomeStatus.loaded
              : HomeStatus.empty,
          isRefreshing: false,
          selectedLanguage: resolvedLanguage,
          supportedLanguages: response.supportedLanguages,
          browse: response.browse,
          personalized: response.personalized,
          isFromCache: false,
          lastUpdatedAt: updatedAt,
          clearError: true,
        );

        _emitSafe(nextState);
        await _persistCacheFromState(nextState);

        if (includeDiscovery && !_isHomeStale(epoch, cancelToken)) {
          await loadDiscovery(
            language: resolvedLanguage,
            forceRefresh: forceRefresh,
          );
        }
      } catch (error, stackTrace) {
        if (_isHomeStale(epoch, cancelToken)) {
          return;
        }
        final failure = AppFailureMapper.mapError(error, stackTrace);
        if (failure.code == 'REQUEST_CANCELLED') {
          return;
        }

        if (failure is AuthenticationFailure) {
          await _cacheStorage?.clear();
          if (_isHomeStale(epoch, cancelToken)) {
            return;
          }
          _emitSafe(
            HomeState(
              status: HomeStatus.unauthenticated,
              selectedLanguage: language ?? state.selectedLanguage,
              error: failure,
            ),
          );
          return;
        }

        final fallbackStatus = failure is NetworkFailure
            ? HomeStatus.offline
            : (state.hasContent ? HomeStatus.loaded : HomeStatus.error);
        _emitSafe(
          state.copyWith(
            status: state.hasContent && failure is! NetworkFailure
                ? state.status
                : fallbackStatus,
            isRefreshing: false,
            error: failure,
          ),
        );
      } finally {
        if (identical(_homeCancelToken, cancelToken)) {
          _homeCancelToken = null;
        }
        if (identical(_inFlightHomeLoad, future)) {
          _inFlightHomeLoad = null;
          _inFlightHomeLanguage = null;
        }
      }
    }();

    _inFlightHomeLoad = future;
    return future;
  }

  /// Loads browse categories (`/api/discover/browse/`), trending content
  /// (`/api/discover/trending/`), and language charts (`/api/discover/charts/`).
  Future<void> loadDiscovery({String? language, bool forceRefresh = false}) {
    final targetLanguage =
        _normalizeLanguage(language) ??
        _normalizeLanguage(state.selectedLanguage);

    if (!forceRefresh && _inFlightDiscoverLoad != null) {
      return _inFlightDiscoverLoad!;
    }

    if (_authCubit?.state is AuthUnauthenticated) {
      return Future<void>.value();
    }

    _cancelDiscoverRequest();
    final epoch = ++_discoverEpoch;
    final cancelToken = CancelToken();
    _discoverCancelToken = cancelToken;

    late final Future<void> future;
    future = () async {
      _emitSafe(
        state.copyWith(isDiscoverLoading: true, clearDiscoverError: true),
      );
      try {
        final results = await Future.wait<dynamic>(<Future<dynamic>>[
          _homeRepository.getBrowseModules(
            language: targetLanguage,
            cancelToken: cancelToken,
          ),
          _homeRepository.getTrending(
            language: targetLanguage,
            cancelToken: cancelToken,
          ),
          _homeRepository.getCharts(
            language: targetLanguage,
            cancelToken: cancelToken,
          ),
        ]);
        if (_isDiscoverStale(epoch, cancelToken)) {
          return;
        }

        final browseResponse = results[0] as DiscoverBrowseResponse;
        final trendingResponse = results[1] as DiscoverListResponse;
        final chartsResponse = results[2] as DiscoverListResponse;

        final nextState = state.copyWith(
          status:
              (state.status == HomeStatus.initial ||
                  state.status == HomeStatus.loading ||
                  state.status == HomeStatus.empty)
              ? HomeStatus.loaded
              : state.status,
          isDiscoverLoading: false,
          selectedLanguage:
              browseResponse.language ??
              chartsResponse.language ??
              targetLanguage ??
              state.selectedLanguage,
          discoverBrowse: browseResponse.browse,
          trendingItems: trendingResponse.results,
          chartItems: chartsResponse.results,
          isFromCache: false,
          lastUpdatedAt: _clock().toUtc(),
          clearDiscoverError: true,
        );

        _emitSafe(nextState);
        await _persistCacheFromState(nextState);
      } catch (error, stackTrace) {
        if (_isDiscoverStale(epoch, cancelToken)) {
          return;
        }
        final failure = AppFailureMapper.mapError(error, stackTrace);
        if (failure.code == 'REQUEST_CANCELLED') {
          return;
        }
        _emitSafe(
          state.copyWith(isDiscoverLoading: false, discoverError: failure),
        );
      } finally {
        if (identical(_discoverCancelToken, cancelToken)) {
          _discoverCancelToken = null;
        }
        if (identical(_inFlightDiscoverLoad, future)) {
          _inFlightDiscoverLoad = null;
        }
      }
    }();

    _inFlightDiscoverLoad = future;
    return future;
  }

  /// Loads only `/api/discover/trending/`.
  Future<void> loadTrending({String? language}) async {
    final targetLanguage =
        _normalizeLanguage(language) ??
        _normalizeLanguage(state.selectedLanguage);
    final epoch = ++_discoverEpoch;
    final cancelToken = CancelToken();
    _discoverCancelToken = cancelToken;

    _emitSafe(
      state.copyWith(isDiscoverLoading: true, clearDiscoverError: true),
    );
    try {
      final response = await _homeRepository.getTrending(
        language: targetLanguage,
        cancelToken: cancelToken,
      );
      if (_isDiscoverStale(epoch, cancelToken)) {
        return;
      }
      final nextState = state.copyWith(
        isDiscoverLoading: false,
        trendingItems: response.results,
        clearDiscoverError: true,
      );
      _emitSafe(nextState);
      await _persistCacheFromState(nextState);
    } catch (error, stackTrace) {
      if (_isDiscoverStale(epoch, cancelToken)) {
        return;
      }
      final failure = AppFailureMapper.mapError(error, stackTrace);
      if (failure.code == 'REQUEST_CANCELLED') {
        return;
      }
      _emitSafe(
        state.copyWith(isDiscoverLoading: false, discoverError: failure),
      );
    } finally {
      if (identical(_discoverCancelToken, cancelToken)) {
        _discoverCancelToken = null;
      }
    }
  }

  /// Loads only `/api/discover/charts/`.
  Future<void> loadCharts({String? language}) async {
    final targetLanguage =
        _normalizeLanguage(language) ??
        _normalizeLanguage(state.selectedLanguage);
    final epoch = ++_discoverEpoch;
    final cancelToken = CancelToken();
    _discoverCancelToken = cancelToken;

    _emitSafe(
      state.copyWith(isDiscoverLoading: true, clearDiscoverError: true),
    );
    try {
      final response = await _homeRepository.getCharts(
        language: targetLanguage,
        cancelToken: cancelToken,
      );
      if (_isDiscoverStale(epoch, cancelToken)) {
        return;
      }
      final nextState = state.copyWith(
        isDiscoverLoading: false,
        chartItems: response.results,
        selectedLanguage: response.language ?? targetLanguage,
        clearDiscoverError: true,
      );
      _emitSafe(nextState);
      await _persistCacheFromState(nextState);
    } catch (error, stackTrace) {
      if (_isDiscoverStale(epoch, cancelToken)) {
        return;
      }
      final failure = AppFailureMapper.mapError(error, stackTrace);
      if (failure.code == 'REQUEST_CANCELLED') {
        return;
      }
      _emitSafe(
        state.copyWith(isDiscoverLoading: false, discoverError: failure),
      );
    } finally {
      if (identical(_discoverCancelToken, cancelToken)) {
        _discoverCancelToken = null;
      }
    }
  }

  /// Plays a song (and optionally its surrounding shelf) via [PlayerBloc].
  void playSong(
    NormalizedSong song, {
    List<NormalizedSong>? queueSongs,
    String sourceContext = 'home',
  }) {
    final bloc = _playerBloc;
    if (bloc == null) {
      return;
    }

    if (queueSongs != null && queueSongs.isNotEmpty) {
      final queue = queueSongs
          .map(
            (entry) => QueueItem.fromNormalizedSong(
              entry,
              sourceContext: sourceContext,
            ),
          )
          .toList(growable: false);
      final targetIndex = queue.indexWhere(
        (entry) => entry.providerId == song.effectiveProviderId,
      );
      bloc.add(
        SetQueueRequested(
          queue: queue,
          initialIndex: targetIndex >= 0 ? targetIndex : 0,
          autoPlay: true,
          sourceContext: sourceContext,
        ),
      );
      return;
    }

    bloc.add(
      PlayTrackRequested(
        track: QueueItem.fromNormalizedSong(song, sourceContext: sourceContext),
        sourceContext: sourceContext,
      ),
    );
  }

  /// Plays a recommended track from `personalized.recommended_for_you` via
  /// [PlayerBloc], preserving the shelf as queue context.
  void playRecommendedTrack(
    RecommendedTrack track, {
    List<RecommendedTrack>? contextTracks,
  }) {
    final sourceTracks = contextTracks ?? state.recommendedTracks;
    playSong(
      track.song,
      queueSongs: sourceTracks.map((t) => t.song).toList(growable: false),
      sourceContext: 'home_recommended',
    );
  }

  /// Plays a recently played entry from `personalized.recently_played` via
  /// [PlayerBloc], preserving the shelf as queue context.
  void playRecentlyPlayed(
    HistoryTrackEntry entry, {
    List<HistoryTrackEntry>? contextTracks,
  }) {
    final sourceTracks = contextTracks ?? state.recentlyPlayed;
    playSong(
      entry.song,
      queueSongs: sourceTracks.map((e) => e.song).toList(growable: false),
      sourceContext: 'home_recently_played',
    );
  }

  /// Appends or inserts a track next in the [PlayerBloc] queue.
  void addSongToQueue(
    NormalizedSong song, {
    bool playNext = false,
    String sourceContext = 'home',
  }) {
    _playerBloc?.add(
      AddToQueueRequested(
        QueueItem.fromNormalizedSong(song, sourceContext: sourceContext),
        playNext: playNext,
      ),
    );
  }

  HomeState _applyCachedSnapshot(HomeState current, HomeCacheSnapshot cached) {
    final feed = cached.homeFeed;
    return current.copyWith(
      status: HomeStatus.loaded,
      selectedLanguage: cached.language ?? feed?.language,
      supportedLanguages:
          feed?.supportedLanguages ?? current.supportedLanguages,
      browse: feed?.browse ?? current.browse,
      personalized: feed?.personalized ?? current.personalized,
      discoverBrowse: cached.discoverBrowse ?? current.discoverBrowse,
      trendingItems: cached.trending,
      chartItems: cached.charts,
      isFromCache: true,
      lastUpdatedAt: cached.cachedAt,
    );
  }

  Future<void> _persistCacheFromState(HomeState target) async {
    final storage = _cacheStorage;
    if (storage == null || !target.hasContent) {
      return;
    }
    try {
      await storage.saveSnapshot(
        HomeCacheSnapshot(
          homeFeed: HomeFeedResponse(
            language: target.selectedLanguage,
            supportedLanguages: target.supportedLanguages,
            browse: target.browse,
            personalized: target.personalized,
          ),
          discoverBrowse: target.discoverBrowse,
          trending: target.trendingItems,
          charts: target.chartItems,
          language: target.selectedLanguage,
          cachedAt: target.lastUpdatedAt ?? _clock().toUtc(),
        ),
      );
    } catch (_) {
      // Cache persistence is best-effort and must not fail home loading.
    }
  }

  static bool _hasFeedContent(HomeFeedResponse response) {
    final b = response.browse;
    final p = response.personalized;
    return b.newTrending.isNotEmpty ||
        b.charts.isNotEmpty ||
        b.topPlaylists.isNotEmpty ||
        b.newAlbums.isNotEmpty ||
        b.browseDiscover.isNotEmpty ||
        p.recentlyPlayed.isNotEmpty ||
        p.recommendedForYou.isNotEmpty ||
        p.favoriteArtists.isNotEmpty ||
        p.userPlaylists.isNotEmpty;
  }

  static String? _normalizeLanguage(String? language) {
    final trimmed = language?.trim();
    if (trimmed == null || trimmed.isEmpty) {
      return null;
    }
    return trimmed;
  }

  bool _isHomeStale(int epoch, CancelToken token) =>
      isClosed || epoch != _homeEpoch || token.isCancelled;

  bool _isDiscoverStale(int epoch, CancelToken token) =>
      isClosed || epoch != _discoverEpoch || token.isCancelled;

  void _cancelHomeRequest() {
    if (_homeCancelToken != null && !_homeCancelToken!.isCancelled) {
      _homeCancelToken!.cancel('Superseded by newer home request.');
    }
    _homeCancelToken = null;
  }

  void _cancelDiscoverRequest() {
    if (_discoverCancelToken != null && !_discoverCancelToken!.isCancelled) {
      _discoverCancelToken!.cancel('Superseded by newer discovery request.');
    }
    _discoverCancelToken = null;
  }

  void _emitSafe(HomeState nextState) {
    if (!isClosed) {
      emit(nextState);
    }
  }

  @override
  Future<void> close() async {
    _homeEpoch++;
    _discoverEpoch++;
    _cancelHomeRequest();
    _cancelDiscoverRequest();
    await _authSubscription?.cancel();
    _authSubscription = null;
    return super.close();
  }
}
