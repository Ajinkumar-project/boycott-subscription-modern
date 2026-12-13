import 'dart:async';

import 'package:boycott_subscription/core/constants/api_constants.dart';
import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/errors/app_failure_mapper.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_cubit.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_state.dart';
import 'package:boycott_subscription/features/catalog/utils/catalog_item_helpers.dart';
import 'package:boycott_subscription/features/playback/bloc/player_bloc.dart';
import 'package:boycott_subscription/features/recommendations/cubit/recommendations_state.dart';
import 'package:boycott_subscription/features/recommendations/models/recommendation_models.dart';
import 'package:boycott_subscription/features/recommendations/repositories/recommendations_repository.dart';
import 'package:boycott_subscription/features/recommendations/services/recommendations_cache_storage.dart';
import 'package:dio/dio.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// State manager for personalized recommendations (`/api/recommendations/`),
/// curated mixes (`/api/recommendations/mixes/`), similar songs
/// (`/api/recommendations/similar/<id>/`), recommendation feedback mutations,
/// and [PlayerBloc] playback integration.
class RecommendationsCubit extends Cubit<RecommendationsState> {
  RecommendationsCubit({
    required RecommendationsRepository recommendationsRepository,
    RecommendationsCacheStorage? cacheStorage,
    AuthCubit? authCubit,
    PlayerBloc? playerBloc,
    DateTime Function()? clock,
  }) : _recommendationsRepository = recommendationsRepository,
       _cacheStorage = cacheStorage,
       _authCubit = authCubit,
       _playerBloc = playerBloc,
       _clock = clock ?? DateTime.now,
       _activeUserId = authCubit?.state.user?.id,
       super(const RecommendationsState.initial()) {
    _bindAuthLifecycle();
  }

  final RecommendationsRepository _recommendationsRepository;
  final RecommendationsCacheStorage? _cacheStorage;
  final AuthCubit? _authCubit;
  final PlayerBloc? _playerBloc;
  final DateTime Function() _clock;

  StreamSubscription<AuthState>? _authSubscription;
  int? _activeUserId;
  int _epoch = 0;

  CancelToken? _feedCancelToken;
  CancelToken? _mixesCancelToken;
  CancelToken? _feedbackCancelToken;
  CancelToken? _similarCancelToken;

