import 'dart:async';

import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/errors/app_failure_mapper.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_cubit.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_state.dart';
import 'package:boycott_subscription/features/catalog/cubit/catalog_detail_status.dart';
import 'package:boycott_subscription/features/catalog/cubit/song_detail_state.dart';
import 'package:boycott_subscription/features/catalog/repositories/catalog_repository.dart';
import 'package:boycott_subscription/features/catalog/utils/catalog_item_helpers.dart';
import 'package:boycott_subscription/features/library/models/library_models.dart';
import 'package:boycott_subscription/features/library/repositories/library_repository.dart';
import 'package:boycott_subscription/features/playback/bloc/player_bloc.dart';
import 'package:dio/dio.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// State manager for song detail (`GET /api/songs/<provider_song_id>/`),
/// favorite toggling (`/api/library/favorites/`), and playback dispatch.
class SongDetailCubit extends Cubit<SongDetailState> {
  SongDetailCubit({
    required CatalogRepository catalogRepository,
    LibraryRepository? libraryRepository,
    AuthCubit? authCubit,
    PlayerBloc? playerBloc,
  }) : _catalogRepository = catalogRepository,
       _libraryRepository = libraryRepository,
       _authCubit = authCubit,
       _playerBloc = playerBloc,
       super(const SongDetailState.initial());

  final CatalogRepository _catalogRepository;
  final LibraryRepository? _libraryRepository;
  final AuthCubit? _authCubit;
  final PlayerBloc? _playerBloc;

  int _epoch = 0;
  CancelToken? _cancelToken;
  Future<void>? _inFlightLoad;
  String? _inFlightId;

  /// Loads song details for [providerSongId], deduplicating repeated rebuilds
  /// for the same song unless [forceRefresh] is true.
  Future<void> loadSong(String providerSongId, {bool forceRefresh = false}) {
    final normalizedId = CatalogItemHelpers.extractProviderId(providerSongId);
    if (normalizedId.isEmpty) {
      _emitSafe(
        state.copyWith(
          status: CatalogDetailStatus.error,
          error: const ValidationFailure(
            message: 'provider_song_id is required.',
            code: 'VALIDATION_ERROR',
            statusCode: 400,
          ),
        ),
      );
      return Future<void>.value();
    }

    if (_inFlightLoad != null && _inFlightId == normalizedId) {
      return _inFlightLoad!;
    }
    if (!forceRefresh &&
        state.songId == normalizedId &&
        state.status == CatalogDetailStatus.loaded &&
        state.hasSong) {
      return Future<void>.value();
    }

    _cancelActiveRequest();
    final epoch = ++_epoch;
    final cancelToken = CancelToken();
    _cancelToken = cancelToken;
    _inFlightId = normalizedId;

    final preserveExisting = state.songId == normalizedId && state.hasSong;

    late final Future<void> future;
    future = () async {
      _emitSafe(
        SongDetailState(
          status: preserveExisting ? state.status : CatalogDetailStatus.loading,
          songId: normalizedId,
          song: preserveExisting ? state.song : null,
          isFavorite: preserveExisting ? state.isFavorite : false,
          libraryRecordId: preserveExisting ? state.libraryRecordId : null,
          isRefreshing: preserveExisting,
        ),
      );

      try {
        final song = await _catalogRepository.getSongDetail(
          normalizedId,
          cancelToken: cancelToken,
        );
        if (_isStale(epoch, cancelToken)) {
          return;
        }

        _emitSafe(
          state.copyWith(
            status: CatalogDetailStatus.loaded,
            songId: normalizedId,
            song: song,
            isRefreshing: false,
            clearError: true,
          ),
        );

        await _syncFavoriteStatus(
          song.effectiveProviderId,
          epoch: epoch,
          cancelToken: cancelToken,
        );
      } catch (error, stackTrace) {
        if (_isStale(epoch, cancelToken)) {
          return;
        }
        final failure = AppFailureMapper.mapError(error, stackTrace);
        if (failure.code == 'REQUEST_CANCELLED') {
          return;
        }
        final nextStatus = preserveExisting && failure is! NotFoundFailure
            ? state.status
            : mapFailureToCatalogDetailStatus(failure);
        _emitSafe(
          state.copyWith(
            status: nextStatus,
            isRefreshing: false,
            error: failure,
          ),
        );
      } finally {
        if (identical(_cancelToken, cancelToken)) {
          _cancelToken = null;
        }
        if (identical(_inFlightLoad, future)) {
          _inFlightLoad = null;
          _inFlightId = null;
        }
      }
    }();

    _inFlightLoad = future;
    return future;
  }

