import 'dart:async';

import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/errors/app_failure_mapper.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_cubit.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_state.dart';
import 'package:boycott_subscription/features/catalog/cubit/album_detail_state.dart';
import 'package:boycott_subscription/features/catalog/cubit/catalog_detail_status.dart';
import 'package:boycott_subscription/features/catalog/repositories/catalog_repository.dart';
import 'package:boycott_subscription/features/catalog/utils/catalog_item_helpers.dart';
import 'package:boycott_subscription/features/library/models/library_models.dart';
import 'package:boycott_subscription/features/library/repositories/library_repository.dart';
import 'package:boycott_subscription/features/playback/bloc/player_bloc.dart';
import 'package:dio/dio.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// State manager for album detail (`GET /api/albums/<provider_album_id>/`),
/// saved album toggling (`/api/library/albums/`), and tracklist playback.
class AlbumDetailCubit extends Cubit<AlbumDetailState> {
  AlbumDetailCubit({
    required CatalogRepository catalogRepository,
    LibraryRepository? libraryRepository,
    AuthCubit? authCubit,
    PlayerBloc? playerBloc,
  }) : _catalogRepository = catalogRepository,
       _libraryRepository = libraryRepository,
       _authCubit = authCubit,
       _playerBloc = playerBloc,
       super(const AlbumDetailState.initial());

  final CatalogRepository _catalogRepository;
  final LibraryRepository? _libraryRepository;
  final AuthCubit? _authCubit;
  final PlayerBloc? _playerBloc;

  int _epoch = 0;
  CancelToken? _cancelToken;
  Future<void>? _inFlightLoad;
  String? _inFlightId;

