import 'dart:async';

import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/errors/app_failure_mapper.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_cubit.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_state.dart';
import 'package:boycott_subscription/features/catalog/cubit/catalog_detail_status.dart';
import 'package:boycott_subscription/features/catalog/cubit/provider_playlist_detail_state.dart';
import 'package:boycott_subscription/features/catalog/repositories/catalog_repository.dart';
import 'package:boycott_subscription/features/catalog/utils/catalog_item_helpers.dart';
import 'package:boycott_subscription/features/library/models/library_models.dart';
import 'package:boycott_subscription/features/library/repositories/library_repository.dart';
import 'package:boycott_subscription/features/playback/bloc/player_bloc.dart';
import 'package:dio/dio.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// State manager for curated/provider playlists
/// (`GET /api/provider-playlists/<token>/`), 1-indexed track pagination or
/// `full=true`, `/api/library/provider-playlists/` persistence, and playback.
class ProviderPlaylistDetailCubit extends Cubit<ProviderPlaylistDetailState> {
  ProviderPlaylistDetailCubit({
    required CatalogRepository catalogRepository,
    LibraryRepository? libraryRepository,
    AuthCubit? authCubit,
    PlayerBloc? playerBloc,
    this.defaultPageSize = 50,
  }) : _catalogRepository = catalogRepository,
       _libraryRepository = libraryRepository,
       _authCubit = authCubit,
       _playerBloc = playerBloc,
       super(const ProviderPlaylistDetailState.initial());

  final CatalogRepository _catalogRepository;
  final LibraryRepository? _libraryRepository;
  final AuthCubit? _authCubit;
  final PlayerBloc? _playerBloc;
  final int defaultPageSize;

  int _epoch = 0;
  CancelToken? _cancelToken;
  Future<void>? _inFlightLoad;
  String? _inFlightKey;

  /// Loads playlist metadata and tracks for [providerPlaylistToken].
  Future<void> loadPlaylist(
    String providerPlaylistToken, {
    int? pageSize,
    bool full = false,
    bool forceRefresh = false,
  }) {
    final normalizedToken = providerPlaylistToken.trim();
    if (normalizedToken.isEmpty) {
      _emitSafe(
        state.copyWith(
          status: CatalogDetailStatus.error,
          error: const ValidationFailure(
            message: 'provider_playlist_token is required.',
            code: 'VALIDATION_ERROR',
            statusCode: 400,
          ),
        ),
      );
      return Future<void>.value();
    }

    final resolvedPageSize = pageSize ?? defaultPageSize;
    final requestKey = '$normalizedToken::1::$full::$resolvedPageSize';
    if (_inFlightLoad != null && _inFlightKey == requestKey) {
      return _inFlightLoad!;
    }
    if (!forceRefresh &&
        state.playlistToken == normalizedToken &&
        (!full || state.isFullLoaded) &&
        (state.status == CatalogDetailStatus.loaded ||
            state.status == CatalogDetailStatus.empty) &&
        state.hasPlaylist) {
      return Future<void>.value();
    }

    _cancelActiveRequest();
    final epoch = ++_epoch;
    final cancelToken = CancelToken();
    _cancelToken = cancelToken;
    _inFlightKey = requestKey;

    final preserveExisting =
        state.playlistToken == normalizedToken && state.hasPlaylist;

    late final Future<void> future;
    future = () async {
      _emitSafe(
        ProviderPlaylistDetailState(
          status: preserveExisting ? state.status : CatalogDetailStatus.loading,
          playlistToken: normalizedToken,
          playlist: preserveExisting ? state.playlist : null,
          songs: preserveExisting ? state.songs : const <NormalizedSong>[],
          currentPage: preserveExisting ? state.currentPage : 1,
          pageSize: resolvedPageSize,
          hasMoreTracks: preserveExisting ? state.hasMoreTracks : false,
          isFullLoaded: preserveExisting ? state.isFullLoaded : false,
          isSaved: preserveExisting ? state.isSaved : false,
          libraryRecordId: preserveExisting ? state.libraryRecordId : null,
          isRefreshing: preserveExisting,
        ),
      );

      try {
        final playlist = await _catalogRepository.getProviderPlaylistDetail(
          normalizedToken,
          page: 1,
          pageSize: resolvedPageSize,
          full: full,
          cancelToken: cancelToken,
        );
        if (_isStale(epoch, cancelToken)) {
          return;
        }

        final hasMore = _computeHasMore(
          loadedCount: playlist.songs.length,
          receivedCount: playlist.songs.length,
          trackCount: playlist.trackCount,
          pageSize: resolvedPageSize,
          full: full,
        );

        _emitSafe(
          state.copyWith(
            status: playlist.songs.isEmpty
                ? CatalogDetailStatus.empty
                : CatalogDetailStatus.loaded,
            playlistToken: normalizedToken,
            playlist: playlist,
            songs: playlist.songs,
            currentPage: 1,
            pageSize: resolvedPageSize,
            hasMoreTracks: hasMore,
            isFullLoaded: full || !hasMore,
            isRefreshing: false,
            clearError: true,
            clearLoadMoreError: true,
          ),
        );

        await _syncSavedPlaylistStatus(
          playlist,
          lookupToken: normalizedToken,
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
          _inFlightKey = null;
        }
      }
    }();

    _inFlightLoad = future;
    return future;
  }

