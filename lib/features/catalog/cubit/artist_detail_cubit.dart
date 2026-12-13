import 'dart:async';

import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/errors/app_failure_mapper.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_cubit.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_state.dart';
import 'package:boycott_subscription/features/catalog/cubit/artist_detail_state.dart';
import 'package:boycott_subscription/features/catalog/cubit/catalog_detail_status.dart';
import 'package:boycott_subscription/features/catalog/repositories/catalog_repository.dart';
import 'package:boycott_subscription/features/catalog/utils/catalog_item_helpers.dart';
import 'package:boycott_subscription/features/library/models/library_models.dart';
import 'package:boycott_subscription/features/library/repositories/library_repository.dart';
import 'package:boycott_subscription/features/playback/bloc/player_bloc.dart';
import 'package:dio/dio.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// State manager for artist detail (`GET /api/artists/<provider_artist_id>/`),
/// 0-indexed paginated catalog songs (`/songs/?page=0`), artist follow toggling
/// (`/api/library/artists/`), and [PlayerBloc] playback.
class ArtistDetailCubit extends Cubit<ArtistDetailState> {
  ArtistDetailCubit({
    required CatalogRepository catalogRepository,
    LibraryRepository? libraryRepository,
    AuthCubit? authCubit,
    PlayerBloc? playerBloc,
  }) : _catalogRepository = catalogRepository,
       _libraryRepository = libraryRepository,
       _authCubit = authCubit,
       _playerBloc = playerBloc,
       super(const ArtistDetailState.initial());

  final CatalogRepository _catalogRepository;
  final LibraryRepository? _libraryRepository;
  final AuthCubit? _authCubit;
  final PlayerBloc? _playerBloc;

  int _epoch = 0;
  CancelToken? _detailCancelToken;
  CancelToken? _songsCancelToken;
  Future<void>? _inFlightDetailLoad;
  String? _inFlightArtistId;
  Future<void>? _inFlightSongsLoad;
  String? _inFlightSongsKey;

  /// Loads artist overview and optionally triggers page 0 of the full artist
  /// songs catalog, deduplicating identical in-flight or loaded calls.
  Future<void> loadArtist(
    String providerArtistId, {
    bool loadSongs = true,
    bool forceRefresh = false,
  }) {
    final normalizedId = CatalogItemHelpers.extractProviderId(providerArtistId);
    if (normalizedId.isEmpty) {
      _emitSafe(
        state.copyWith(
          status: CatalogDetailStatus.error,
          error: const ValidationFailure(
            message: 'provider_artist_id is required.',
            code: 'VALIDATION_ERROR',
            statusCode: 400,
          ),
        ),
      );
      return Future<void>.value();
    }

    if (_inFlightDetailLoad != null && _inFlightArtistId == normalizedId) {
      return _inFlightDetailLoad!;
    }
    if (!forceRefresh &&
        state.artistId == normalizedId &&
        (state.status == CatalogDetailStatus.loaded ||
            state.status == CatalogDetailStatus.empty) &&
        state.hasArtist) {
      return Future<void>.value();
    }

    _cancelAllRequests();
    final epoch = ++_epoch;
    final cancelToken = CancelToken();
    _detailCancelToken = cancelToken;
    _inFlightArtistId = normalizedId;

    final preserveExisting = state.artistId == normalizedId && state.hasArtist;

    late final Future<void> future;
    future = () async {
      _emitSafe(
        ArtistDetailState(
          status: preserveExisting ? state.status : CatalogDetailStatus.loading,
          artistId: normalizedId,
          artist: preserveExisting ? state.artist : null,
          songs: preserveExisting ? state.songs : const <NormalizedSong>[],
          songsPage: preserveExisting ? state.songsPage : -1,
          songsTotal: preserveExisting ? state.songsTotal : null,
          hasMoreSongs: preserveExisting ? state.hasMoreSongs : false,
          isFollowed: preserveExisting ? state.isFollowed : false,
          libraryRecordId: preserveExisting ? state.libraryRecordId : null,
          isRefreshing: preserveExisting,
        ),
      );

      try {
        final artist = await _catalogRepository.getArtistDetail(
          normalizedId,
          cancelToken: cancelToken,
        );
        if (_isStale(epoch, cancelToken)) {
          return;
        }

        final isEmpty =
            artist.topSongs.isEmpty &&
            artist.topAlbums.isEmpty &&
            artist.name.trim().isEmpty;

        _emitSafe(
          state.copyWith(
            status: isEmpty
                ? CatalogDetailStatus.empty
                : CatalogDetailStatus.loaded,
            artistId: normalizedId,
            artist: artist,
            songsTotal: artist.topSongsTotal ?? state.songsTotal,
            isRefreshing: false,
            clearError: true,
          ),
        );

        await Future.wait(<Future<void>>[
          _syncFollowedStatus(
            CatalogItemHelpers.effectiveArtistId(artist),
            epoch: epoch,
            cancelToken: cancelToken,
          ),
          if (loadSongs)
            _loadSongsPageInternal(
              normalizedId,
              page: 0,
              epoch: epoch,
              append: false,
            ),
        ]);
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
        if (identical(_detailCancelToken, cancelToken)) {
          _detailCancelToken = null;
        }
        if (identical(_inFlightDetailLoad, future)) {
          _inFlightDetailLoad = null;
          _inFlightArtistId = null;
        }
      }
    }();

    _inFlightDetailLoad = future;
    return future;
  }