  /// Refreshes the currently loaded song.
  Future<void> refresh() {
    final targetId = state.songId;
    if (targetId == null || targetId.isEmpty) {
      return Future<void>.value();
    }
    return loadSong(targetId, forceRefresh: true);
  }

  /// Toggles favorite persistence via `/api/library/favorites/` when library
  /// sync is available.
  Future<void> toggleFavorite() async {
    final song = state.song;
    final repo = _libraryRepository;
    if (song == null || repo == null || state.isTogglingFavorite) {
      return;
    }

    if (_authCubit?.state is AuthUnauthenticated) {
      _emitSafe(
        state.copyWith(
          libraryError: const AuthenticationFailure(
            message: 'Sign in to manage favorite songs.',
            code: 'UNAUTHORIZED',
            statusCode: 401,
          ),
        ),
      );
      return;
    }

    final previousFavorite = state.isFavorite;
    final previousRecordId = state.libraryRecordId;
    final targetFavorite = !previousFavorite;

    _emitSafe(
      state.copyWith(
        isFavorite: targetFavorite,
        isTogglingFavorite: true,
        clearLibraryError: true,
      ),
    );

    try {
      if (targetFavorite) {
        final result = await repo.saveFavorite(
          SaveFavoriteRequest.withSong(song),
        );
        if (!isClosed) {
          _emitSafe(
            state.copyWith(
              isFavorite: true,
              libraryRecordId:
                  result.item.id?.toString() ?? song.effectiveProviderId,
              isTogglingFavorite: false,
              clearLibraryError: true,
            ),
          );
        }
      } else {
        await repo.removeFavorite(previousRecordId ?? song.effectiveProviderId);
        if (!isClosed) {
          _emitSafe(
            state.copyWith(
              isFavorite: false,
              clearLibraryRecordId: true,
              isTogglingFavorite: false,
              clearLibraryError: true,
            ),
          );
        }
      }
    } catch (error, stackTrace) {
      if (!isClosed) {
        _emitSafe(
          state.copyWith(
            isFavorite: previousFavorite,
            libraryRecordId: previousRecordId,
            isTogglingFavorite: false,
            libraryError: AppFailureMapper.mapError(error, stackTrace),
          ),
        );
      }
    }
  }

  /// Dispatches playback for the loaded song through [PlayerBloc].
  void playSong() {
    final song = state.song;
    if (song == null) {
      return;
    }
    CatalogItemHelpers.playSingleSong(
      _playerBloc,
      song,
      sourceContext: 'song_detail:${song.effectiveProviderId}',
    );
  }

  /// Adds the loaded song to the [PlayerBloc] queue (or inserts next).
  void addToQueue({bool playNext = false}) {
    final song = state.song;
    if (song == null) {
      return;
    }
    CatalogItemHelpers.enqueueSong(
      _playerBloc,
      song,
      playNext: playNext,
      sourceContext: 'song_detail:${song.effectiveProviderId}',
    );
  }

  Future<void> _syncFavoriteStatus(
    String providerId, {
    required int epoch,
    required CancelToken cancelToken,
  }) async {
    final repo = _libraryRepository;
    if (repo == null || _authCubit?.state is AuthUnauthenticated) {
      return;
    }
    try {
      final favorites = await repo.listFavorites(cancelToken: cancelToken);
      if (_isStale(epoch, cancelToken)) {
        return;
      }
      LibraryFavoriteItem? matched;
      for (final item in favorites) {
        if (item.song.effectiveProviderId == providerId ||
            item.song.id == state.song?.id) {
          matched = item;
          break;
        }
      }
      _emitSafe(
        state.copyWith(
          isFavorite: matched != null,
          libraryRecordId: matched?.id?.toString(),
          clearLibraryRecordId: matched?.id == null,
        ),
      );
    } catch (_) {
      // Library lookup is non-blocking; song detail stays visible.
    }
  }

  bool _isStale(int epoch, CancelToken token) =>
      isClosed || epoch != _epoch || token.isCancelled;

  void _cancelActiveRequest() {
    if (_cancelToken != null && !_cancelToken!.isCancelled) {
      _cancelToken!.cancel('Superseded by newer song detail request.');
    }
    _cancelToken = null;
  }

  void _emitSafe(SongDetailState nextState) {
    if (!isClosed) {
      emit(nextState);
    }
  }

  @override
  Future<void> close() async {
    _epoch++;
    _cancelActiveRequest();
    return super.close();
  }
}