  Future<void>? _inFlightFeedLoad;
  String? _inFlightFeedLanguage;
  Future<void>? _inFlightMixesLoad;
  Future<void>? _inFlightFeedbackLoad;
  Future<void>? _inFlightSimilarLoad;
  String? _inFlightSimilarSeedId;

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
        return;
      }
      if (authState is AuthAuthenticated) {
        final nextUserId = authState.user.id;
        final userChanged =
            _activeUserId != null && _activeUserId != nextUserId;
        _activeUserId = nextUserId;
        if (userChanged) {
          unawaited(_resetForAccountChange());
        } else if (state.status == RecommendationsStatus.initial ||
            state.status == RecommendationsStatus.unauthenticated) {
          unawaited(loadFeed());
        }
      }
    });
  }

  Future<void> _handleSignedOut() async {
    _activeUserId = null;
    _epoch++;
    _cancelAllRequests();
    await _cacheStorage?.clear();
    if (!isClosed) {
      emit(
        RecommendationsState(
          status: RecommendationsStatus.unauthenticated,
          error: const AuthenticationFailure(
            message: 'Sign in to load personalized recommendations.',
            code: ApiErrorCodes.unauthorized,
            statusCode: 401,
          ),
        ),
      );
    }
  }

  Future<void> _resetForAccountChange() async {
    _epoch++;
    _cancelAllRequests();
    await _cacheStorage?.clear();
    if (!isClosed) {
      emit(const RecommendationsState.initial());
      await loadFeed(forceRefresh: true);
    }
  }

  /// Loads personalized recommendations, curated mixes, and feedback summary
  /// together without duplicating concurrent requests.
  Future<void> loadFeed({String? language, bool forceRefresh = false}) async {
    final normalizedLanguage = _normalizeLanguage(language);
    if (_authCubit?.state is AuthUnauthenticated) {
      _emitUnauthenticated();
      return;
    }
    await Future.wait<void>(<Future<void>>[
      loadRecommendations(
        language: normalizedLanguage,
        forceRefresh: forceRefresh,
      ),
      loadMixes(forceRefresh: forceRefresh),
      loadFeedback(forceRefresh: forceRefresh),
    ]);
  }

  /// Loads `GET /api/recommendations/` optionally filtered by [language].
  Future<void> loadRecommendations({
    String? language,
    bool forceRefresh = false,
  }) {
    final normalizedLanguage = _normalizeLanguage(language);
    if (_inFlightFeedLoad != null &&
        _inFlightFeedLanguage == normalizedLanguage) {
      return _inFlightFeedLoad!;
    }
    if (!forceRefresh &&
        !state.isFromCache &&
        normalizedLanguage == _normalizeLanguage(state.selectedLanguage) &&
        (state.status == RecommendationsStatus.loaded ||
            state.status == RecommendationsStatus.empty)) {
      return Future<void>.value();
    }
    if (_authCubit?.state is AuthUnauthenticated) {
      _emitUnauthenticated();
      return Future<void>.value();
    }

    _cancelToken(_feedCancelToken);
    final epoch = ++_epoch;
    final cancelToken = CancelToken();
    _feedCancelToken = cancelToken;
    _inFlightFeedLanguage = normalizedLanguage;

    late final Future<void> future;
    future = () async {
      try {
        var working = state;
        final expectedUserId = _authCubit?.state.user?.id ?? _activeUserId;
        if (!forceRefresh && !working.hasAnyContent) {
          final cached = await _cacheStorage?.loadSnapshot(
            expectedUserId: expectedUserId,
          );
          if (_isStale(epoch, cancelToken)) {
            return;
          }
          if (cached != null && cached.hasAnyContent) {
            working = working.copyWith(
              status: cached.tracks.isNotEmpty
                  ? RecommendationsStatus.loaded
                  : working.status,
              tracks: cached.tracks,
              mixes: cached.mixes.isNotEmpty ? cached.mixes : working.mixes,
              feedbackSummary:
                  cached.feedbackSummary ?? working.feedbackSummary,
              coldStart: cached.coldStart,
              label: cached.label,
              selectedLanguage: cached.language ?? working.selectedLanguage,
              isFromCache: true,
              lastUpdatedAt: cached.cachedAt,
            );
          }
        }

        final keepContent = working.tracks.isNotEmpty || working.hasAnyContent;
        _emitSafe(
          working.copyWith(
            status: keepContent
                ? working.status
                : RecommendationsStatus.loading,
            isRefreshing: keepContent,
            selectedLanguage: normalizedLanguage,
            clearSelectedLanguage: normalizedLanguage == null,
            clearError: true,
            clearMutationError: true,
          ),
        );

        final response = await _recommendationsRepository.getRecommendations(
          language: normalizedLanguage,
          cancelToken: cancelToken,
        );
        if (_isStale(epoch, cancelToken)) {
          return;
        }

        final dismissed = state.dismissedIds;
        final visibleCount = response.results
            .where((t) => !dismissed.contains(t.song.effectiveProviderId))
            .length;
        final nextState = state.copyWith(
          status: visibleCount == 0
              ? RecommendationsStatus.empty
              : RecommendationsStatus.loaded,
          tracks: response.results,
          coldStart: response.coldStart,
          label: response.label,
          selectedLanguage: normalizedLanguage,
          clearSelectedLanguage: normalizedLanguage == null,
          isRefreshing: false,
          isFromCache: false,
          lastUpdatedAt: _clock().toUtc(),
          clearError: true,
        );
        _emitSafe(nextState);
        await _persistCache(nextState);
      } catch (error, stackTrace) {
        if (_isStale(epoch, cancelToken)) {
          return;
        }
        final failure = AppFailureMapper.mapError(error, stackTrace);
        if (failure.code == 'REQUEST_CANCELLED') {
          return;
        }
        if (failure is AuthenticationFailure) {
          await _cacheStorage?.clear();
          if (_isStale(epoch, cancelToken)) {
            return;
          }
          _emitSafe(
            RecommendationsState(
              status: RecommendationsStatus.unauthenticated,
              error: failure,
            ),
          );
          return;
        }

        final nextStatus = failure is NetworkFailure
            ? RecommendationsStatus.offline
            : (state.hasAnyContent
                  ? state.status
                  : RecommendationsStatus.error);
        _emitSafe(
          state.copyWith(
            status: state.hasAnyContent && failure is! NetworkFailure
                ? state.status
                : nextStatus,
            isRefreshing: false,
            error: failure,
          ),
        );
      } finally {
        if (identical(_feedCancelToken, cancelToken)) {
          _feedCancelToken = null;
        }
        if (identical(_inFlightFeedLoad, future)) {
          _inFlightFeedLoad = null;
          _inFlightFeedLanguage = null;
        }
      }
    }();

    _inFlightFeedLoad = future;
    return future;
  }

  /// Switches recommendation language filter and forces a fresh feed load.
  Future<void> selectLanguage(String? language) {
    return loadRecommendations(language: language, forceRefresh: true);
  }

  /// Loads `GET /api/recommendations/mixes/` (Daily Discovery Mix, Deep Cuts
  /// & Fresh Finds, etc.).
  Future<void> loadMixes({bool forceRefresh = false}) {
    if (_inFlightMixesLoad != null) {
      return _inFlightMixesLoad!;
    }
    if (!forceRefresh && !state.isFromCache && state.mixes.isNotEmpty) {
      return Future<void>.value();
    }
    if (_authCubit?.state is AuthUnauthenticated) {
      return Future<void>.value();
    }

    _cancelToken(_mixesCancelToken);
    final epoch = _epoch;
    final cancelToken = CancelToken();
    _mixesCancelToken = cancelToken;

    late final Future<void> future;
    future = () async {
      _emitSafe(state.copyWith(isMixesLoading: true, clearMixesError: true));
      try {
        final response = await _recommendationsRepository.getMixes(
          cancelToken: cancelToken,
        );
        if (_isStale(epoch, cancelToken)) {
          return;
        }
        final nextState = state.copyWith(
          mixes: response.mixes,
          isMixesLoading: false,
          clearMixesError: true,
        );
        _emitSafe(nextState);
        await _persistCache(nextState);
      } catch (error, stackTrace) {
        if (_isStale(epoch, cancelToken)) {
          return;
        }
        final failure = AppFailureMapper.mapError(error, stackTrace);
        if (failure.code == 'REQUEST_CANCELLED') {
          return;
        }
        if (failure is AuthenticationFailure) {
          return;
        }
        _emitSafe(state.copyWith(isMixesLoading: false, mixesError: failure));
      } finally {
        if (identical(_mixesCancelToken, cancelToken)) {
          _mixesCancelToken = null;
        }
        if (identical(_inFlightMixesLoad, future)) {
          _inFlightMixesLoad = null;
        }
      }
    }();

    _inFlightMixesLoad = future;
    return future;
  }

  /// Loads `GET /api/recommendations/feedback/`.
  Future<void> loadFeedback({bool forceRefresh = false}) {
    if (_inFlightFeedbackLoad != null) {
      return _inFlightFeedbackLoad!;
    }
    if (!forceRefresh &&
        !state.isFromCache &&
        state.feedbackSummary.items.isNotEmpty) {
      return Future<void>.value();
    }
    if (_authCubit?.state is AuthUnauthenticated) {
      return Future<void>.value();
    }

    _cancelToken(_feedbackCancelToken);
    final epoch = _epoch;
    final cancelToken = CancelToken();
    _feedbackCancelToken = cancelToken;

    late final Future<void> future;
    future = () async {
      _emitSafe(
        state.copyWith(isFeedbackLoading: true, clearFeedbackError: true),
      );
      try {
        final summary = await _recommendationsRepository.getFeedback(
          cancelToken: cancelToken,
        );
        if (_isStale(epoch, cancelToken)) {
          return;
        }
        final nextStatus = state.tracks.isEmpty
            ? state.status
            : (state.tracks.every(
                    (t) => summary.dismissedIds.contains(
                      t.song.effectiveProviderId,
                    ),
                  )
                  ? RecommendationsStatus.empty
                  : RecommendationsStatus.loaded);
        final nextState = state.copyWith(
          status: nextStatus,
          feedbackSummary: summary,
          isFeedbackLoading: false,
          clearFeedbackError: true,
        );
        _emitSafe(nextState);
        await _persistCache(nextState);
      } catch (error, stackTrace) {
        if (_isStale(epoch, cancelToken)) {
          return;
        }
        final failure = AppFailureMapper.mapError(error, stackTrace);
        if (failure.code == 'REQUEST_CANCELLED') {
          return;
        }
        if (failure is AuthenticationFailure) {
          return;
        }
        _emitSafe(
          state.copyWith(isFeedbackLoading: false, feedbackError: failure),
        );
      } finally {
        if (identical(_feedbackCancelToken, cancelToken)) {
          _feedbackCancelToken = null;
        }
        if (identical(_inFlightFeedbackLoad, future)) {
          _inFlightFeedbackLoad = null;
        }
      }
    }();

    _inFlightFeedbackLoad = future;
    return future;
  }

  /// Loads `GET /api/recommendations/similar/<provider_song_id>/` using typed
  /// [SimilarTracksQuery], enriching missing feedback exclusion sets from the
  /// active feedback summary.
  Future<void> loadSimilarTracks(
    String providerSongId, {
    SimilarTracksQuery? query,
    bool forceRefresh = false,
  }) {
    final trimmedId = providerSongId.trim();
    if (trimmedId.isEmpty) {
      _emitSafe(
        state.copyWith(
          similarStatus: RecommendationsStatus.error,
          similarError: const ValidationFailure(
            message: 'A valid track identifier is required for similar songs.',
            code: 'VALIDATION_ERROR',
          ),
        ),
      );
      return Future<void>.value();
    }

    if (_inFlightSimilarLoad != null && _inFlightSimilarSeedId == trimmedId) {
      return _inFlightSimilarLoad!;
    }
    if (!forceRefresh &&
        state.similarSeedSongId == trimmedId &&
        (state.similarStatus == RecommendationsStatus.loaded ||
            state.similarStatus == RecommendationsStatus.empty)) {
      return Future<void>.value();
    }
    if (_authCubit?.state is AuthUnauthenticated) {
      _emitSafe(
        state.copyWith(
          similarStatus: RecommendationsStatus.unauthenticated,
          similarSeedSongId: trimmedId,
          similarError: const AuthenticationFailure(
            message: 'Sign in to load similar tracks.',
            code: ApiErrorCodes.unauthorized,
            statusCode: 401,
          ),
        ),
      );
      return Future<void>.value();
    }

    _cancelToken(_similarCancelToken);
    final epoch = _epoch;
    final cancelToken = CancelToken();
    _similarCancelToken = cancelToken;
    _inFlightSimilarSeedId = trimmedId;

    final effectiveQuery = _enrichSimilarQuery(query);

    late final Future<void> future;
    future = () async {
      _emitSafe(
        state.copyWith(
          similarStatus: RecommendationsStatus.loading,
          similarSeedSongId: trimmedId,
          clearSimilarError: true,
        ),
      );
      try {
        final response = await _recommendationsRepository.getSimilarTracks(
          trimmedId,
          query: effectiveQuery,
          cancelToken: cancelToken,
        );
        if (_isStale(epoch, cancelToken)) {
          return;
        }
        final resolved = resolveSimilarRecommendedTracks(response);
        _emitSafe(
          state.copyWith(
            similarStatus: resolved.isEmpty
                ? RecommendationsStatus.empty
                : RecommendationsStatus.loaded,
            similarSeedSongId: trimmedId,
            similarSeedSong: response.seedSong,
            similarLabel: response.label,
            similarSource: response.source,
            similarTracks: resolved,
            clearSimilarError: true,
          ),
        );
      } catch (error, stackTrace) {
        if (_isStale(epoch, cancelToken)) {
          return;
        }
        final failure = AppFailureMapper.mapError(error, stackTrace);
        if (failure.code == 'REQUEST_CANCELLED') {
          return;
        }
        final nextStatus = failure is AuthenticationFailure
            ? RecommendationsStatus.unauthenticated
            : (failure is NetworkFailure
                  ? RecommendationsStatus.offline
                  : RecommendationsStatus.error);
        _emitSafe(
          state.copyWith(
            similarStatus: nextStatus,
            similarSeedSongId: trimmedId,
            similarError: failure,
          ),
        );
      } finally {
        if (identical(_similarCancelToken, cancelToken)) {
          _similarCancelToken = null;
        }
        if (identical(_inFlightSimilarLoad, future)) {
          _inFlightSimilarLoad = null;
          _inFlightSimilarSeedId = null;
        }
      }
    }();

    _inFlightSimilarLoad = future;
    return future;
  }

  /// Submits `dismiss`, `more_like`, or `less_like` recommendation feedback via
  /// `POST /api/recommendations/feedback/` with duplicate-submission locking,
  /// optimistic state update, and exact rollback on failure.
  Future<RecommendationFeedbackSummary?> submitFeedback({
    required RecommendationFeedbackType type,
    required NormalizedSong song,
    String? reason,
  }) async {
    final providerId = song.effectiveProviderId.trim();
    if (providerId.isEmpty) {
      _emitSafe(
        state.copyWith(
          mutationError: const ValidationFailure(
            message: 'Track identifier is missing.',
            code: 'VALIDATION_ERROR',
          ),
        ),
      );
      return null;
    }
    if (_authCubit?.state is AuthUnauthenticated) {
      _emitSafe(
        state.copyWith(
          mutationError: const AuthenticationFailure(
            message: 'Sign in to submit recommendation feedback.',
            code: ApiErrorCodes.unauthorized,
            statusCode: 401,
          ),
        ),
      );
      return null;
    }
    if (state.pendingFeedbackIds.contains(providerId)) {
      return null;
    }

    final previousSummary = state.feedbackSummary;
    final previousStatus = state.status;
    final optimisticSummary = _applyOptimisticFeedback(
      previousSummary,
      providerId: providerId,
      type: type,
      title: song.title,
    );
    final nextPending = Set<String>.from(state.pendingFeedbackIds)
      ..add(providerId);

    _emitSafe(
      state.copyWith(
        status: _statusAfterFeedback(
          state.status,
          state.tracks,
          optimisticSummary,
        ),
        feedbackSummary: optimisticSummary,
        pendingFeedbackIds: nextPending,
        clearMutationError: true,
      ),
    );

    final epoch = _epoch;
    try {
      final serverSummary = await _recommendationsRepository.submitFeedback(
        RecommendationFeedbackRequest(
          feedbackType: type,
          providerId: providerId,
          song: song,
          reason: reason,
        ),
      );
      if (isClosed || epoch != _epoch) {
        return null;
      }

      final completedPending = Set<String>.from(state.pendingFeedbackIds)
        ..remove(providerId);
      final nextState = state.copyWith(
        status: _statusAfterFeedback(state.status, state.tracks, serverSummary),
        feedbackSummary: serverSummary,
        pendingFeedbackIds: completedPending,
        clearMutationError: true,
      );
      _emitSafe(nextState);
      await _persistCache(nextState);
      return serverSummary;
    } catch (error, stackTrace) {
      if (isClosed || epoch != _epoch) {
        return null;
      }
      final completedPending = Set<String>.from(state.pendingFeedbackIds)
        ..remove(providerId);
      _emitSafe(
        state.copyWith(
          status: previousStatus,
          feedbackSummary: previousSummary,
          pendingFeedbackIds: completedPending,
          mutationError: AppFailureMapper.mapError(error, stackTrace),
        ),
      );
      return null;
    }
  }

  /// Removes feedback for [providerId] via
  /// `DELETE /api/recommendations/feedback/?provider_id=<id>` and applies the
  /// refreshed summary returned by the backend.
  Future<RecommendationFeedbackSummary?> removeFeedback(
    String providerId,
  ) async {
    final trimmedId = providerId.trim();
    if (trimmedId.isEmpty) {
      return null;
    }
    if (_authCubit?.state is AuthUnauthenticated) {
      _emitSafe(
        state.copyWith(
          mutationError: const AuthenticationFailure(
            message: 'Sign in to update recommendation feedback.',
            code: ApiErrorCodes.unauthorized,
            statusCode: 401,
          ),
        ),
      );
      return null;
    }
    if (state.pendingFeedbackIds.contains(trimmedId)) {
      return null;
    }

    final previousSummary = state.feedbackSummary;
    final previousStatus = state.status;
    final optimisticSummary = _removeOptimisticFeedback(
      previousSummary,
      trimmedId,
    );
    final nextPending = Set<String>.from(state.pendingFeedbackIds)
      ..add(trimmedId);

    _emitSafe(
      state.copyWith(
        status: _statusAfterFeedback(
          state.status,
          state.tracks,
          optimisticSummary,
        ),
        feedbackSummary: optimisticSummary,
        pendingFeedbackIds: nextPending,
        clearMutationError: true,
      ),
    );

    final epoch = _epoch;
    try {
      final serverSummary = await _recommendationsRepository.deleteFeedback(
        trimmedId,
      );
      if (isClosed || epoch != _epoch) {
        return null;
      }
      final completedPending = Set<String>.from(state.pendingFeedbackIds)
        ..remove(trimmedId);
      final nextState = state.copyWith(
        status: _statusAfterFeedback(state.status, state.tracks, serverSummary),
        feedbackSummary: serverSummary,
        pendingFeedbackIds: completedPending,
        clearMutationError: true,
      );
      _emitSafe(nextState);
      await _persistCache(nextState);
      return serverSummary;
    } catch (error, stackTrace) {
      if (isClosed || epoch != _epoch) {
        return null;
      }
      final completedPending = Set<String>.from(state.pendingFeedbackIds)
        ..remove(trimmedId);
      _emitSafe(
        state.copyWith(
          status: previousStatus,
          feedbackSummary: previousSummary,
          pendingFeedbackIds: completedPending,
          mutationError: AppFailureMapper.mapError(error, stackTrace),
        ),
      );
      return null;
    }
  }

  /// Plays a recommended track in [PlayerBloc], keeping visible recommended
  /// tracks as queue context.
  void playRecommendedTrack(
    RecommendedTrack track, {
    List<RecommendedTrack>? contextTracks,
    String sourceContext = 'recommendations',
  }) {
    final source = contextTracks ?? state.visibleTracks;
    final songs = source.isNotEmpty
        ? source.map((t) => t.song).toList(growable: false)
        : <NormalizedSong>[track.song];
    final idx = songs.indexWhere(
      (s) => s.effectiveProviderId == track.song.effectiveProviderId,
    );
    CatalogItemHelpers.playSongs(
      _playerBloc,
      songs,
      initialIndex: idx >= 0 ? idx : 0,
      sourceContext: sourceContext,
    );
  }

  /// Plays all songs in a [CuratedMix] starting at [initialIndex].
  void playMix(CuratedMix mix, {int initialIndex = 0}) {
    if (mix.songs.isEmpty) {
      return;
    }
    CatalogItemHelpers.playSongs(
      _playerBloc,
      mix.songs,
      initialIndex: initialIndex,
      sourceContext: 'mix:${mix.id}',
    );
  }

  /// Appends [song] (or inserts next) to the active [PlayerBloc] queue.
  void addToQueue(
    NormalizedSong song, {
    bool playNext = false,
    String sourceContext = 'recommendations',
  }) {
    CatalogItemHelpers.enqueueSong(
      _playerBloc,
      song,
      playNext: playNext,
      sourceContext: sourceContext,
    );
  }

  /// Appends every song from [mix] into the active [PlayerBloc] queue.
  void addMixToQueue(CuratedMix mix) {
    CatalogItemHelpers.enqueueSongs(
      _playerBloc,
      mix.songs,
      sourceContext: 'mix:${mix.id}',
    );
  }

  void clearMutationError() {
    if (state.mutationError != null) {
      _emitSafe(state.copyWith(clearMutationError: true));
    }
  }

  SimilarTracksQuery _enrichSimilarQuery(SimilarTracksQuery? base) {
    final source = base ?? const SimilarTracksQuery();
    return SimilarTracksQuery(
      limit: source.limit ?? 10,
      exclude: source.exclude,
      languages: source.languages,
      artists: source.artists,
      albums: source.albums,
      searches: source.searches,
      genres: source.genres,
      moods: source.moods,
      dismissedIds: source.dismissedIds.isNotEmpty
          ? source.dismissedIds
          : state.feedbackSummary.dismissedIds,
      moreLikeIds: source.moreLikeIds.isNotEmpty
          ? source.moreLikeIds
          : state.feedbackSummary.moreLikeIds,
      lessLikeIds: source.lessLikeIds.isNotEmpty
          ? source.lessLikeIds
          : state.feedbackSummary.lessLikeIds,
      skippedIds: source.skippedIds,
      discoveryBalance: source.discoveryBalance,
      excludeRecent: source.excludeRecent,
      query: source.query,
      explicit: source.explicit,
    );
  }

  static RecommendationFeedbackSummary _applyOptimisticFeedback(
    RecommendationFeedbackSummary current, {
    required String providerId,
    required RecommendationFeedbackType type,
    String? title,
  }) {
    final dismissed = List<String>.from(current.dismissedIds)
      ..remove(providerId);
    final moreLike = List<String>.from(current.moreLikeIds)..remove(providerId);
    final lessLike = List<String>.from(current.lessLikeIds)..remove(providerId);

    switch (type) {
      case RecommendationFeedbackType.dismiss:
        dismissed.add(providerId);
      case RecommendationFeedbackType.moreLike:
        moreLike.add(providerId);
      case RecommendationFeedbackType.lessLike:
        lessLike.add(providerId);
    }

    final nextItems =
        current.items
            .where((item) => item.providerId.trim() != providerId)
            .toList(growable: true)
          ..insert(
            0,
            RecommendationFeedbackItem(
              providerId: providerId,
              feedbackType: type,
              feedbackTypeRaw: type.wireValue,
              title: title,
              updatedAt: DateTime.now().toUtc(),
            ),
          );

    return RecommendationFeedbackSummary(
      dismissedIds: dismissed,
      moreLikeIds: moreLike,
      lessLikeIds: lessLike,
      items: nextItems,
      feedback: nextItems.first,
    );
  }

  static RecommendationFeedbackSummary _removeOptimisticFeedback(
    RecommendationFeedbackSummary current,
    String providerId,
  ) {
    final dismissed = List<String>.from(current.dismissedIds)
      ..remove(providerId);
    final moreLike = List<String>.from(current.moreLikeIds)..remove(providerId);
    final lessLike = List<String>.from(current.lessLikeIds)..remove(providerId);
    final nextItems = current.items
        .where((item) => item.providerId.trim() != providerId)
        .toList(growable: false);
    return RecommendationFeedbackSummary(
      dismissedIds: dismissed,
      moreLikeIds: moreLike,
      lessLikeIds: lessLike,
      items: nextItems,
    );
  }

  static RecommendationsStatus _statusAfterFeedback(
    RecommendationsStatus currentStatus,
    List<RecommendedTrack> tracks,
    RecommendationFeedbackSummary summary,
  ) {
    if (tracks.isEmpty) {
      return currentStatus;
    }
    final dismissed = summary.dismissedIds.toSet();
    final hasVisible = tracks.any(
      (t) => !dismissed.contains(t.song.effectiveProviderId),
    );
    if (currentStatus == RecommendationsStatus.loaded && !hasVisible) {
      return RecommendationsStatus.empty;
    }
    if (currentStatus == RecommendationsStatus.empty && hasVisible) {
      return RecommendationsStatus.loaded;
    }
    return currentStatus;
  }

  Future<void> _persistCache(RecommendationsState target) async {
    final storage = _cacheStorage;
    if (storage == null) {
      return;
    }
    try {
      await storage.saveSnapshot(
        RecommendationsCacheSnapshot(
          userId: _authCubit?.state.user?.id ?? _activeUserId,
          language: target.selectedLanguage,
          coldStart: target.coldStart,
          label: target.label,
          tracks: target.tracks,
          mixes: target.mixes,
          feedbackSummary: target.feedbackSummary,
          cachedAt: target.lastUpdatedAt ?? _clock().toUtc(),
        ),
      );
    } catch (_) {
      // Cache persistence is best-effort.
    }
  }

  void _emitUnauthenticated() {
    _emitSafe(
      RecommendationsState(
        status: RecommendationsStatus.unauthenticated,
        error: const AuthenticationFailure(
          message: 'Sign in to load personalized recommendations.',
          code: ApiErrorCodes.unauthorized,
          statusCode: 401,
        ),
      ),
    );
  }

  static String? _normalizeLanguage(String? language) {
    final trimmed = language?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }

  bool _isStale(int epoch, CancelToken token) =>
      isClosed || epoch != _epoch || token.isCancelled;

  void _cancelToken(CancelToken? token) {
    if (token != null && !token.isCancelled) {
      token.cancel('Superseded by newer recommendations request.');
    }
  }

  void _cancelAllRequests() {
    _cancelToken(_feedCancelToken);
    _feedCancelToken = null;
    _cancelToken(_mixesCancelToken);
    _mixesCancelToken = null;
    _cancelToken(_feedbackCancelToken);
    _feedbackCancelToken = null;
    _cancelToken(_similarCancelToken);
    _similarCancelToken = null;
  }

  void _emitSafe(RecommendationsState nextState) {
    if (!isClosed) {
      emit(nextState);
    }
  }

  @override
  Future<void> close() async {
    _epoch++;
    _cancelAllRequests();
    await _authSubscription?.cancel();
    _authSubscription = null;
    return super.close();
  }
}