  /// Refreshes artist metadata and resets song pagination to page 0.
  Future<void> refresh() {
    final targetId = state.artistId;
    if (targetId == null || targetId.isEmpty) {
      return Future<void>.value();
    }
    return loadArtist(targetId, forceRefresh: true);
  }

  /// Loads the next 0-indexed page of artist catalog songs, guarding against
  /// duplicate calls and computing completion from cumulative count instead of
  /// `ArtistSongsPage.hasMore` (which under-estimates final partial pages).
  Future<void> loadMoreSongs() {
    final artistId = state.artistId;
    if (artistId == null ||
        artistId.isEmpty ||
        state.isSongsLoading ||
        state.isLoadingMoreSongs) {
      return Future<void>.value();
    }

    if (state.songsPage >= 0 && !state.hasMoreSongs) {
      return Future<void>.value();
    }

    final nextPage = state.songsPage < 0 ? 0 : state.songsPage + 1;
    final requestKey = '$artistId::$nextPage';
    if (_inFlightSongsLoad != null && _inFlightSongsKey == requestKey) {
      return _inFlightSongsLoad!;
    }

    return _loadSongsPageInternal(
      artistId,
      page: nextPage,
      epoch: _epoch,
      append: nextPage > 0,
    );
  }

  Future<void> _loadSongsPageInternal(
    String artistId, {
    required int page,
    required int epoch,
    required bool append,
  }) {
    final requestKey = '$artistId::$page';
    if (_inFlightSongsLoad != null && _inFlightSongsKey == requestKey) {
      return _inFlightSongsLoad!;
    }

    if (!append &&
        _songsCancelToken != null &&
        !_songsCancelToken!.isCancelled) {
      _songsCancelToken!.cancel('Superseded by newer artist songs page.');
    }

    final cancelToken = CancelToken();
    _songsCancelToken = cancelToken;
    _inFlightSongsKey = requestKey;

    late final Future<void> future;
    future = () async {
      _emitSafe(
        state.copyWith(
          isSongsLoading: !append && state.songs.isEmpty,
          isLoadingMoreSongs: append,
          clearSongsError: true,
        ),
      );

      try {
        final pageResult = await _catalogRepository.getArtistSongs(
          artistId,
          page: page,
          cancelToken: cancelToken,
        );
        if (_isStale(epoch, cancelToken) || state.artistId != artistId) {
          return;
        }

        final List<NormalizedSong> mergedSongs;
        if (append) {
          final seen = <String>{
            for (final s in state.songs) s.effectiveProviderId,
          };
          mergedSongs = <NormalizedSong>[
            ...state.songs,
            for (final s in pageResult.songs)
              if (seen.add(s.effectiveProviderId)) s,
          ];
        } else {
          mergedSongs = pageResult.songs;
        }

        final totalCount =
            pageResult.total ?? state.songsTotal ?? state.artist?.topSongsTotal;
        // Authoritative completion check using accumulated songs vs total rather
        // than `ArtistSongsPage.hasMore` ((page + 1) * pageLength < total),
        // which stays true on smaller trailing pages.
        final hasMore =
            pageResult.songs.isNotEmpty &&
            totalCount != null &&
            mergedSongs.length < totalCount;

        _emitSafe(
          state.copyWith(
            songs: mergedSongs,
            songsPage: pageResult.page,
            songsTotal: totalCount,
            hasMoreSongs: hasMore,
            isSongsLoading: false,
            isLoadingMoreSongs: false,
            clearSongsError: true,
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
        _emitSafe(
          state.copyWith(
            isSongsLoading: false,
            isLoadingMoreSongs: false,
            songsError: failure,
          ),
        );
      } finally {
        if (identical(_songsCancelToken, cancelToken)) {
          _songsCancelToken = null;
        }
        if (identical(_inFlightSongsLoad, future)) {
          _inFlightSongsLoad = null;
          _inFlightSongsKey = null;
        }
      }
    }();

    _inFlightSongsLoad = future;
    return future;
  }

  /// Toggles followed artist state via `/api/library/artists/`.
  Future<void> toggleFollow() async {
    final artist = state.artist;
    final repo = _libraryRepository;
    if (artist == null || repo == null || state.isTogglingFollow) {
      return;
    }

    if (_authCubit?.state is AuthUnauthenticated) {
      _emitSafe(
        state.copyWith(
          libraryError: const AuthenticationFailure(
            message: 'Sign in to follow artists.',
            code: 'UNAUTHORIZED',
            statusCode: 401,
          ),
        ),
      );
      return;
    }

    final previousFollowed = state.isFollowed;
    final previousRecordId = state.libraryRecordId;
    final targetFollowed = !previousFollowed;
    final canonicalId = CatalogItemHelpers.effectiveArtistId(artist);

    _emitSafe(
      state.copyWith(
        isFollowed: targetFollowed,
        isTogglingFollow: true,
        clearLibraryError: true,
      ),
    );

    try {
      if (targetFollowed) {
        final result = await repo.saveArtist(
          SaveArtistRequest.withArtist(artist),
        );
        if (!isClosed) {
          _emitSafe(
            state.copyWith(
              isFollowed: true,
              libraryRecordId: result.item.id?.toString() ?? canonicalId,
              isTogglingFollow: false,
              clearLibraryError: true,
            ),
          );
        }
      } else {
        await repo.removeArtist(previousRecordId ?? canonicalId);
        if (!isClosed) {
          _emitSafe(
            state.copyWith(
              isFollowed: false,
              clearLibraryRecordId: true,
              isTogglingFollow: false,
              clearLibraryError: true,
            ),
          );
        }
      }
    } catch (error, stackTrace) {
      if (!isClosed) {
        _emitSafe(
          state.copyWith(
            isFollowed: previousFollowed,
            libraryRecordId: previousRecordId,
            isTogglingFollow: false,
            libraryError: AppFailureMapper.mapError(error, stackTrace),
          ),
        );
      }
    }
  }

  /// Plays [state.topSongs] (falling back to [state.songs]) from [startIndex].
  void playTopSongs({int startIndex = 0}) {
    final queueSource = state.topSongs.isNotEmpty
        ? state.topSongs
        : state.songs;
    if (queueSource.isEmpty) {
      return;
    }
    CatalogItemHelpers.playSongs(
      _playerBloc,
      queueSource,
      initialIndex: startIndex,
      sourceContext: 'artist_top:${state.artistId ?? ''}',
    );
  }

  /// Plays the paginated catalog [state.songs] from [startIndex].
  void playCatalogSongs({int startIndex = 0}) {
    final queueSource = state.songs.isNotEmpty ? state.songs : state.topSongs;
    if (queueSource.isEmpty) {
      return;
    }
    CatalogItemHelpers.playSongs(
      _playerBloc,
      queueSource,
      initialIndex: startIndex,
      sourceContext: 'artist_catalog:${state.artistId ?? ''}',
    );
  }

  /// Adds an artist song to the active queue (or plays it next).
  void addSongToQueue(NormalizedSong song, {bool playNext = false}) {
    CatalogItemHelpers.enqueueSong(
      _playerBloc,
      song,
      playNext: playNext,
      sourceContext: 'artist:${state.artistId ?? ''}',
    );
  }

  Future<void> _syncFollowedStatus(
    String canonicalId, {
    required int epoch,
    required CancelToken cancelToken,
  }) async {
    final repo = _libraryRepository;
    if (repo == null || _authCubit?.state is AuthUnauthenticated) {
      return;
    }
    try {
      final artists = await repo.listFollowedArtists(cancelToken: cancelToken);
      if (_isStale(epoch, cancelToken)) {
        return;
      }
      LibraryArtistItem? matched;
      for (final item in artists) {
        final itemCanonical = CatalogItemHelpers.effectiveArtistId(item.artist);
        if (itemCanonical == canonicalId ||
            item.artist.id == state.artist?.id) {
          matched = item;
          break;
        }
      }
      _emitSafe(
        state.copyWith(
          isFollowed: matched != null,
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

  void _cancelAllRequests() {
    if (_detailCancelToken != null && !_detailCancelToken!.isCancelled) {
      _detailCancelToken!.cancel('Superseded by newer artist request.');
    }
    _detailCancelToken = null;
    if (_songsCancelToken != null && !_songsCancelToken!.isCancelled) {
      _songsCancelToken!.cancel('Superseded by newer artist request.');
    }
    _songsCancelToken = null;
  }

  void _emitSafe(ArtistDetailState nextState) {
    if (!isClosed) {
      emit(nextState);
    }
  }

  @override
  Future<void> close() async {
    _epoch++;
    _cancelAllRequests();
    return super.close();
  }
}
