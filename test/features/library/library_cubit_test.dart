import 'dart:async';

import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/network/auth_api_service.dart';
import 'package:boycott_subscription/core/network/models/auth_models.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_cubit.dart';
import 'package:boycott_subscription/features/downloads/models/download_models.dart';
import 'package:boycott_subscription/features/library/cubit/library_cubit.dart';
import 'package:boycott_subscription/features/library/cubit/library_state.dart';
import 'package:boycott_subscription/features/library/models/library_models.dart';
import 'package:boycott_subscription/features/library/repositories/library_repository.dart';
import 'package:boycott_subscription/features/library/services/library_cache_storage.dart';
import 'package:boycott_subscription/features/playback/bloc/player_bloc.dart';
import 'package:boycott_subscription/features/playback/bloc/player_event.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

class _StubAuthApiService implements AuthApiService {
  _StubAuthApiService(this._user);
  UserProfile _user;

  @override
  Future<AuthSessionResponse> login({
    required String email,
    required String password,
    CancelToken? cancelToken,
  }) async {
    return AuthSessionResponse(
      tokens: const AuthTokens(accessToken: 'acc', refreshToken: 'ref'),
      user: _user,
    );
  }

  @override
  Future<void> logout({CancelToken? cancelToken}) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SpyPlayerBloc implements PlayerBloc {
  final List<PlayerEvent> addedEvents = <PlayerEvent>[];

  @override
  void add(PlayerEvent event) {
    addedEvents.add(event);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeLibraryRepository implements LibraryRepository {
  int overviewCalls = 0;
  int saveFavoriteCalls = 0;
  int removeFavoriteCalls = 0;
  final List<String> removedFavoriteIds = <String>[];

  Future<LibraryOverviewResponse> Function(CancelToken? cancelToken)?
  onGetOverview;
  Future<SaveLibraryItemResult<LibraryFavoriteItem>> Function(
    SaveFavoriteRequest req,
  )?
  onSaveFavorite;
  Future<DeleteResourceResponse> Function(String itemId)? onRemoveFavorite;
  Future<SaveLibraryItemResult<LibraryAlbumItem>> Function(SaveAlbumRequest)?
  onSaveAlbum;
  Future<DeleteResourceResponse> Function(String itemId)? onRemoveAlbum;
  Future<SaveLibraryItemResult<LibraryArtistItem>> Function(SaveArtistRequest)?
  onSaveArtist;
  Future<DeleteResourceResponse> Function(String itemId)? onRemoveArtist;
  Future<SaveLibraryItemResult<LibraryProviderPlaylistItem>> Function(
    SaveProviderPlaylistRequest,
  )?
  onSaveProviderPlaylist;
  Future<DeleteResourceResponse> Function(String itemId)?
  onRemoveProviderPlaylist;

  @override
  Future<LibraryOverviewResponse> getLibraryOverview({
    CancelToken? cancelToken,
  }) async {
    overviewCalls++;
    if (onGetOverview != null) {
      return onGetOverview!(cancelToken);
    }
    return const LibraryOverviewResponse();
  }

  @override
  Future<List<LibraryFavoriteItem>> listFavorites({
    CancelToken? cancelToken,
  }) async => const <LibraryFavoriteItem>[];

  @override
  Future<SaveLibraryItemResult<LibraryFavoriteItem>> saveFavorite(
    SaveFavoriteRequest request, {
    CancelToken? cancelToken,
  }) async {
    saveFavoriteCalls++;
    if (onSaveFavorite != null) {
      return onSaveFavorite!(request);
    }
    return SaveLibraryItemResult<LibraryFavoriteItem>(
      item: LibraryFavoriteItem(
        id: 101,
        song:
            request.song ??
            NormalizedSong(
              id: 'jiosaavn:song:${request.providerId ?? 's1'}',
              providerId: request.providerId ?? 's1',
              title: 'Saved Track',
            ),
      ),
      alreadySaved: false,
    );
  }

  @override
  Future<DeleteResourceResponse> removeFavorite(
    String itemId, {
    CancelToken? cancelToken,
  }) async {
    removeFavoriteCalls++;
    removedFavoriteIds.add(itemId);
    if (onRemoveFavorite != null) {
      return onRemoveFavorite!(itemId);
    }
    return const DeleteResourceResponse(deleted: true);
  }

  @override
  Future<List<LibraryAlbumItem>> listSavedAlbums({
    CancelToken? cancelToken,
  }) async => const <LibraryAlbumItem>[];

  @override
  Future<SaveLibraryItemResult<LibraryAlbumItem>> saveAlbum(
    SaveAlbumRequest request, {
    CancelToken? cancelToken,
  }) async {
    if (onSaveAlbum != null) {
      return onSaveAlbum!(request);
    }
    return SaveLibraryItemResult<LibraryAlbumItem>(
      item: LibraryAlbumItem(
        id: 201,
        album:
            request.album ??
            const NormalizedAlbum(id: 'alb1', providerId: 'alb1', title: 'Alb'),
      ),
      alreadySaved: false,
    );
  }

  @override
  Future<DeleteResourceResponse> removeAlbum(
    String itemId, {
    CancelToken? cancelToken,
  }) async {
    if (onRemoveAlbum != null) {
      return onRemoveAlbum!(itemId);
    }
    return const DeleteResourceResponse(deleted: true);
  }

  @override
  Future<List<LibraryArtistItem>> listFollowedArtists({
    CancelToken? cancelToken,
  }) async => const <LibraryArtistItem>[];

  @override
  Future<SaveLibraryItemResult<LibraryArtistItem>> saveArtist(
    SaveArtistRequest request, {
    CancelToken? cancelToken,
  }) async {
    if (onSaveArtist != null) {
      return onSaveArtist!(request);
    }
    return SaveLibraryItemResult<LibraryArtistItem>(
      item: LibraryArtistItem(
        id: 301,
        artist:
            request.artist ??
            const NormalizedArtist(
              id: 'art1',
              providerId: 'art1',
              name: 'Artist',
            ),
      ),
      alreadySaved: false,
    );
  }

  @override
  Future<DeleteResourceResponse> removeArtist(
    String itemId, {
    CancelToken? cancelToken,
  }) async {
    if (onRemoveArtist != null) {
      return onRemoveArtist!(itemId);
    }
    return const DeleteResourceResponse(deleted: true);
  }

  @override
  Future<List<LibraryProviderPlaylistItem>> listSavedProviderPlaylists({
    CancelToken? cancelToken,
  }) async => const <LibraryProviderPlaylistItem>[];

  @override
  Future<SaveLibraryItemResult<LibraryProviderPlaylistItem>>
  saveProviderPlaylist(
    SaveProviderPlaylistRequest request, {
    CancelToken? cancelToken,
  }) async {
    if (onSaveProviderPlaylist != null) {
      return onSaveProviderPlaylist!(request);
    }
    return SaveLibraryItemResult<LibraryProviderPlaylistItem>(
      item: LibraryProviderPlaylistItem(
        id: 401,
        playlist:
            request.playlist ??
            const NormalizedPlaylist(
              id: 'pl1',
              providerId: 'pl1',
              urlToken: 'tok1',
              title: 'Provider Playlist',
            ),
      ),
      alreadySaved: false,
    );
  }

  @override
  Future<DeleteResourceResponse> removeProviderPlaylist(
    String itemId, {
    CancelToken? cancelToken,
  }) async {
    if (onRemoveProviderPlaylist != null) {
      return onRemoveProviderPlaylist!(itemId);
    }
    return const DeleteResourceResponse(deleted: true);
  }
}

void main() {
  const sampleSong = NormalizedSong(
    id: 'jiosaavn:song:s1',
    provider: 'jiosaavn',
    providerId: 's1',
    title: 'Sample Song',
  );
  const sampleAlbum = NormalizedAlbum(
    id: 'jiosaavn:album:a1',
    provider: 'jiosaavn',
    providerId: 'a1',
    title: 'Sample Album',
  );
  const sampleArtist = NormalizedArtist(
    id: 'jiosaavn:artist:ar1',
    provider: 'jiosaavn',
    providerId: 'ar1',
    name: 'Sample Artist',
  );
  const sampleProviderPlaylist = NormalizedPlaylist(
    id: 'jiosaavn:playlist:pp1',
    provider: 'jiosaavn',
    providerId: 'pp1',
    urlToken: 'editorial-mix',
    title: 'Editorial Mix',
  );

  group('LibraryCubit', () {
    test(
      'loads overview once and deduplicates concurrent loadLibrary calls',
      () async {
        final repo = _FakeLibraryRepository();
        final gate = Completer<LibraryOverviewResponse>();
        repo.onGetOverview = (_) => gate.future;

        final cubit = LibraryCubit(
          libraryRepository: repo,
          cacheStorage: InMemoryLibraryCacheStorage(),
        );

        final f1 = cubit.loadLibrary();
        final f2 = cubit.loadLibrary();
        expect(identical(f1, f2), isTrue);
        await Future<void>.delayed(Duration.zero);
        expect(repo.overviewCalls, 1);

        gate.complete(
          LibraryOverviewResponse(
            favorites: <LibraryFavoriteItem>[
              LibraryFavoriteItem(id: 10, song: sampleSong),
            ],
            albums: <LibraryAlbumItem>[
              LibraryAlbumItem(id: 20, album: sampleAlbum),
            ],
            artists: <LibraryArtistItem>[
              LibraryArtistItem(id: 30, artist: sampleArtist),
            ],
            providerPlaylists: <LibraryProviderPlaylistItem>[
              LibraryProviderPlaylistItem(
                id: 40,
                playlist: sampleProviderPlaylist,
              ),
            ],
          ),
        );
        await Future.wait(<Future<void>>[f1, f2]);

        expect(cubit.state.status, LibraryStatus.loaded);
        expect(cubit.state.isFavoriteSong('s1'), isTrue);
        expect(cubit.state.isAlbumSaved('a1'), isTrue);
        expect(cubit.state.isArtistFollowed('ar1'), isTrue);
        expect(cubit.state.isProviderPlaylistSaved('editorial-mix'), isTrue);
        await cubit.close();
      },
    );

    test('maps empty and network offline states cleanly', () async {
      final repo = _FakeLibraryRepository()
        ..onGetOverview = (_) async => const LibraryOverviewResponse();
      final cubit = LibraryCubit(libraryRepository: repo);

      await cubit.loadLibrary();
      expect(cubit.state.status, LibraryStatus.empty);

      repo.onGetOverview = (_) async =>
          throw const NetworkFailure(message: 'No internet');
      await cubit.refresh();
      expect(cubit.state.status, LibraryStatus.offline);
      expect(cubit.state.error, isA<NetworkFailure>());
      await cubit.close();
    });

    test(
      'optimistic favorite toggle rolls back on error and deduplicates concurrent taps',
      () async {
        final repo = _FakeLibraryRepository();
        final saveGate =
            Completer<SaveLibraryItemResult<LibraryFavoriteItem>>();
        repo.onSaveFavorite = (_) => saveGate.future;

        final cubit = LibraryCubit(libraryRepository: repo);

        final firstAttempt = cubit.toggleFavorite(sampleSong);
        expect(cubit.state.isFavoriteSong('s1'), isTrue);
        expect(cubit.state.pendingFavoriteIds, contains('s1'));

        // Duplicate rapid tap while in flight should be ignored.
        final duplicateAttempt = await cubit.toggleFavorite(sampleSong);
        expect(duplicateAttempt, isFalse);
        expect(repo.saveFavoriteCalls, 1);

        saveGate.completeError(const ServerFailure(message: 'Write failed'));
        final ok = await firstAttempt;
        expect(ok, isFalse);
        expect(cubit.state.isFavoriteSong('s1'), isFalse);
        expect(cubit.state.pendingFavoriteIds, isEmpty);
        expect(cubit.state.mutationError, isA<ServerFailure>());
        await cubit.close();
      },
    );

    test(
      'toggles album, artist, and provider playlist with rollback on failure',
      () async {
        final repo = _FakeLibraryRepository();
        final cubit = LibraryCubit(libraryRepository: repo);

        expect(await cubit.toggleAlbum(sampleAlbum), isTrue);
        expect(cubit.state.isAlbumSaved('a1'), isTrue);

        repo.onRemoveAlbum = (_) async =>
            throw const NetworkFailure(message: 'Offline');
        expect(await cubit.toggleAlbum(sampleAlbum), isFalse);
        expect(cubit.state.isAlbumSaved('a1'), isTrue);

        expect(await cubit.toggleArtist(sampleArtist), isTrue);
        expect(cubit.state.isArtistFollowed('ar1'), isTrue);

        expect(
          await cubit.toggleProviderPlaylist(sampleProviderPlaylist),
          isTrue,
        );
        expect(cubit.state.isProviderPlaylistSaved('editorial-mix'), isTrue);
        await cubit.close();
      },
    );

    test(
      'dispatches favorites playback and queue actions to PlayerBloc',
      () async {
        final repo = _FakeLibraryRepository()
          ..onGetOverview = (_) async => LibraryOverviewResponse(
            favorites: <LibraryFavoriteItem>[
              LibraryFavoriteItem(id: 1, song: sampleSong),
            ],
          );
        final playerBloc = _SpyPlayerBloc();
        final cubit = LibraryCubit(
          libraryRepository: repo,
          playerBloc: playerBloc,
        );

        await cubit.loadLibrary();
        cubit.playFavorites(startIndex: 0);
        cubit.addFavoriteToQueue(sampleSong, playNext: true);

        expect(
          playerBloc.addedEvents.whereType<SetQueueRequested>(),
          hasLength(1),
        );
        expect(
          playerBloc.addedEvents.whereType<AddToQueueRequested>(),
          hasLength(1),
        );
        await cubit.close();
      },
    );

    test(
      'clears cache and isolates state on sign-out and account change',
      () async {
        final authApi = _StubAuthApiService(
          const UserProfile(id: 1, email: 'user1@example.com'),
        );
        final authCubit = AuthCubit(
          authApiService: authApi,
          clearLocalSession: () async {},
        );
        final cache = InMemoryLibraryCacheStorage();
        final repo = _FakeLibraryRepository()
          ..onGetOverview = (_) async => LibraryOverviewResponse(
            favorites: <LibraryFavoriteItem>[
              LibraryFavoriteItem(id: 1, song: sampleSong),
            ],
          );
        final cubit = LibraryCubit(
          libraryRepository: repo,
          cacheStorage: cache,
          authCubit: authCubit,
        );

        await authCubit.login(email: 'user1@example.com', password: 'secret');
        await Future<void>.delayed(Duration.zero);
        expect(cubit.state.isFavoriteSong('s1'), isTrue);
        expect(await cache.loadSnapshot(expectedUserId: 1), isNotNull);

        // Sign out clears cache and sets unauthenticated state.
        await authCubit.logout();
        await Future<void>.delayed(Duration.zero);
        expect(cubit.state.status, LibraryStatus.unauthenticated);
        expect(cubit.state.favorites, isEmpty);
        expect(await cache.loadSnapshot(), isNull);

        // Account switch to User 2 never reads User 1 cached data.
        await cache.saveSnapshot(
          LibraryCacheSnapshot(
            userId: 1,
            favorites: <LibraryFavoriteItem>[
              LibraryFavoriteItem(id: 1, song: sampleSong),
            ],
          ),
        );
        repo.onGetOverview = (_) async => const LibraryOverviewResponse();
        authApi._user = const UserProfile(id: 2, email: 'user2@example.com');
        await authCubit.login(email: 'user2@example.com', password: 'secret');
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(cubit.state.favorites, isEmpty);
        expect(await cache.loadSnapshot(expectedUserId: 1), isNull);

        await cubit.close();
        await authCubit.close();
      },
    );
  });
}
