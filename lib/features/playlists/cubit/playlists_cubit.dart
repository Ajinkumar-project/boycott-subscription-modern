import 'dart:async';

import 'package:boycott_subscription/core/constants/api_constants.dart';
import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/errors/app_failure_mapper.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_cubit.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_state.dart';
import 'package:boycott_subscription/features/catalog/utils/catalog_item_helpers.dart';
import 'package:boycott_subscription/features/playback/bloc/player_bloc.dart';
import 'package:boycott_subscription/features/playlists/cubit/playlists_state.dart';
import 'package:boycott_subscription/features/playlists/models/playlist_models.dart';
import 'package:boycott_subscription/features/playlists/repositories/playlists_repository.dart';
import 'package:boycott_subscription/features/playlists/services/playlists_cache_storage.dart';
import 'package:dio/dio.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// State manager for authenticated User Playlists CRUD, track additions,
/// track removal, drag-reorder with rollback, and playback via [PlayerBloc].
class PlaylistsCubit extends Cubit<PlaylistsState> {
  PlaylistsCubit({
    required PlaylistsRepository playlistsRepository,
    PlaylistsCacheStorage? cacheStorage,
    AuthCubit? authCubit,
    PlayerBloc? playerBloc,
    DateTime Function()? clock,
  }) : _playlistsRepository = playlistsRepository,
       _cacheStorage = cacheStorage,
       _authCubit = authCubit,
       _playerBloc = playerBloc,
       _clock = clock ?? DateTime.now,
       _activeUserId = authCubit?.state.user?.id,
       super(const PlaylistsState.initial()) {
    _bindAuthLifecycle();
  }

  final PlaylistsRepository _playlistsRepository;
  final PlaylistsCacheStorage? _cacheStorage;
  final AuthCubit? _authCubit;
  final PlayerBloc? _playerBloc;
  final DateTime Function() _clock;