  /// Loads the next 1-indexed page of tracks for the active playlist, guarding
  /// against duplicate pagination requests.
  Future<void> loadMoreTracks() {
    final token = state.playlistToken;
    if (token == null ||
        token.isEmpty ||
        state.isFullLoaded ||
        !state.hasMoreTracks ||
        state.isLoading ||
        state.isRefreshing ||
        state.isLoadingMore) {
      return Future<void>.value();
    }

    final nextPage = state.currentPage + 1;
    final requestKey = '$token::$nextPage::false::${state.pageSize}';
    if (_inFlightLoad != null && _inFlightKey == requestKey) {
      return _inFlightLoad!;
    }

    final epoch = ++_epoch;
    final cancelToken = CancelToken();
    _cancelToken = cancelToken;
    _inFlightKey = requestKey;

    late final Future<void> future;
    future = () async {
      _emitSafe(state.copyWith(isLoadingMore: true, clearLoadMoreError: true));

      try {
        final nextPlaylist = await _catalogRepository.getProviderPlaylistDetail(
          token,
          page: nextPage,
          pageSize: state.pageSize,
          full: false,
          cancelToken: cancelToken,
        );
        if (_isStale(epoch, cancelToken) || state.playlistToken != token) {
          return;
        }

        final seen = <String>{
          for (final s in state.songs) s.effectiveProviderId,
        };
        final merged = <NormalizedSong>[
          ...state.songs,
          for (final s in nextPlaylist.songs)
            if (seen.add(s.effectiveProviderId)) s,
        ];

        final totalCount =
            nextPlaylist.trackCount ?? state.playlist?.trackCount;
        final hasMore = _computeHasMore(
          loadedCount: merged.length,
          receivedCount: nextPlaylist.songs.length,
          trackCount: totalCount,
          pageSize: state.pageSize,
          full: false,
        );

        _emitSafe(
          state.copyWith(
            status: merged.isEmpty
                ? CatalogDetailStatus.empty
                : CatalogDetailStatus.loaded,
            playlist: nextPlaylist.title.isNotEmpty
                ? nextPlaylist
                : state.playlist,
            songs: merged,
            currentPage: nextPage,
            hasMoreTracks: hasMore,
            isFullLoaded: !hasMore,
            isLoadingMore: false,
            clearLoadMoreError: true,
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
        _emitSafe(state.copyWith(isLoadingMore: false, loadMoreError: failure));
      } finally {
        if (identical(_cancelToken, cancelToken)) {
          _cancelToken = null;
        }
        if (identical(_inFlightLoad, future)) {
          _inFlightLoad = null;
          _inFlightKey = null;
        }
      }
    }();

    _inFlightLoad = future;
    return future;
  }

  /// Refreshes the currently loaded playlist from page 1.
  Future<void> refresh({bool full = false}) {
    final token = state.playlistToken;
    if (token == null || token.isEmpty) {
      return Future<void>.value();
    }
    return loadPlaylist(
      token,
      pageSize: state.pageSize,
      full: full || state.isFullLoaded,
      forceRefresh: true,
    );
  }

  /// Toggles saved provider playlist state via `/api/library/provider-playlists/`.
  Future<void> toggleSaved() async {
    final playlist = state.playlist;
    final repo = _libraryRepository;
    if (playlist == null || repo == null || state.isTogglingSaved) {
      return;
    }

    if (_authCubit?.state is AuthUnauthenticated) {
      _emitSafe(
        state.copyWith(
          libraryError: const AuthenticationFailure(
            message: 'Sign in to save playlists to your library.',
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
    final canonicalToken = playlist.urlToken?.trim().isNotEmpty == true
        ? playlist.urlToken!.trim()
        : (state.playlistToken ??
              CatalogItemHelpers.effectivePlaylistToken(playlist));

    _emitSafe(
      state.copyWith(
        isSaved: targetSaved,
        isTogglingSaved: true,
        clearLibraryError: true,
      ),
    );

    try {
      if (targetSaved) {
        final result = await repo.saveProviderPlaylist(
          SaveProviderPlaylistRequest.withPlaylist(playlist),
        );
        if (!isClosed) {
          _emitSafe(
            state.copyWith(
              isSaved: true,
              libraryRecordId: result.item.id?.toString() ?? canonicalToken,
              isTogglingSaved: false,
              clearLibraryError: true,
            ),
          );
        }
      } else {
        await repo.removeProviderPlaylist(previousRecordId ?? canonicalToken);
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

  /// Plays playlist tracks from [startIndex] via [PlayerBloc].
  void playPlaylist({int startIndex = 0}) {
    if (state.songs.isEmpty) {
      return;
    }
    CatalogItemHelpers.playSongs(
      _playerBloc,
      state.songs,
      initialIndex: startIndex,
      sourceContext: 'provider_playlist:${state.playlistToken ?? ''}',
    );
  }

  /// Appends or inserts a single playlist track next in [PlayerBloc].
  void addTrackToQueue(NormalizedSong song, {bool playNext = false}) {
    CatalogItemHelpers.enqueueSong(
      _playerBloc,
      song,
      playNext: playNext,
      sourceContext: 'provider_playlist:${state.playlistToken ?? ''}',
    );
  }

  /// Appends all loaded playlist tracks to the active [PlayerBloc] queue.
  void addPlaylistToQueue() {
    CatalogItemHelpers.enqueueSongs(
      _playerBloc,
      state.songs,
      sourceContext: 'provider_playlist:${state.playlistToken ?? ''}',
    );
  }

  static bool _computeHasMore({
    required int loadedCount,
    required int receivedCount,
    required int? trackCount,
    required int pageSize,
    required bool full,
  }) {
    if (full || receivedCount == 0) {
      return false;
    }
    if (trackCount != null) {
      return loadedCount < trackCount;
    }
    return receivedCount >= pageSize;
  }

  Future<void> _syncSavedPlaylistStatus(
    NormalizedPlaylist playlist, {
    required String lookupToken,
    required int epoch,
    required CancelToken cancelToken,
  }) async {
    final repo = _libraryRepository;
    if (repo == null || _authCubit?.state is AuthUnauthenticated) {
      return;
    }
    try {
      final saved = await repo.listSavedProviderPlaylists(
        cancelToken: cancelToken,
      );
      if (_isStale(epoch, cancelToken)) {
        return;
      }
      final canonicalProviderId = CatalogItemHelpers.extractProviderId(
        playlist.id,
        providerId: playlist.providerId,
        urlToken: playlist.urlToken,
      );
      LibraryProviderPlaylistItem? matched;
      for (final item in saved) {
        final itemProviderId = CatalogItemHelpers.extractProviderId(
          item.playlist.id,
          providerId: item.playlist.providerId,
          urlToken: item.playlist.urlToken,
        );
        if (item.playlist.id == playlist.id ||
            (canonicalProviderId.isNotEmpty &&
                itemProviderId == canonicalProviderId) ||
            (item.playlist.urlToken != null &&
                item.playlist.urlToken == lookupToken)) {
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
      _cancelToken!.cancel('Superseded by newer provider playlist request.');
    }
    _cancelToken = null;
  }

  void _emitSafe(ProviderPlaylistDetailState nextState) {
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
