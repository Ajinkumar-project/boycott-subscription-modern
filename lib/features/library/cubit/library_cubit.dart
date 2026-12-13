import 'dart:async';

import 'package:boycott_subscription/core/constants/api_constants.dart';
import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/errors/app_failure_mapper.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_cubit.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_state.dart';
import 'package:boycott_subscription/features/catalog/utils/catalog_item_helpers.dart';
import 'package:boycott_subscription/features/library/cubit/library_state.dart';
import 'package:boycott_subscription/features/library/models/library_models.dart';
import 'package:boycott_subscription/features/library/repositories/library_repository.dart';
import 'package:boycott_subscription/features/library/services/library_cache_storage.dart';
import 'package:boycott_subscription/features/playback/bloc/player_bloc.dart';
import 'package:dio/dio.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// State manager for the authenticated user's Personal Library
/// (`/api/library/`, favorites, saved albums, followed artists, and saved
/// provider playlists).
class LibraryCubit extends Cubit<LibraryState> {
  LibraryCubit({
    required LibraryRepository libraryRepository,
    LibraryCacheStorage? cacheStorage,
    AuthCubit? authCubit,
    PlayerBloc? playerBloc,
    DateTime Function()? clock,
  }) : _libraryRepository = libraryRepository,
       _cacheStorage = cacheStorage,
       _authCubit = authCubit,
       _playerBloc = playerBloc,
       _clock = clock ?? DateTime.now,
       _activeUserId = authCubit?.state.user?.id,
       super(const LibraryState.initial()) {
    _bindAuthLifecycle();
  }

  final LibraryRepository _libraryRepository;
  final LibraryCacheStorage? _cacheStorage;
  final AuthCubit? _authCubit;
  final PlayerBloc? _playerBloc;
  final DateTime Function() _clock;