  StreamSubscription<AuthState>? _authSubscription;
  int? _activeUserId;
  int _listEpoch = 0;
  int _detailEpoch = 0;
  CancelToken? _listCancelToken;
  CancelToken? _detailCancelToken;
  Future<void>? _inFlightListLoad;
  Future<void>? _inFlightDetailLoad;
  int? _inFlightDetailPlaylistId;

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
        } else if (state.status == PlaylistsStatus.initial ||
            state.status == PlaylistsStatus.unauthenticated) {
          unawaited(loadPlaylists());
        }
      }
    });
  }

  Future<void> _handleSignedOut() async {
    _activeUserId = null;
    _listEpoch++;
    _detailEpoch++;
    _cancelListRequest();
    _cancelDetailRequest();
    await _cacheStorage?.clear();
    if (!isClosed) {
      emit(
        const PlaylistsState(
          status: PlaylistsStatus.unauthenticated,
          detailStatus: PlaylistDetailStatus.unauthenticated,
          error: AuthenticationFailure(
            message: 'Sign in to view and manage your playlists.',
            code: ApiErrorCodes.unauthorized,
            statusCode: 401,
          ),
        ),
      );
    }
  }

  Future<void> _resetForAccountChange() async {
    _listEpoch++;
    _detailEpoch++;
    _cancelListRequest();
    _cancelDetailRequest();
    await _cacheStorage?.clear();
    if (!isClosed) {
      emit(const PlaylistsState.initial());
      await loadPlaylists(forceRefresh: true);
    }
  }

  /// Loads `GET /api/playlists/`, hydrating cached summaries when available and
  /// deduplicating concurrent requests.
  Future<void> loadPlaylists({bool forceRefresh = false}) {
    if (_inFlightListLoad != null) {
      return _inFlightListLoad!;
    }
    if (!forceRefresh &&
        !state.isFromCache &&
        (state.status == PlaylistsStatus.loaded ||
            state.status == PlaylistsStatus.empty)) {
      return Future<void>.value();
    }
    if (_authCubit?.state is AuthUnauthenticated) {
      _emitSafe(
        const PlaylistsState(
          status: PlaylistsStatus.unauthenticated,
          error: AuthenticationFailure(
            message: 'Sign in to view your playlists.',
            code: ApiErrorCodes.unauthorized,
            statusCode: 401,
          ),
        ),
      );
      return Future<void>.value();
    }

    _cancelListRequest();
    final epoch = ++_listEpoch;
    final cancelToken = CancelToken();
    _listCancelToken = cancelToken;

    late final Future<void> future;
    future = () async {
      try {
        var working = state;
        final expectedUserId = _authCubit?.state.user?.id ?? _activeUserId;
        if (!forceRefresh && !working.hasPlaylists) {
          final cached = await _cacheStorage?.loadSnapshot(
            expectedUserId: expectedUserId,
          );
          if (_isListStale(epoch, cancelToken)) {
            return;
          }
          if (cached != null && cached.playlists.isNotEmpty) {
            working = working.copyWith(
              status: PlaylistsStatus.loaded,
              playlists: cached.playlists,
              isFromCache: true,
              lastUpdatedAt: cached.cachedAt,
            );
          }
        }

        final keepExisting = working.hasPlaylists;
        _emitSafe(
          working.copyWith(
            status: keepExisting ? working.status : PlaylistsStatus.loading,
            isRefreshing: keepExisting,
            clearError: true,
            clearMutationError: true,
          ),
        );

        final playlists = await _playlistsRepository.listPlaylists(
          cancelToken: cancelToken,
        );
        if (_isListStale(epoch, cancelToken)) {
          return;
        }

        final nextState = working.copyWith(
          status: playlists.isEmpty
              ? PlaylistsStatus.empty
              : PlaylistsStatus.loaded,
          playlists: playlists,
          isRefreshing: false,
          isFromCache: false,
          lastUpdatedAt: _clock().toUtc(),
          clearError: true,
        );
        _emitSafe(nextState);
        await _persistCache(nextState);
      } catch (error, stackTrace) {
        if (_isListStale(epoch, cancelToken)) {
          return;
        }
        final failure = AppFailureMapper.mapError(error, stackTrace);
        if (failure.code == 'REQUEST_CANCELLED') {
          return;
        }
        if (failure is AuthenticationFailure) {
          await _cacheStorage?.clear();
          if (_isListStale(epoch, cancelToken)) {
            return;
          }
          _emitSafe(
            PlaylistsState(
              status: PlaylistsStatus.unauthenticated,
              error: failure,
            ),
          );
          return;
        }

        final nextStatus = failure is NetworkFailure
            ? PlaylistsStatus.offline
            : (state.hasPlaylists ? state.status : PlaylistsStatus.error);
        _emitSafe(
          state.copyWith(
            status: state.hasPlaylists && failure is! NetworkFailure
                ? state.status
                : nextStatus,
            isRefreshing: false,
            error: failure,
          ),
        );
      } finally {
        if (identical(_listCancelToken, cancelToken)) {
          _listCancelToken = null;
        }
        if (identical(_inFlightListLoad, future)) {
          _inFlightListLoad = null;
        }
      }
    }();

    _inFlightListLoad = future;
    return future;
  }

  /// Refreshes the user's playlists collection.
  Future<void> refresh() => loadPlaylists(forceRefresh: true);

  /// Loads `GET /api/playlists/<playlistId>/` with full ordered tracks.
  Future<void> loadPlaylistDetail(int playlistId, {bool forceRefresh = false}) {
    if (playlistId <= 0) {
      _emitSafe(
        state.copyWith(
          detailStatus: PlaylistDetailStatus.error,
          detailError: const ValidationFailure(
            message: 'playlist_id must be a positive integer.',
            code: 'VALIDATION_ERROR',
            statusCode: 400,
          ),
        ),
      );
      return Future<void>.value();
    }

    if (_inFlightDetailLoad != null &&
        _inFlightDetailPlaylistId == playlistId) {
      return _inFlightDetailLoad!;
    }
    if (!forceRefresh &&
        state.selectedPlaylistId == playlistId &&
        state.selectedPlaylist != null &&
        state.selectedPlaylist?.tracks != null &&
        (state.detailStatus == PlaylistDetailStatus.loaded ||
            state.detailStatus == PlaylistDetailStatus.empty)) {
      return Future<void>.value();
    }
    if (_authCubit?.state is AuthUnauthenticated) {
      _emitSafe(
        state.copyWith(
          selectedPlaylistId: playlistId,
          detailStatus: PlaylistDetailStatus.unauthenticated,
          detailError: const AuthenticationFailure(
            message: 'Sign in to view playlist details.',
            code: ApiErrorCodes.unauthorized,
            statusCode: 401,
          ),
        ),
      );
      return Future<void>.value();
    }

    _cancelDetailRequest();
    final epoch = ++_detailEpoch;
    final cancelToken = CancelToken();
    _detailCancelToken = cancelToken;
    _inFlightDetailPlaylistId = playlistId;

    final existingMatch = state.findPlaylistById(playlistId);
    final preserveDetail =
        state.selectedPlaylistId == playlistId &&
        state.selectedPlaylist != null;

    late final Future<void> future;
    future = () async {
      _emitSafe(
        state.copyWith(
          selectedPlaylistId: playlistId,
          selectedPlaylist: preserveDetail
              ? state.selectedPlaylist
              : existingMatch,
          detailStatus: preserveDetail
              ? state.detailStatus
              : PlaylistDetailStatus.loading,
          isDetailRefreshing: preserveDetail,
          clearDetailError: true,
        ),
      );

      try {
        final playlist = await _playlistsRepository.getPlaylist(
          playlistId,
          cancelToken: cancelToken,
        );
        if (_isDetailStale(epoch, cancelToken)) {
          return;
        }
        final tracks = playlist.tracks ?? const <UserPlaylistTrack>[];
        final mergedPlaylists = _upsertPlaylist(state.playlists, playlist);
        final nextState = state.copyWith(
          status: mergedPlaylists.isEmpty
              ? PlaylistsStatus.empty
              : PlaylistsStatus.loaded,
          playlists: mergedPlaylists,
          selectedPlaylistId: playlist.id,
          selectedPlaylist: playlist,
          detailStatus: tracks.isEmpty
              ? PlaylistDetailStatus.empty
              : PlaylistDetailStatus.loaded,
          isDetailRefreshing: false,
          clearDetailError: true,
        );
        _emitSafe(nextState);
        await _persistCache(nextState);
      } catch (error, stackTrace) {
        if (_isDetailStale(epoch, cancelToken)) {
          return;
        }
        final failure = AppFailureMapper.mapError(error, stackTrace);
        if (failure.code == 'REQUEST_CANCELLED') {
          return;
        }
        if (failure is AuthenticationFailure) {
          _emitSafe(
            state.copyWith(
              detailStatus: PlaylistDetailStatus.unauthenticated,
              isDetailRefreshing: false,
              detailError: failure,
            ),
          );
          return;
        }
        final fallbackStatus = failure is NetworkFailure
            ? PlaylistDetailStatus.offline
            : PlaylistDetailStatus.error;
        _emitSafe(
          state.copyWith(
            detailStatus: preserveDetail && failure is! NotFoundFailure
                ? state.detailStatus
                : fallbackStatus,
            isDetailRefreshing: false,
            detailError: failure,
          ),
        );
      } finally {
        if (identical(_detailCancelToken, cancelToken)) {
          _detailCancelToken = null;
        }
        if (identical(_inFlightDetailLoad, future)) {
          _inFlightDetailLoad = null;
          _inFlightDetailPlaylistId = null;
        }
      }
    }();

    _inFlightDetailLoad = future;
    return future;
  }

  /// Creates a new playlist via `POST /api/playlists/`.
  Future<UserPlaylist?> createPlaylist({
    required String title,
    String? description,
    PlaylistVisibility? visibility,
  }) async {
    final trimmedTitle = title.trim();
    if (trimmedTitle.isEmpty) {
      _emitSafe(
        state.copyWith(
          mutationError: const ValidationFailure(
            message: 'Playlist title cannot be empty.',
            code: 'VALIDATION_ERROR',
            statusCode: 400,
          ),
        ),
      );
      return null;
    }
    if (!_requireAuthenticatedForMutation() || state.isCreating) {
      return null;
    }

    _emitSafe(state.copyWith(isCreating: true, clearMutationError: true));
    final epoch = _listEpoch;
    try {
      final trimmedDescription = description?.trim();
      final created = await _playlistsRepository.createPlaylist(
        CreatePlaylistRequest(
          title: trimmedTitle,
          description: trimmedDescription == null || trimmedDescription.isEmpty
              ? null
              : trimmedDescription,
          visibility: visibility,
        ),
      );
      if (isClosed || epoch != _listEpoch) {
        return null;
      }
      final nextPlaylists = <UserPlaylist>[
        created,
        for (final item in state.playlists)
          if (item.id != created.id) item,
      ];
      final nextState = state.copyWith(
        status: PlaylistsStatus.loaded,
        playlists: nextPlaylists,
        isCreating: false,
        lastUpdatedAt: _clock().toUtc(),
        clearMutationError: true,
      );
      _emitSafe(nextState);
      await _persistCache(nextState);
      return created;
    } catch (error, stackTrace) {
      if (isClosed || epoch != _listEpoch) {
        return null;
      }
      _emitSafe(
        state.copyWith(
          isCreating: false,
          mutationError: AppFailureMapper.mapError(error, stackTrace),
        ),
      );
      return null;
    }
  }

  /// Updates playlist metadata via `PATCH /api/playlists/<playlistId>/`.
  Future<UserPlaylist?> updatePlaylist({
    required int playlistId,
    String? title,
    String? description,
    PlaylistVisibility? visibility,
  }) async {
    if (title != null && title.trim().isEmpty) {
      _emitSafe(
        state.copyWith(
          mutationError: const ValidationFailure(
            message: 'Playlist title cannot be empty.',
            code: 'VALIDATION_ERROR',
            statusCode: 400,
          ),
        ),
      );
      return null;
    }
    if (!_requireAuthenticatedForMutation() || state.isMutatingMetadata) {
      return null;
    }

    _emitSafe(
      state.copyWith(isMutatingMetadata: true, clearMutationError: true),
    );
    final epoch = _listEpoch;
    try {
      final updated = await _playlistsRepository.updatePlaylist(
        playlistId,
        UpdatePlaylistRequest(
          title: title?.trim(),
          description: description,
          visibility: visibility,
        ),
      );
      if (isClosed || epoch != _listEpoch) {
        return null;
      }
      final merged = _mergePlaylistPreserveTracks(
        existing: state.selectedPlaylist?.id == playlistId
            ? state.selectedPlaylist
            : state.findPlaylistById(playlistId),
        updated: updated,
      );
      final nextPlaylists = _upsertPlaylist(state.playlists, merged);
      final nextState = state.copyWith(
        status: PlaylistsStatus.loaded,
        playlists: nextPlaylists,
        selectedPlaylist: state.selectedPlaylistId == playlistId
            ? merged
            : state.selectedPlaylist,
        isMutatingMetadata: false,
        lastUpdatedAt: _clock().toUtc(),
        clearMutationError: true,
      );
      _emitSafe(nextState);
      await _persistCache(nextState);
      return merged;
    } catch (error, stackTrace) {
      if (isClosed || epoch != _listEpoch) {
        return null;
      }
      _emitSafe(
        state.copyWith(
          isMutatingMetadata: false,
          mutationError: AppFailureMapper.mapError(error, stackTrace),
        ),
      );
      return null;
    }
  }

  /// Deletes a playlist via `DELETE /api/playlists/<playlistId>/`.
  Future<bool> deletePlaylist(int playlistId) async {
    if (!_requireAuthenticatedForMutation() || state.isDeleting) {
      return false;
    }
    _emitSafe(state.copyWith(isDeleting: true, clearMutationError: true));
    final epoch = _listEpoch;
    try {
      await _playlistsRepository.deletePlaylist(playlistId);
      if (isClosed || epoch != _listEpoch) {
        return false;
      }
      final nextPlaylists = state.playlists
          .where((item) => item.id != playlistId)
          .toList(growable: false);
      final clearedSelection = state.selectedPlaylistId == playlistId;
      final nextState = state.copyWith(
        status: nextPlaylists.isEmpty
            ? PlaylistsStatus.empty
            : PlaylistsStatus.loaded,
        playlists: nextPlaylists,
        clearSelectedPlaylistId: clearedSelection,
        clearSelectedPlaylist: clearedSelection,
        detailStatus: clearedSelection
            ? PlaylistDetailStatus.initial
            : state.detailStatus,
        isDeleting: false,
        lastUpdatedAt: _clock().toUtc(),
        clearMutationError: true,
      );
      _emitSafe(nextState);
      await _persistCache(nextState);
      return true;
    } catch (error, stackTrace) {
      if (isClosed || epoch != _listEpoch) {
        return false;
      }
      _emitSafe(
        state.copyWith(
          isDeleting: false,
          mutationError: AppFailureMapper.mapError(error, stackTrace),
        ),
      );
      return false;
    }
  }

  /// Appends a single [NormalizedSong] to [playlistId] without sending duplicate
  /// concurrent requests for the same track.
  Future<bool> addTrack(int playlistId, NormalizedSong song) {
    final trackKey = '$playlistId::${song.effectiveProviderId}';
    return _submitAddTracks(
      playlistId: playlistId,
      dedupeKey: trackKey,
      request: AddPlaylistTracksRequest.song(song),
    );
  }

  /// Appends multiple [songs] to [playlistId].
  Future<bool> addTracks(int playlistId, List<NormalizedSong> songs) {
    if (songs.isEmpty) {
      return Future<bool>.value(false);
    }
    final joinedIds = songs.map((s) => s.effectiveProviderId).join(',');
    return _submitAddTracks(
      playlistId: playlistId,
      dedupeKey: '$playlistId::batch:$joinedIds',
      request: AddPlaylistTracksRequest.songs(songs),
    );
  }

  /// Appends a track by canonical `providerId` to [playlistId].
  Future<bool> addTrackByProviderId(int playlistId, String providerId) {
    final trimmed = providerId.trim();
    if (trimmed.isEmpty) {
      return Future<bool>.value(false);
    }
    return _submitAddTracks(
      playlistId: playlistId,
      dedupeKey: '$playlistId::$trimmed',
      request: AddPlaylistTracksRequest.providerId(trimmed),
    );
  }

  Future<bool> _submitAddTracks({
    required int playlistId,
    required String dedupeKey,
    required AddPlaylistTracksRequest request,
  }) async {
    if (!_requireAuthenticatedForMutation()) {
      return false;
    }
    if (state.inFlightTrackAdditions.contains(dedupeKey)) {
      return false;
    }

    _emitSafe(
      state.copyWith(
        inFlightTrackAdditions: <String>{
          ...state.inFlightTrackAdditions,
          dedupeKey,
        },
        clearMutationError: true,
      ),
    );

    final epoch = _listEpoch;
    try {
      final result = await _playlistsRepository.addTracks(playlistId, request);
      if (isClosed || epoch != _listEpoch) {
        return false;
      }
      final updatedPlaylist = result.playlist;
      final nextPlaylists = _upsertPlaylist(state.playlists, updatedPlaylist);
      final isSelected = state.selectedPlaylistId == playlistId;
      final nextTracks = updatedPlaylist.tracks;
      final nextState = state.copyWith(
        status: PlaylistsStatus.loaded,
        playlists: nextPlaylists,
        selectedPlaylist: isSelected ? updatedPlaylist : state.selectedPlaylist,
        detailStatus: isSelected && nextTracks != null
            ? (nextTracks.isEmpty
                  ? PlaylistDetailStatus.empty
                  : PlaylistDetailStatus.loaded)
            : state.detailStatus,
        inFlightTrackAdditions: _withoutKey(
          state.inFlightTrackAdditions,
          dedupeKey,
        ),
        lastUpdatedAt: _clock().toUtc(),
        clearMutationError: true,
      );
      _emitSafe(nextState);
      await _persistCache(nextState);
      return true;
    } catch (error, stackTrace) {
      if (isClosed || epoch != _listEpoch) {
        return false;
      }
      _emitSafe(
        state.copyWith(
          inFlightTrackAdditions: _withoutKey(
            state.inFlightTrackAdditions,
            dedupeKey,
          ),
          mutationError: AppFailureMapper.mapError(error, stackTrace),
        ),
      );
      return false;
    }
  }

  /// Reorders tracks inside [playlistId] using Flutter's `ReorderableListView`
  /// index semantics (`oldIndex`, `newIndex`) with exact rollback on failure.
  Future<bool> reorderTracks(
    int playlistId, {
    required int oldIndex,
    required int newIndex,
  }) {
    final currentPlaylist = state.selectedPlaylist?.id == playlistId
        ? state.selectedPlaylist
        : state.findPlaylistById(playlistId);
    final tracks = currentPlaylist?.tracks;
    if (tracks == null || tracks.length < 2) {
      return Future<bool>.value(false);
    }
    if (oldIndex < 0 ||
        oldIndex >= tracks.length ||
        newIndex < 0 ||
        newIndex > tracks.length) {
      return Future<bool>.value(false);
    }

    var targetIndex = newIndex;
    if (targetIndex > oldIndex) {
      targetIndex -= 1;
    }
    if (targetIndex == oldIndex ||
        targetIndex < 0 ||
        targetIndex >= tracks.length) {
      return Future<bool>.value(false);
    }

    final reordered = List<UserPlaylistTrack>.from(tracks);
    final moved = reordered.removeAt(oldIndex);
    reordered.insert(targetIndex, moved);

    return reorderTrackIds(
      playlistId,
      reordered.map((track) => track.trackId).toList(growable: false),
    );
  }

  /// Persists an explicit track ID ordering (`track_ids`) via
  /// `PATCH /api/playlists/<playlistId>/tracks/reorder/` and rolls back the
  /// previous track order if the backend rejects or fails the mutation.
  Future<bool> reorderTrackIds(
    int playlistId,
    List<int> orderedTrackIds,
  ) async {
    if (!_requireAuthenticatedForMutation() || state.isReordering) {
      return false;
    }

    final currentPlaylist = state.selectedPlaylist?.id == playlistId
        ? state.selectedPlaylist
        : state.findPlaylistById(playlistId);
    final previousTracks = currentPlaylist?.tracks;
    if (currentPlaylist == null ||
        previousTracks == null ||
        orderedTrackIds.length != previousTracks.length) {
      return false;
    }

    final trackById = <int, UserPlaylistTrack>{
      for (final track in previousTracks) track.trackId: track,
    };
    final optimisticTracks = <UserPlaylistTrack>[];
    for (var i = 0; i < orderedTrackIds.length; i++) {
      final track = trackById[orderedTrackIds[i]];
      if (track == null) {
        return false;
      }
      optimisticTracks.add(
        UserPlaylistTrack(
          trackId: track.trackId,
          position: i + 1,
          addedAt: track.addedAt,
          song: track.song,
          extra: track.extra,
        ),
      );
    }

    final previousSelected = state.selectedPlaylist;
    final previousPlaylists = state.playlists;
    final optimisticPlaylist = _copyPlaylistWithTracks(
      currentPlaylist,
      optimisticTracks,
    );

    _emitSafe(
      state.copyWith(
        playlists: _upsertPlaylist(previousPlaylists, optimisticPlaylist),
        selectedPlaylist: state.selectedPlaylistId == playlistId
            ? optimisticPlaylist
            : state.selectedPlaylist,
        isReordering: true,
        clearMutationError: true,
      ),
    );

    final epoch = _detailEpoch;
    try {
      final updated = await _playlistsRepository.reorderTracks(
        playlistId,
        ReorderPlaylistTracksRequest(trackIds: orderedTrackIds),
      );
      if (isClosed || epoch != _detailEpoch) {
        return false;
      }
      final nextPlaylists = _upsertPlaylist(state.playlists, updated);
      final nextState = state.copyWith(
        playlists: nextPlaylists,
        selectedPlaylist: state.selectedPlaylistId == playlistId
            ? updated
            : state.selectedPlaylist,
        isReordering: false,
        lastUpdatedAt: _clock().toUtc(),
        clearMutationError: true,
      );
      _emitSafe(nextState);
      await _persistCache(nextState);
      return true;
    } catch (error, stackTrace) {
      if (isClosed || epoch != _detailEpoch) {
        return false;
      }
      _emitSafe(
        state.copyWith(
          playlists: previousPlaylists,
          selectedPlaylist: previousSelected,
          isReordering: false,
          mutationError: AppFailureMapper.mapError(error, stackTrace),
        ),
      );
      return false;
    }
  }

  /// Removes track [trackId] (`UserPlaylistTrack.trackId`) from [playlistId] via
  /// `DELETE /api/playlists/<playlistId>/tracks/<trackId>/` with rollback on error.
  Future<bool> removeTrack(int playlistId, int trackId) async {
    if (!_requireAuthenticatedForMutation()) {
      return false;
    }
    final lockKey = '$playlistId::$trackId';
    if (state.inFlightTrackRemovals.contains(lockKey)) {
      return false;
    }

    final previousPlaylists = state.playlists;
    final previousSelected = state.selectedPlaylist;
    final previousDetailStatus = state.detailStatus;
    final targetPlaylist = state.selectedPlaylist?.id == playlistId
        ? state.selectedPlaylist
        : state.findPlaylistById(playlistId);

    UserPlaylist? optimisticPlaylist;
    if (targetPlaylist != null && targetPlaylist.tracks != null) {
      final nextTracks = targetPlaylist.tracks!
          .where((track) => track.trackId != trackId)
          .toList(growable: false);
      optimisticPlaylist = _copyPlaylistWithTracks(targetPlaylist, nextTracks);
    }

    _emitSafe(
      state.copyWith(
        playlists: optimisticPlaylist != null
            ? _upsertPlaylist(previousPlaylists, optimisticPlaylist)
            : previousPlaylists,
        selectedPlaylist:
            state.selectedPlaylistId == playlistId && optimisticPlaylist != null
            ? optimisticPlaylist
            : state.selectedPlaylist,
        detailStatus:
            state.selectedPlaylistId == playlistId && optimisticPlaylist != null
            ? ((optimisticPlaylist.tracks?.isEmpty ?? true)
                  ? PlaylistDetailStatus.empty
                  : PlaylistDetailStatus.loaded)
            : state.detailStatus,
        inFlightTrackRemovals: <String>{
          ...state.inFlightTrackRemovals,
          lockKey,
        },
        clearMutationError: true,
      ),
    );

    final epoch = _detailEpoch;
    try {
      final updated = await _playlistsRepository.removeTrack(
        playlistId,
        trackId,
      );
      if (isClosed || epoch != _detailEpoch) {
        return false;
      }
      final updatedTracks = updated.tracks ?? const <UserPlaylistTrack>[];
      final nextState = state.copyWith(
        playlists: _upsertPlaylist(state.playlists, updated),
        selectedPlaylist: state.selectedPlaylistId == playlistId
            ? updated
            : state.selectedPlaylist,
        detailStatus: state.selectedPlaylistId == playlistId
            ? (updatedTracks.isEmpty
                  ? PlaylistDetailStatus.empty
                  : PlaylistDetailStatus.loaded)
            : state.detailStatus,
        inFlightTrackRemovals: _withoutKey(
          state.inFlightTrackRemovals,
          lockKey,
        ),
        lastUpdatedAt: _clock().toUtc(),
        clearMutationError: true,
      );
      _emitSafe(nextState);
      await _persistCache(nextState);
      return true;
    } catch (error, stackTrace) {
      if (isClosed || epoch != _detailEpoch) {
        return false;
      }
      _emitSafe(
        state.copyWith(
          playlists: previousPlaylists,
          selectedPlaylist: previousSelected,
          detailStatus: previousDetailStatus,
          inFlightTrackRemovals: _withoutKey(
            state.inFlightTrackRemovals,
            lockKey,
          ),
          mutationError: AppFailureMapper.mapError(error, stackTrace),
        ),
      );
      return false;
    }
  }

  /// Plays [playlist] (or the currently selected playlist) starting at [startIndex]
  /// via [PlayerBloc]. Loads tracks first if only summary metadata is present.
  Future<void> playPlaylist({
    UserPlaylist? playlist,
    int startIndex = 0,
  }) async {
    var target = playlist ?? state.selectedPlaylist;
    if (target == null) {
      return;
    }
    if (target.tracks == null) {
      await loadPlaylistDetail(target.id);
      if (isClosed) return;
      target = state.selectedPlaylist?.id == target.id
          ? state.selectedPlaylist
          : state.findPlaylistById(target.id);
    }
    final songs = (target?.tracks ?? const <UserPlaylistTrack>[])
        .map((track) => track.song)
        .toList(growable: false);
    if (songs.isEmpty) {
      return;
    }
    CatalogItemHelpers.playSongs(
      _playerBloc,
      songs,
      initialIndex: startIndex,
      sourceContext: 'user_playlist:${target!.id}',
    );
  }

  /// Appends all tracks of [playlist] (or selected playlist) to [PlayerBloc].
  Future<void> addPlaylistToQueue({UserPlaylist? playlist}) async {
    var target = playlist ?? state.selectedPlaylist;
    if (target == null) {
      return;
    }
    if (target.tracks == null) {
      await loadPlaylistDetail(target.id);
      if (isClosed) return;
      target = state.selectedPlaylist?.id == target.id
          ? state.selectedPlaylist
          : state.findPlaylistById(target.id);
    }
    final songs = (target?.tracks ?? const <UserPlaylistTrack>[])
        .map((track) => track.song)
        .toList(growable: false);
    if (songs.isEmpty) {
      return;
    }
    CatalogItemHelpers.enqueueSongs(
      _playerBloc,
      songs,
      sourceContext: 'user_playlist:${target!.id}',
    );
  }

  /// Appends or inserts [song] into the active queue via [PlayerBloc].
  void addTrackToQueue(
    NormalizedSong song, {
    int? playlistId,
    bool playNext = false,
  }) {
    CatalogItemHelpers.enqueueSong(
      _playerBloc,
      song,
      playNext: playNext,
      sourceContext:
          'user_playlist:${playlistId ?? state.selectedPlaylistId ?? ''}',
    );
  }

  void clearMutationError() {
    if (state.mutationError != null) {
      _emitSafe(state.copyWith(clearMutationError: true));
    }
  }

  bool _requireAuthenticatedForMutation() {
    if (_authCubit?.state is AuthUnauthenticated) {
      _emitSafe(
        state.copyWith(
          mutationError: const AuthenticationFailure(
            message: 'Sign in to manage your playlists.',
            code: ApiErrorCodes.unauthorized,
            statusCode: 401,
          ),
        ),
      );
      return false;
    }
    return true;
  }

  static List<UserPlaylist> _upsertPlaylist(
    List<UserPlaylist> existingList,
    UserPlaylist target,
  ) {
    var replaced = false;
    final next = <UserPlaylist>[];
    for (final item in existingList) {
      if (item.id == target.id) {
        next.add(target);
        replaced = true;
      } else {
        next.add(item);
      }
    }
    if (!replaced) {
      next.insert(0, target);
    }
    return List<UserPlaylist>.unmodifiable(next);
  }

  static UserPlaylist _mergePlaylistPreserveTracks({
    UserPlaylist? existing,
    required UserPlaylist updated,
  }) {
    final resolvedTracks = updated.tracks ?? existing?.tracks;
    return UserPlaylist(
      id: updated.id,
      title: updated.title,
      description: updated.description,
      coverImage: updated.coverImage ?? existing?.coverImage,
      visibility: updated.visibility ?? existing?.visibility,
      visibilityRaw: updated.visibilityRaw ?? existing?.visibilityRaw,
      trackCount:
          updated.trackCount ?? resolvedTracks?.length ?? existing?.trackCount,
      createdAt: updated.createdAt ?? existing?.createdAt,
      updatedAt: updated.updatedAt ?? existing?.updatedAt,
      tracks: resolvedTracks,
      extra: updated.extra,
    );
  }

  static UserPlaylist _copyPlaylistWithTracks(
    UserPlaylist source,
    List<UserPlaylistTrack> tracks,
  ) {
    return UserPlaylist(
      id: source.id,
      title: source.title,
      description: source.description,
      coverImage: source.coverImage,
      visibility: source.visibility,
      visibilityRaw: source.visibilityRaw,
      trackCount: tracks.length,
      createdAt: source.createdAt,
      updatedAt: source.updatedAt,
      tracks: List<UserPlaylistTrack>.unmodifiable(tracks),
      extra: source.extra,
    );
  }

  Future<void> _persistCache(PlaylistsState target) async {
    final storage = _cacheStorage;
    if (storage == null) {
      return;
    }
    try {
      await storage.saveSnapshot(
        PlaylistsCacheSnapshot(
          userId: _authCubit?.state.user?.id ?? _activeUserId,
          playlists: target.playlists,
          cachedAt: target.lastUpdatedAt ?? _clock().toUtc(),
        ),
      );
    } catch (_) {
      // Cache persistence is best-effort.
    }
  }

  static Set<String> _withoutKey(Set<String> source, String key) =>
      Set<String>.unmodifiable(source.where((item) => item != key));

  bool _isListStale(int epoch, CancelToken token) =>
      isClosed || epoch != _listEpoch || token.isCancelled;

  bool _isDetailStale(int epoch, CancelToken token) =>
      isClosed || epoch != _detailEpoch || token.isCancelled;

  void _cancelListRequest() {
    if (_listCancelToken != null && !_listCancelToken!.isCancelled) {
      _listCancelToken!.cancel('Superseded by newer playlists request.');
    }
    _listCancelToken = null;
  }

  void _cancelDetailRequest() {
    if (_detailCancelToken != null && !_detailCancelToken!.isCancelled) {
      _detailCancelToken!.cancel(
        'Superseded by newer playlist detail request.',
      );
    }
    _detailCancelToken = null;
  }

  void _emitSafe(PlaylistsState nextState) {
    if (!isClosed) {
      emit(nextState);
    }
  }

  @override
  Future<void> close() async {
    _listEpoch++;
    _detailEpoch++;
    _cancelListRequest();
    _cancelDetailRequest();
    await _authSubscription?.cancel();
    _authSubscription = null;
    return super.close();
  }
}