  /// Loads album details and tracks for [providerAlbumId], deduplicating
  /// repeat rebuild calls unless [forceRefresh] is true.
  Future<void> loadAlbum(String providerAlbumId, {bool forceRefresh = false}) {
    final normalizedId = CatalogItemHelpers.extractProviderId(providerAlbumId);
    if (normalizedId.isEmpty) {
      _emitSafe(
        state.copyWith(
          status: CatalogDetailStatus.error,
          error: const ValidationFailure(
            message: 'provider_album_id is required.',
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
        state.albumId == normalizedId &&
        (state.status == CatalogDetailStatus.loaded ||
            state.status == CatalogDetailStatus.empty) &&
        state.hasAlbum) {
      return Future<void>.value();
    }

    _cancelActiveRequest();
    final epoch = ++_epoch;
    final cancelToken = CancelToken();
    _cancelToken = cancelToken;
    _inFlightId = normalizedId;

    final preserveExisting = state.albumId == normalizedId && state.hasAlbum;

    late final Future<void> future;
    future = () async {
      _emitSafe(
        AlbumDetailState(
          status: preserveExisting ? state.status : CatalogDetailStatus.loading,
          albumId: normalizedId,
          album: preserveExisting ? state.album : null,
          isSaved: preserveExisting ? state.isSaved : false,
          libraryRecordId: preserveExisting ? state.libraryRecordId : null,
          isRefreshing: preserveExisting,
        ),
      );

      try {
        final album = await _catalogRepository.getAlbumDetail(
          normalizedId,
          cancelToken: cancelToken,
        );
        if (_isStale(epoch, cancelToken)) {
          return;
        }

        _emitSafe(
          state.copyWith(
            status: album.songs.isEmpty
                ? CatalogDetailStatus.empty
                : CatalogDetailStatus.loaded,
            albumId: normalizedId,
            album: album,
            isRefreshing: false,
            clearError: true,
          ),
        );

        await _syncSavedAlbumStatus(
          CatalogItemHelpers.effectiveAlbumId(album),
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

  /// Refreshes the currently loaded album.
  Future<void> refresh() {
    final targetId = state.albumId;
    if (targetId == null || targetId.isEmpty) {
      return Future<void>.value();
    }
    return loadAlbum(targetId, forceRefresh: true);
  }

  /// Toggles saved album state via `/api/library/albums/`.
  Future<void> toggleSaved() async {
    final album = state.album;
    final repo = _libraryRepository;
    if (album == null || repo == null || state.isTogglingSaved) {
      return;
    }

    if (_authCubit?.state is AuthUnauthenticated) {
      _emitSafe(
        state.copyWith(
          libraryError: const AuthenticationFailure(
            message: 'Sign in to save albums to your library.',
            code: 'UNAUTHORIZED',
            statusCode: 401,
          ),
        ),
      );
      return;
    }

    final previousSaved = state.isSaved;
    final previousRecordId = state.libraryRecordId;
    final targetSaved = !previousSaved;
    final canonicalId = CatalogItemHelpers.effectiveAlbumId(album);

    _emitSafe(
      state.copyWith(
        isSaved: targetSaved,
        isTogglingSaved: true,
        clearLibraryError: true,
      ),
    );

    try {
      if (targetSaved) {
        final result = await repo.saveAlbum(SaveAlbumRequest.withAlbum(album));
        if (!isClosed) {
          _emitSafe(
            state.copyWith(
              isSaved: true,
              libraryRecordId: result.item.id?.toString() ?? canonicalId,
              isTogglingSaved: false,
              clearLibraryError: true,
            ),
          );
        }
      } else {
        await repo.removeAlbum(previousRecordId ?? canonicalId);
        if (!isClosed) {
          _emitSafe(
            state.copyWith(
              isSaved: false,
              clearLibraryRecordId: true,
              isTogglingSaved: false,
              clearLibraryError: true,
            ),
          );
        }
      }
    } catch (error, stackTrace) {
      if (!isClosed) {
        _emitSafe(
          state.copyWith(
            isSaved: previousSaved,
            libraryRecordId: previousRecordId,
            isTogglingSaved: false,
            libraryError: AppFailureMapper.mapError(error, stackTrace),
          ),
        );
      }
    }
  }

  /// Plays the album starting from [startIndex] via [PlayerBloc].
  void playAlbum({int startIndex = 0}) {
    final songs = state.songs;
    if (songs.isEmpty) {
      return;
    }
    CatalogItemHelpers.playSongs(
      _playerBloc,
      songs,
      initialIndex: startIndex,
      sourceContext: 'album:${state.albumId ?? ''}',
    );
  }

  /// Queues a single track from the album (or inserts it next).
  void addTrackToQueue(NormalizedSong song, {bool playNext = false}) {
    CatalogItemHelpers.enqueueSong(
      _playerBloc,
      song,
      playNext: playNext,
      sourceContext: 'album:${state.albumId ?? ''}',
    );
  }

  /// Appends all tracks from the album to the current queue.
  void addAlbumToQueue() {
    CatalogItemHelpers.enqueueSongs(
      _playerBloc,
      state.songs,
      sourceContext: 'album:${state.albumId ?? ''}',
    );
  }

  Future<void> _syncSavedAlbumStatus(
    String canonicalId, {
    required int epoch,
    required CancelToken cancelToken,
  }) async {
    final repo = _libraryRepository;
    if (repo == null || _authCubit?.state is AuthUnauthenticated) {
      return;
    }
    try {
      final albums = await repo.listSavedAlbums(cancelToken: cancelToken);
      if (_isStale(epoch, cancelToken)) {
        return;
      }
      LibraryAlbumItem? matched;
      for (final item in albums) {
        final itemCanonical = CatalogItemHelpers.effectiveAlbumId(item.album);
        if (itemCanonical == canonicalId || item.album.id == state.album?.id) {
          matched = item;
          break;
        }
      }
      _emitSafe(
        state.copyWith(
          isSaved: matched != null,
          libraryRecordId: matched?.id?.toString(),
          clearLibraryRecordId: matched?.id == null,
        ),
      );
    } catch (_) {
      // Non-blocking library sync.
    }
  }

  bool _isStale(int epoch, CancelToken token) =>
      isClosed || epoch != _epoch || token.isCancelled;

  void _cancelActiveRequest() {
    if (_cancelToken != null && !_cancelToken!.isCancelled) {
      _cancelToken!.cancel('Superseded by newer album detail request.');
    }
    _cancelToken = null;
  }

  void _emitSafe(AlbumDetailState nextState) {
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