  StreamSubscription<AuthState>? _authSubscription;
  int? _activeUserId;
  int _epoch = 0;
  CancelToken? _overviewCancelToken;
  Future<void>? _inFlightOverview;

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
        } else if (state.status == LibraryStatus.initial ||
            state.status == LibraryStatus.unauthenticated) {
          unawaited(loadLibrary());
        }
      }
    });
  }

  Future<void> _handleSignedOut() async {
    _activeUserId = null;
    _epoch++;
    _cancelOverview();
    await _cacheStorage?.clear();
    if (!isClosed) {
      emit(
        const LibraryState(
          status: LibraryStatus.unauthenticated,
          error: AuthenticationFailure(
            message: 'Sign in to view your personal library.',
            code: ApiErrorCodes.unauthorized,
            statusCode: 401,
          ),
        ),
      );
    }
  }

  Future<void> _resetForAccountChange() async {
    _epoch++;
    _cancelOverview();
    await _cacheStorage?.clear();
    if (!isClosed) {
      emit(const LibraryState.initial());
      await loadLibrary(forceRefresh: true);
    }
  }

  /// Loads `GET /api/library/`, deduplicating concurrent calls and optionally
  /// hydrating user-scoped cache before refreshing from the backend.
  Future<void> loadLibrary({bool forceRefresh = false}) {
    if (_inFlightOverview != null) {
      return _inFlightOverview!;
    }
    if (!forceRefresh &&
        !state.isFromCache &&
        (state.status == LibraryStatus.loaded ||
            state.status == LibraryStatus.empty)) {
      return Future<void>.value();
    }
    if (_authCubit?.state is AuthUnauthenticated) {
      _emitUnauthenticated();
      return Future<void>.value();
    }

    _cancelOverview();
    final epoch = ++_epoch;
    final cancelToken = CancelToken();
    _overviewCancelToken = cancelToken;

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
              status: LibraryStatus.loaded,
              favorites: cached.favorites,
              albums: cached.albums,
              artists: cached.artists,
              providerPlaylists: cached.providerPlaylists,
              isFromCache: true,
              lastUpdatedAt: cached.cachedAt,
            );
          }
        }

        final keepContent = working.hasAnyContent;
        _emitSafe(
          working.copyWith(
            status: keepContent ? working.status : LibraryStatus.loading,
            isRefreshing: keepContent,
            clearError: true,
            clearMutationError: true,
          ),
        );

        final overview = await _libraryRepository.getLibraryOverview(
          cancelToken: cancelToken,
        );
        if (_isStale(epoch, cancelToken)) {
          return;
        }

        final hasContent =
            overview.favorites.isNotEmpty ||
            overview.albums.isNotEmpty ||
            overview.artists.isNotEmpty ||
            overview.providerPlaylists.isNotEmpty;
        final nextState = working.copyWith(
          status: hasContent ? LibraryStatus.loaded : LibraryStatus.empty,
          favorites: overview.favorites,
          albums: overview.albums,
          artists: overview.artists,
          providerPlaylists: overview.providerPlaylists,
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
            LibraryState(status: LibraryStatus.unauthenticated, error: failure),
          );
          return;
        }

        final nextStatus = failure is NetworkFailure
            ? LibraryStatus.offline
            : (state.hasAnyContent ? state.status : LibraryStatus.error);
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
        if (identical(_overviewCancelToken, cancelToken)) {
          _overviewCancelToken = null;
        }
        if (identical(_inFlightOverview, future)) {
          _inFlightOverview = null;
        }
      }
    }();

    _inFlightOverview = future;
    return future;
  }

  /// Refreshes the full personal library overview from the backend.
  Future<void> refresh() => loadLibrary(forceRefresh: true);

  /// Refreshes only favorites (`GET /api/library/favorites/`).
  Future<void> loadFavorites() async {
    if (_authCubit?.state is AuthUnauthenticated) {
      _emitUnauthenticated();
      return;
    }
    final epoch = _epoch;
    try {
      final items = await _libraryRepository.listFavorites();
      if (isClosed || epoch != _epoch) return;
      final nextState = _withResolvedStatus(
        state.copyWith(
          favorites: items,
          isFromCache: false,
          lastUpdatedAt: _clock().toUtc(),
          clearError: true,
        ),
      );
      _emitSafe(nextState);
      await _persistCache(nextState);
    } catch (error, stackTrace) {
      if (isClosed || epoch != _epoch) return;
      _handleCollectionError(AppFailureMapper.mapError(error, stackTrace));
    }
  }

  /// Refreshes only saved albums (`GET /api/library/albums/`).
  Future<void> loadSavedAlbums() async {
    if (_authCubit?.state is AuthUnauthenticated) {
      _emitUnauthenticated();
      return;
    }
    final epoch = _epoch;
    try {
      final items = await _libraryRepository.listSavedAlbums();
      if (isClosed || epoch != _epoch) return;
      final nextState = _withResolvedStatus(
        state.copyWith(
          albums: items,
          isFromCache: false,
          lastUpdatedAt: _clock().toUtc(),
          clearError: true,
        ),
      );
      _emitSafe(nextState);
      await _persistCache(nextState);
    } catch (error, stackTrace) {
      if (isClosed || epoch != _epoch) return;
      _handleCollectionError(AppFailureMapper.mapError(error, stackTrace));
    }
  }

  /// Refreshes only followed artists (`GET /api/library/artists/`).
  Future<void> loadFollowedArtists() async {
    if (_authCubit?.state is AuthUnauthenticated) {
      _emitUnauthenticated();
      return;
    }
    final epoch = _epoch;
    try {
      final items = await _libraryRepository.listFollowedArtists();
      if (isClosed || epoch != _epoch) return;
      final nextState = _withResolvedStatus(
        state.copyWith(
          artists: items,
          isFromCache: false,
          lastUpdatedAt: _clock().toUtc(),
          clearError: true,
        ),
      );
      _emitSafe(nextState);
      await _persistCache(nextState);
    } catch (error, stackTrace) {
      if (isClosed || epoch != _epoch) return;
      _handleCollectionError(AppFailureMapper.mapError(error, stackTrace));
    }
  }

  /// Refreshes only saved provider playlists
  /// (`GET /api/library/provider-playlists/`).
  Future<void> loadSavedProviderPlaylists() async {
    if (_authCubit?.state is AuthUnauthenticated) {
      _emitUnauthenticated();
      return;
    }
    final epoch = _epoch;
    try {
      final items = await _libraryRepository.listSavedProviderPlaylists();
      if (isClosed || epoch != _epoch) return;
      final nextState = _withResolvedStatus(
        state.copyWith(
          providerPlaylists: items,
          isFromCache: false,
          lastUpdatedAt: _clock().toUtc(),
          clearError: true,
        ),
      );
      _emitSafe(nextState);
      await _persistCache(nextState);
    } catch (error, stackTrace) {
      if (isClosed || epoch != _epoch) return;
      _handleCollectionError(AppFailureMapper.mapError(error, stackTrace));
    }
  }

  /// Saves or removes [song] in favorites with optimistic update and exact
  /// rollback on failure.
  Future<bool> toggleFavorite(NormalizedSong song) {
    final existing = state.findFavorite(song.effectiveProviderId);
    if (existing != null) {
      return removeFavorite(
        existing.id?.toString() ?? song.effectiveProviderId,
        matchingSong: song,
      );
    }
    return saveFavorite(song);
  }

  /// Saves [song] to `POST /api/library/favorites/`.
  Future<bool> saveFavorite(NormalizedSong song) async {
    final canonicalId = song.effectiveProviderId;
    if (canonicalId.isEmpty) {
      _emitSafe(
        state.copyWith(
          mutationError: const ValidationFailure(
            message: 'Track provider identifier is required.',
            code: 'VALIDATION_ERROR',
            statusCode: 400,
          ),
        ),
      );
      return false;
    }
    if (_requireAuthenticatedForMutation() == false) {
      return false;
    }
    if (state.pendingFavoriteIds.contains(canonicalId)) {
      return false;
    }

    final previousFavorites = state.favorites;
    final previousStatus = state.status;
    final optimisticItem = LibraryFavoriteItem(
      createdAt: _clock().toUtc(),
      song: song,
    );
    final updatedFavorites = state.isFavoriteSong(canonicalId)
        ? previousFavorites
        : <LibraryFavoriteItem>[optimisticItem, ...previousFavorites];

    _emitSafe(
      _withResolvedStatus(
        state.copyWith(
          favorites: updatedFavorites,
          pendingFavoriteIds: <String>{
            ...state.pendingFavoriteIds,
            canonicalId,
          },
          clearMutationError: true,
        ),
      ),
    );

    final epoch = _epoch;
    try {
      final result = await _libraryRepository.saveFavorite(
        SaveFavoriteRequest.withSong(song),
      );
      if (isClosed || epoch != _epoch) return false;
      final reconciled = <LibraryFavoriteItem>[
        result.item,
        for (final item in state.favorites)
          if (item.song.effectiveProviderId != canonicalId &&
              item.song.effectiveProviderId !=
                  result.item.song.effectiveProviderId)
            item,
      ];
      final nextState = _withResolvedStatus(
        state.copyWith(
          favorites: reconciled,
          pendingFavoriteIds: _withoutKey(
            state.pendingFavoriteIds,
            canonicalId,
          ),
          lastUpdatedAt: _clock().toUtc(),
          clearMutationError: true,
        ),
      );
      _emitSafe(nextState);
      await _persistCache(nextState);
      return true;
    } catch (error, stackTrace) {
      if (isClosed || epoch != _epoch) return false;
      final failure = AppFailureMapper.mapError(error, stackTrace);
      _emitSafe(
        state.copyWith(
          status: previousStatus,
          favorites: previousFavorites,
          pendingFavoriteIds: _withoutKey(
            state.pendingFavoriteIds,
            canonicalId,
          ),
          mutationError: failure,
        ),
      );
      return false;
    }
  }

  /// Removes a favorite using `itemId` (`provider_id` or numeric record `id`).
  Future<bool> removeFavorite(
    String itemId, {
    NormalizedSong? matchingSong,
  }) async {
    final trimmedId = itemId.trim();
    final canonicalKey =
        matchingSong?.effectiveProviderId ??
        CatalogItemHelpers.extractProviderId(trimmedId);
    final lockKey = canonicalKey.isNotEmpty ? canonicalKey : trimmedId;
    if (trimmedId.isEmpty || lockKey.isEmpty) {
      return false;
    }
    if (!_requireAuthenticatedForMutation()) {
      return false;
    }
    if (state.pendingFavoriteIds.contains(lockKey)) {
      return false;
    }

    final existing =
        state.findFavorite(trimmedId) ??
        (canonicalKey.isNotEmpty ? state.findFavorite(canonicalKey) : null);
    final deleteIdentifier =
        existing?.id?.toString() ??
        (trimmedId.isNotEmpty ? trimmedId : canonicalKey);

    final previousFavorites = state.favorites;
    final previousStatus = state.status;
    final nextFavorites = previousFavorites
        .where(
          (item) =>
              item.id?.toString() != trimmedId &&
              item.song.effectiveProviderId != canonicalKey &&
              item.song.id != trimmedId,
        )
        .toList(growable: false);

    _emitSafe(
      _withResolvedStatus(
        state.copyWith(
          favorites: nextFavorites,
          pendingFavoriteIds: <String>{...state.pendingFavoriteIds, lockKey},
          clearMutationError: true,
        ),
      ),
    );

    final epoch = _epoch;
    try {
      await _libraryRepository.removeFavorite(deleteIdentifier);
      if (isClosed || epoch != _epoch) return false;
      final nextState = _withResolvedStatus(
        state.copyWith(
          favorites: nextFavorites,
          pendingFavoriteIds: _withoutKey(state.pendingFavoriteIds, lockKey),
          lastUpdatedAt: _clock().toUtc(),
          clearMutationError: true,
        ),
      );
      _emitSafe(nextState);
      await _persistCache(nextState);
      return true;
    } catch (error, stackTrace) {
      if (isClosed || epoch != _epoch) return false;
      _emitSafe(
        state.copyWith(
          status: previousStatus,
          favorites: previousFavorites,
          pendingFavoriteIds: _withoutKey(state.pendingFavoriteIds, lockKey),
          mutationError: AppFailureMapper.mapError(error, stackTrace),
        ),
      );
      return false;
    }
  }

  /// Toggles whether [album] is saved in the user's library.
  Future<bool> toggleAlbum(NormalizedAlbum album) {
    final canonicalId = CatalogItemHelpers.effectiveAlbumId(album);
    final existing = state.findSavedAlbum(canonicalId);
    if (existing != null) {
      return removeAlbum(existing.id?.toString() ?? canonicalId);
    }
    return saveAlbum(album);
  }

  /// Saves [album] via `POST /api/library/albums/`.
  Future<bool> saveAlbum(NormalizedAlbum album) async {
    final canonicalId = CatalogItemHelpers.effectiveAlbumId(album);
    if (canonicalId.isEmpty || !_requireAuthenticatedForMutation()) {
      return false;
    }
    if (state.pendingAlbumIds.contains(canonicalId)) {
      return false;
    }

    final previousAlbums = state.albums;
    final previousStatus = state.status;
    final optimistic = LibraryAlbumItem(
      createdAt: _clock().toUtc(),
      album: album,
    );
    final updatedAlbums = state.isAlbumSaved(canonicalId)
        ? previousAlbums
        : <LibraryAlbumItem>[optimistic, ...previousAlbums];

    _emitSafe(
      _withResolvedStatus(
        state.copyWith(
          albums: updatedAlbums,
          pendingAlbumIds: <String>{...state.pendingAlbumIds, canonicalId},
          clearMutationError: true,
        ),
      ),
    );

    final epoch = _epoch;
    try {
      final result = await _libraryRepository.saveAlbum(
        SaveAlbumRequest.withAlbum(album),
      );
      if (isClosed || epoch != _epoch) return false;
      final savedCanonical = CatalogItemHelpers.effectiveAlbumId(
        result.item.album,
      );
      final reconciled = <LibraryAlbumItem>[
        result.item,
        for (final item in state.albums)
          if (CatalogItemHelpers.effectiveAlbumId(item.album) != canonicalId &&
              CatalogItemHelpers.effectiveAlbumId(item.album) != savedCanonical)
            item,
      ];
      final nextState = _withResolvedStatus(
        state.copyWith(
          albums: reconciled,
          pendingAlbumIds: _withoutKey(state.pendingAlbumIds, canonicalId),
          lastUpdatedAt: _clock().toUtc(),
          clearMutationError: true,
        ),
      );
      _emitSafe(nextState);
      await _persistCache(nextState);
      return true;
    } catch (error, stackTrace) {
      if (isClosed || epoch != _epoch) return false;
      _emitSafe(
        state.copyWith(
          status: previousStatus,
          albums: previousAlbums,
          pendingAlbumIds: _withoutKey(state.pendingAlbumIds, canonicalId),
          mutationError: AppFailureMapper.mapError(error, stackTrace),
        ),
      );
      return false;
    }
  }

  /// Removes a saved album by [itemId].
  Future<bool> removeAlbum(String itemId) async {
    final trimmed = itemId.trim();
    final canonicalId = CatalogItemHelpers.extractProviderId(trimmed);
    final lockKey = canonicalId.isNotEmpty ? canonicalId : trimmed;
    if (trimmed.isEmpty ||
        lockKey.isEmpty ||
        !_requireAuthenticatedForMutation()) {
      return false;
    }
    if (state.pendingAlbumIds.contains(lockKey)) {
      return false;
    }

    final existing = state.findSavedAlbum(trimmed);
    final deleteIdentifier = existing?.id?.toString() ?? trimmed;
    final previousAlbums = state.albums;
    final previousStatus = state.status;
    final nextAlbums = previousAlbums
        .where(
          (item) =>
              item.id?.toString() != trimmed &&
              CatalogItemHelpers.effectiveAlbumId(item.album) != canonicalId &&
              item.album.id != trimmed,
        )
        .toList(growable: false);

    _emitSafe(
      _withResolvedStatus(
        state.copyWith(
          albums: nextAlbums,
          pendingAlbumIds: <String>{...state.pendingAlbumIds, lockKey},
          clearMutationError: true,
        ),
      ),
    );

    final epoch = _epoch;
    try {
      await _libraryRepository.removeAlbum(deleteIdentifier);
      if (isClosed || epoch != _epoch) return false;
      final nextState = _withResolvedStatus(
        state.copyWith(
          albums: nextAlbums,
          pendingAlbumIds: _withoutKey(state.pendingAlbumIds, lockKey),
          lastUpdatedAt: _clock().toUtc(),
          clearMutationError: true,
        ),
      );
      _emitSafe(nextState);
      await _persistCache(nextState);
      return true;
    } catch (error, stackTrace) {
      if (isClosed || epoch != _epoch) return false;
      _emitSafe(
        state.copyWith(
          status: previousStatus,
          albums: previousAlbums,
          pendingAlbumIds: _withoutKey(state.pendingAlbumIds, lockKey),
          mutationError: AppFailureMapper.mapError(error, stackTrace),
        ),
      );
      return false;
    }
  }

  /// Toggles whether [artist] is followed in `/api/library/artists/`.
  Future<bool> toggleArtist(NormalizedArtist artist) {
    final canonicalId = CatalogItemHelpers.effectiveArtistId(artist);
    final existing = state.findFollowedArtist(canonicalId);
    if (existing != null) {
      return removeArtist(existing.id?.toString() ?? canonicalId);
    }
    return saveArtist(artist);
  }

  /// Follows [artist] via `POST /api/library/artists/`.
  Future<bool> saveArtist(NormalizedArtist artist) async {
    final canonicalId = CatalogItemHelpers.effectiveArtistId(artist);
    if (canonicalId.isEmpty || !_requireAuthenticatedForMutation()) {
      return false;
    }
    if (state.pendingArtistIds.contains(canonicalId)) {
      return false;
    }

    final previousArtists = state.artists;
    final previousStatus = state.status;
    final optimistic = LibraryArtistItem(
      createdAt: _clock().toUtc(),
      artist: artist,
    );
    final updatedArtists = state.isArtistFollowed(canonicalId)
        ? previousArtists
        : <LibraryArtistItem>[optimistic, ...previousArtists];

    _emitSafe(
      _withResolvedStatus(
        state.copyWith(
          artists: updatedArtists,
          pendingArtistIds: <String>{...state.pendingArtistIds, canonicalId},
          clearMutationError: true,
        ),
      ),
    );

    final epoch = _epoch;
    try {
      final result = await _libraryRepository.saveArtist(
        SaveArtistRequest.withArtist(artist),
      );
      if (isClosed || epoch != _epoch) return false;
      final savedCanonical = CatalogItemHelpers.effectiveArtistId(
        result.item.artist,
      );
      final reconciled = <LibraryArtistItem>[
        result.item,
        for (final item in state.artists)
          if (CatalogItemHelpers.effectiveArtistId(item.artist) !=
                  canonicalId &&
              CatalogItemHelpers.effectiveArtistId(item.artist) !=
                  savedCanonical)
            item,
      ];
      final nextState = _withResolvedStatus(
        state.copyWith(
          artists: reconciled,
          pendingArtistIds: _withoutKey(state.pendingArtistIds, canonicalId),
          lastUpdatedAt: _clock().toUtc(),
          clearMutationError: true,
        ),
      );
      _emitSafe(nextState);
      await _persistCache(nextState);
      return true;
    } catch (error, stackTrace) {
      if (isClosed || epoch != _epoch) return false;
      _emitSafe(
        state.copyWith(
          status: previousStatus,
          artists: previousArtists,
          pendingArtistIds: _withoutKey(state.pendingArtistIds, canonicalId),
          mutationError: AppFailureMapper.mapError(error, stackTrace),
        ),
      );
      return false;
    }
  }

  /// Unfollows an artist by [itemId].
  Future<bool> removeArtist(String itemId) async {
    final trimmed = itemId.trim();
    final canonicalId = CatalogItemHelpers.extractProviderId(trimmed);
    final lockKey = canonicalId.isNotEmpty ? canonicalId : trimmed;
    if (trimmed.isEmpty ||
        lockKey.isEmpty ||
        !_requireAuthenticatedForMutation()) {
      return false;
    }
    if (state.pendingArtistIds.contains(lockKey)) {
      return false;
    }

    final existing = state.findFollowedArtist(trimmed);
    final deleteIdentifier = existing?.id?.toString() ?? trimmed;
    final previousArtists = state.artists;
    final previousStatus = state.status;
    final nextArtists = previousArtists
        .where(
          (item) =>
              item.id?.toString() != trimmed &&
              CatalogItemHelpers.effectiveArtistId(item.artist) !=
                  canonicalId &&
              item.artist.id != trimmed,
        )
        .toList(growable: false);

    _emitSafe(
      _withResolvedStatus(
        state.copyWith(
          artists: nextArtists,
          pendingArtistIds: <String>{...state.pendingArtistIds, lockKey},
          clearMutationError: true,
        ),
      ),
    );

    final epoch = _epoch;
    try {
      await _libraryRepository.removeArtist(deleteIdentifier);
      if (isClosed || epoch != _epoch) return false;
      final nextState = _withResolvedStatus(
        state.copyWith(
          artists: nextArtists,
          pendingArtistIds: _withoutKey(state.pendingArtistIds, lockKey),
          lastUpdatedAt: _clock().toUtc(),
          clearMutationError: true,
        ),
      );
      _emitSafe(nextState);
      await _persistCache(nextState);
      return true;
    } catch (error, stackTrace) {
      if (isClosed || epoch != _epoch) return false;
      _emitSafe(
        state.copyWith(
          status: previousStatus,
          artists: previousArtists,
          pendingArtistIds: _withoutKey(state.pendingArtistIds, lockKey),
          mutationError: AppFailureMapper.mapError(error, stackTrace),
        ),
      );
      return false;
    }
  }

  /// Toggles saving an editorial/provider playlist (distinct from user-owned
  /// playlists) via `/api/library/provider-playlists/`.
  Future<bool> toggleProviderPlaylist(NormalizedPlaylist playlist) {
    final canonicalToken = CatalogItemHelpers.effectivePlaylistToken(playlist);
    final existing = state.findSavedProviderPlaylist(canonicalToken);
    if (existing != null) {
      return removeProviderPlaylist(existing.id?.toString() ?? canonicalToken);
    }
    return saveProviderPlaylist(playlist);
  }

  /// Saves a provider playlist via `POST /api/library/provider-playlists/`.
  Future<bool> saveProviderPlaylist(NormalizedPlaylist playlist) async {
    final canonicalToken = CatalogItemHelpers.effectivePlaylistToken(playlist);
    if (canonicalToken.isEmpty || !_requireAuthenticatedForMutation()) {
      return false;
    }
    if (state.pendingProviderPlaylistKeys.contains(canonicalToken)) {
      return false;
    }

    final previousPlaylists = state.providerPlaylists;
    final previousStatus = state.status;
    final optimistic = LibraryProviderPlaylistItem(
      createdAt: _clock().toUtc(),
      playlist: playlist,
    );
    final updatedPlaylists = state.isProviderPlaylistSaved(canonicalToken)
        ? previousPlaylists
        : <LibraryProviderPlaylistItem>[optimistic, ...previousPlaylists];

    _emitSafe(
      _withResolvedStatus(
        state.copyWith(
          providerPlaylists: updatedPlaylists,
          pendingProviderPlaylistKeys: <String>{
            ...state.pendingProviderPlaylistKeys,
            canonicalToken,
          },
          clearMutationError: true,
        ),
      ),
    );

    final epoch = _epoch;
    try {
      final result = await _libraryRepository.saveProviderPlaylist(
        SaveProviderPlaylistRequest.withPlaylist(playlist),
      );
      if (isClosed || epoch != _epoch) return false;
      final savedToken = CatalogItemHelpers.effectivePlaylistToken(
        result.item.playlist,
      );
      final reconciled = <LibraryProviderPlaylistItem>[
        result.item,
        for (final item in state.providerPlaylists)
          if (CatalogItemHelpers.effectivePlaylistToken(item.playlist) !=
                  canonicalToken &&
              CatalogItemHelpers.effectivePlaylistToken(item.playlist) !=
                  savedToken)
            item,
      ];
      final nextState = _withResolvedStatus(
        state.copyWith(
          providerPlaylists: reconciled,
          pendingProviderPlaylistKeys: _withoutKey(
            state.pendingProviderPlaylistKeys,
            canonicalToken,
          ),
          lastUpdatedAt: _clock().toUtc(),
          clearMutationError: true,
        ),
      );
      _emitSafe(nextState);
      await _persistCache(nextState);
      return true;
    } catch (error, stackTrace) {
      if (isClosed || epoch != _epoch) return false;
      _emitSafe(
        state.copyWith(
          status: previousStatus,
          providerPlaylists: previousPlaylists,
          pendingProviderPlaylistKeys: _withoutKey(
            state.pendingProviderPlaylistKeys,
            canonicalToken,
          ),
          mutationError: AppFailureMapper.mapError(error, stackTrace),
        ),
      );
      return false;
    }
  }

  /// Removes a saved provider playlist by [itemId].
  Future<bool> removeProviderPlaylist(String itemId) async {
    final trimmed = itemId.trim();
    if (trimmed.isEmpty || !_requireAuthenticatedForMutation()) {
      return false;
    }
    final existing = state.findSavedProviderPlaylist(trimmed);
    final canonicalToken = existing != null
        ? CatalogItemHelpers.effectivePlaylistToken(existing.playlist)
        : CatalogItemHelpers.extractProviderId(trimmed);
    final lockKey = canonicalToken.isNotEmpty ? canonicalToken : trimmed;
    if (state.pendingProviderPlaylistKeys.contains(lockKey)) {
      return false;
    }

    final deleteIdentifier = existing?.id?.toString() ?? trimmed;
    final previousPlaylists = state.providerPlaylists;
    final previousStatus = state.status;
    final nextPlaylists = previousPlaylists
        .where(
          (item) =>
              item.id?.toString() != trimmed &&
              CatalogItemHelpers.effectivePlaylistToken(item.playlist) !=
                  canonicalToken &&
              item.playlist.urlToken != trimmed &&
              item.playlist.id != trimmed,
        )
        .toList(growable: false);

    _emitSafe(
      _withResolvedStatus(
        state.copyWith(
          providerPlaylists: nextPlaylists,
          pendingProviderPlaylistKeys: <String>{
            ...state.pendingProviderPlaylistKeys,
            lockKey,
          },
          clearMutationError: true,
        ),
      ),
    );

    final epoch = _epoch;
    try {
      await _libraryRepository.removeProviderPlaylist(deleteIdentifier);
      if (isClosed || epoch != _epoch) return false;
      final nextState = _withResolvedStatus(
        state.copyWith(
          providerPlaylists: nextPlaylists,
          pendingProviderPlaylistKeys: _withoutKey(
            state.pendingProviderPlaylistKeys,
            lockKey,
          ),
          lastUpdatedAt: _clock().toUtc(),
          clearMutationError: true,
        ),
      );
      _emitSafe(nextState);
      await _persistCache(nextState);
      return true;
    } catch (error, stackTrace) {
      if (isClosed || epoch != _epoch) return false;
      _emitSafe(
        state.copyWith(
          status: previousStatus,
          providerPlaylists: previousPlaylists,
          pendingProviderPlaylistKeys: _withoutKey(
            state.pendingProviderPlaylistKeys,
            lockKey,
          ),
          mutationError: AppFailureMapper.mapError(error, stackTrace),
        ),
      );
      return false;
    }
  }

  /// Plays saved favorites via the shared [PlayerBloc] queue starting at [startIndex].
  void playFavorites({int startIndex = 0}) {
    final songs = state.favorites
        .map((item) => item.song)
        .toList(growable: false);
    if (songs.isEmpty) {
      return;
    }
    CatalogItemHelpers.playSongs(
      _playerBloc,
      songs,
      initialIndex: startIndex,
      sourceContext: 'library_favorites',
    );
  }

  /// Enqueues [song] from the personal library into [PlayerBloc].
  void addFavoriteToQueue(NormalizedSong song, {bool playNext = false}) {
    CatalogItemHelpers.enqueueSong(
      _playerBloc,
      song,
      playNext: playNext,
      sourceContext: 'library_favorites',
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
            message: 'Sign in to manage your personal library.',
            code: ApiErrorCodes.unauthorized,
            statusCode: 401,
          ),
        ),
      );
      return false;
    }
    return true;
  }

  void _emitUnauthenticated() {
    _emitSafe(
      const LibraryState(
        status: LibraryStatus.unauthenticated,
        error: AuthenticationFailure(
          message: 'Sign in to view your personal library.',
          code: ApiErrorCodes.unauthorized,
          statusCode: 401,
        ),
      ),
    );
  }

  void _handleCollectionError(AppFailure failure) {
    if (failure is AuthenticationFailure) {
      unawaited(_cacheStorage?.clear());
      _emitSafe(
        LibraryState(status: LibraryStatus.unauthenticated, error: failure),
      );
      return;
    }
    _emitSafe(
      state.copyWith(
        status: state.hasAnyContent
            ? state.status
            : (failure is NetworkFailure
                  ? LibraryStatus.offline
                  : LibraryStatus.error),
        error: failure,
      ),
    );
  }

  LibraryState _withResolvedStatus(LibraryState candidate) {
    if (candidate.status == LibraryStatus.unauthenticated) {
      return candidate;
    }
    return candidate.copyWith(
      status: candidate.hasAnyContent
          ? LibraryStatus.loaded
          : LibraryStatus.empty,
    );
  }

  Future<void> _persistCache(LibraryState target) async {
    final storage = _cacheStorage;
    if (storage == null) {
      return;
    }
    try {
      await storage.saveSnapshot(
        LibraryCacheSnapshot(
          userId: _authCubit?.state.user?.id ?? _activeUserId,
          favorites: target.favorites,
          albums: target.albums,
          artists: target.artists,
          providerPlaylists: target.providerPlaylists,
          cachedAt: target.lastUpdatedAt ?? _clock().toUtc(),
        ),
      );
    } catch (_) {
      // Cache persistence is best-effort.
    }
  }

  static Set<String> _withoutKey(Set<String> source, String key) =>
      Set<String>.unmodifiable(source.where((item) => item != key));

  bool _isStale(int epoch, CancelToken token) =>
      isClosed || epoch != _epoch || token.isCancelled;

  void _cancelOverview() {
    if (_overviewCancelToken != null && !_overviewCancelToken!.isCancelled) {
      _overviewCancelToken!.cancel('Superseded by newer library request.');
    }
    _overviewCancelToken = null;
  }

  void _emitSafe(LibraryState nextState) {
    if (!isClosed) {
      emit(nextState);
    }
  }

  @override
  Future<void> close() async {
    _epoch++;
    _cancelOverview();
    await _authSubscription?.cancel();
    _authSubscription = null;
    return super.close();
  }
}
