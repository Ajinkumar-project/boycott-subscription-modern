import 'dart:async';

import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/features/catalog/cubit/album_detail_cubit.dart';
import 'package:boycott_subscription/features/catalog/cubit/artist_detail_cubit.dart';
import 'package:boycott_subscription/features/catalog/cubit/catalog_detail_status.dart';
import 'package:boycott_subscription/features/catalog/cubit/provider_playlist_detail_cubit.dart';
import 'package:boycott_subscription/features/catalog/cubit/song_detail_cubit.dart';
import 'package:boycott_subscription/features/catalog/models/catalog_models.dart';
import 'package:boycott_subscription/features/catalog/repositories/catalog_repository.dart';
import 'package:boycott_subscription/features/catalog/utils/catalog_item_helpers.dart';
import 'package:boycott_subscription/features/downloads/models/download_models.dart';
import 'package:boycott_subscription/features/library/models/library_models.dart';
import 'package:boycott_subscription/features/library/repositories/library_repository.dart';
import 'package:boycott_subscription/features/playback/bloc/player_bloc.dart';
import 'package:boycott_subscription/features/playback/bloc/player_event.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeCatalogRepository implements CatalogRepository {
  int songCalls = 0;
  int albumCalls = 0;
  int artistCalls = 0;
  final List<int> artistSongPagesRequested = <int>[];
  final List<({String token, int page, int pageSize, bool full})>
  playlistRequests = <({String token, int page, int pageSize, bool full})>[];

  Future<NormalizedSong> Function(String id, CancelToken? token)? onSongDetail;
  Future<NormalizedAlbum> Function(String id, CancelToken? token)?
  onAlbumDetail;
  Future<NormalizedArtist> Function(String id, CancelToken? token)?
  onArtistDetail;
  Future<ArtistSongsPage> Function(String id, int page, CancelToken? token)?
  onArtistSongs;
  Future<NormalizedPlaylist> Function(
    String token,
    int page,
    int pageSize,
    bool full,
    CancelToken? cancelToken,
  )?
  onPlaylistDetail;

  @override
  Future<NormalizedSong> getSongDetail(
    String providerSongId, {
    CancelToken? cancelToken,
  }) async {
    songCalls++;
    return onSongDetail!(providerSongId, cancelToken);
  }

  @override
  Future<NormalizedAlbum> getAlbumDetail(
    String providerAlbumId, {
    CancelToken? cancelToken,
  }) async {
    albumCalls++;
    return onAlbumDetail!(providerAlbumId, cancelToken);
  }

  @override
  Future<NormalizedArtist> getArtistDetail(
    String providerArtistId, {
    CancelToken? cancelToken,
  }) async {
    artistCalls++;
    return onArtistDetail!(providerArtistId, cancelToken);
  }

  @override
  Future<ArtistSongsPage> getArtistSongs(
    String providerArtistId, {
    int page = 0,
    CancelToken? cancelToken,
  }) async {
    artistSongPagesRequested.add(page);
    return onArtistSongs!(providerArtistId, page, cancelToken);
  }

  @override
  Future<NormalizedPlaylist> getProviderPlaylistDetail(
    String providerPlaylistToken, {
    int page = 1,
    int pageSize = 50,
    bool full = false,
    CancelToken? cancelToken,
  }) async {
    playlistRequests.add((
      token: providerPlaylistToken,
      page: page,
      pageSize: pageSize,
      full: full,
    ));
    return onPlaylistDetail!(
      providerPlaylistToken,
      page,
      pageSize,
      full,
      cancelToken,
    );
  }
}

class _FakeLibraryRepository implements LibraryRepository {
  final List<LibraryFavoriteItem> favorites = <LibraryFavoriteItem>[];
  final List<LibraryAlbumItem> albums = <LibraryAlbumItem>[];
  final List<LibraryArtistItem> artists = <LibraryArtistItem>[];
  final List<LibraryProviderPlaylistItem> playlists =
      <LibraryProviderPlaylistItem>[];

  AppFailure? nextWriteFailure;

  @override
  Future<List<LibraryFavoriteItem>> listFavorites({
    CancelToken? cancelToken,
  }) async => favorites;

  @override
  Future<SaveLibraryItemResult<LibraryFavoriteItem>> saveFavorite(
    SaveFavoriteRequest request, {
    CancelToken? cancelToken,
  }) async {
    if (nextWriteFailure != null) throw nextWriteFailure!;
    final created = LibraryFavoriteItem(id: 101, song: request.song!);
    favorites.add(created);
    return SaveLibraryItemResult<LibraryFavoriteItem>(
      item: created,
      alreadySaved: false,
    );
  }

  @override
  Future<DeleteResourceResponse> removeFavorite(
    String itemId, {
    CancelToken? cancelToken,
  }) async {
    if (nextWriteFailure != null) throw nextWriteFailure!;
    favorites.removeWhere(
      (f) => f.id?.toString() == itemId || f.song.effectiveProviderId == itemId,
    );
    return const DeleteResourceResponse(deleted: true);
  }

  @override
  Future<List<LibraryAlbumItem>> listSavedAlbums({
    CancelToken? cancelToken,
  }) async => albums;

  @override
  Future<SaveLibraryItemResult<LibraryAlbumItem>> saveAlbum(
    SaveAlbumRequest request, {
    CancelToken? cancelToken,
  }) async {
    if (nextWriteFailure != null) throw nextWriteFailure!;
    final created = LibraryAlbumItem(id: 202, album: request.album!);
    albums.add(created);
    return SaveLibraryItemResult<LibraryAlbumItem>(
      item: created,
      alreadySaved: false,
    );
  }

  @override
  Future<DeleteResourceResponse> removeAlbum(
    String itemId, {
    CancelToken? cancelToken,
  }) async {
    albums.removeWhere((a) => a.id?.toString() == itemId);
    return const DeleteResourceResponse(deleted: true);
  }

  @override
  Future<List<LibraryArtistItem>> listFollowedArtists({
    CancelToken? cancelToken,
  }) async => artists;

  @override
  Future<SaveLibraryItemResult<LibraryArtistItem>> saveArtist(
    SaveArtistRequest request, {
    CancelToken? cancelToken,
  }) async {
    if (nextWriteFailure != null) throw nextWriteFailure!;
    final created = LibraryArtistItem(id: 303, artist: request.artist!);
    artists.add(created);
    return SaveLibraryItemResult<LibraryArtistItem>(
      item: created,
      alreadySaved: false,
    );
  }

  @override
  Future<DeleteResourceResponse> removeArtist(
    String itemId, {
    CancelToken? cancelToken,
  }) async {
    artists.removeWhere((a) => a.id?.toString() == itemId);
    return const DeleteResourceResponse(deleted: true);
  }

  @override
  Future<List<LibraryProviderPlaylistItem>> listSavedProviderPlaylists({
    CancelToken? cancelToken,
  }) async => playlists;

  @override
  Future<SaveLibraryItemResult<LibraryProviderPlaylistItem>>
  saveProviderPlaylist(
    SaveProviderPlaylistRequest request, {
    CancelToken? cancelToken,
  }) async {
    if (nextWriteFailure != null) throw nextWriteFailure!;
    final created = LibraryProviderPlaylistItem(
      id: 404,
      playlist: request.playlist!,
    );
    playlists.add(created);
    return SaveLibraryItemResult<LibraryProviderPlaylistItem>(
      item: created,
      alreadySaved: false,
    );
  }

  @override
  Future<DeleteResourceResponse> removeProviderPlaylist(
    String itemId, {
    CancelToken? cancelToken,
  }) async {
    playlists.removeWhere((p) => p.id?.toString() == itemId);
    return const DeleteResourceResponse(deleted: true);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SpyPlayerBloc implements PlayerBloc {
  final List<PlayerEvent> events = <PlayerEvent>[];

  @override
  void add(PlayerEvent event) {
    events.add(event);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

NormalizedSong _song(String id, String title) => NormalizedSong(
  id: 'jiosaavn:song:$id',
  provider: 'jiosaavn',
  providerId: id,
  title: title,
  artists: const <SongArtistRef>[SongArtistRef(id: 'ar1', name: 'Singer')],
  durationSeconds: 210,
);

void main() {
  group('CatalogItemHelpers', () {
    test('extracts canonical IDs and playlist tokens safely', () {
      const browseSong = NormalizedBrowseItem(
        id: 'jiosaavn:song:abc123',
        type: 'song',
        title: 'Track',
      );
      const browsePlaylist = NormalizedBrowseItem(
        id: 'jiosaavn:playlist:999',
        providerId: '999',
        urlToken: 'top-chart-token',
        type: 'playlist',
        title: 'Top Chart',
      );

      expect(CatalogItemHelpers.effectiveBrowseItemId(browseSong), 'abc123');
      expect(
        CatalogItemHelpers.effectiveBrowsePlaylistToken(browsePlaylist),
        'top-chart-token',
      );
    });
  });

  group('SongDetailCubit', () {
    test(
      'loads song, prevents duplicate requests, toggles favorite with rollback on error, and dispatches playback',
      () async {
        final catalog = _FakeCatalogRepository()
          ..onSongDetail = (id, _) async => _song(id, 'Loaded Song');
        final library = _FakeLibraryRepository();
        final player = _SpyPlayerBloc();

        final cubit = SongDetailCubit(
          catalogRepository: catalog,
          libraryRepository: library,
          playerBloc: player,
        );

        await cubit.loadSong('jiosaavn:song:s1');
        await cubit.loadSong('s1');
        expect(catalog.songCalls, 1);
        expect(cubit.state.status, CatalogDetailStatus.loaded);
        expect(cubit.state.song?.title, 'Loaded Song');
        expect(cubit.state.isFavorite, isFalse);

        await cubit.toggleFavorite();
        expect(cubit.state.isFavorite, isTrue);
        expect(cubit.state.libraryRecordId, '101');

        library.nextWriteFailure = const ServerFailure(
          message: 'Save failed',
          statusCode: 500,
        );
        await cubit.toggleFavorite();
        expect(cubit.state.isFavorite, isTrue);
        expect(cubit.state.libraryError, isA<ServerFailure>());

        cubit.playSong();
        cubit.addToQueue(playNext: true);
        expect(player.events[0], isA<PlayTrackRequested>());
        expect((player.events[1] as AddToQueueRequested).playNext, isTrue);

        await cubit.close();
      },
    );

    test('maps 404 to CatalogDetailStatus.unavailable', () async {
      final catalog = _FakeCatalogRepository()
        ..onSongDetail = (_, _) async =>
            throw const NotFoundFailure(message: 'Not found', statusCode: 404);
      final cubit = SongDetailCubit(catalogRepository: catalog);

      await cubit.loadSong('missing');
      expect(cubit.state.status, CatalogDetailStatus.unavailable);

      await cubit.close();
    });
  });

  group('AlbumDetailCubit', () {
    test(
      'loads album, handles empty songs, saves to library, and plays from selected track index',
      () async {
        final catalog = _FakeCatalogRepository()
          ..onAlbumDetail = (id, _) async => NormalizedAlbum(
            id: 'jiosaavn:album:$id',
            providerId: id,
            title: 'Rockstar',
            songs: <NormalizedSong>[
              _song('a1', 'Track 1'),
              _song('a2', 'Track 2'),
            ],
          );
        final library = _FakeLibraryRepository();
        final player = _SpyPlayerBloc();
        final cubit = AlbumDetailCubit(
          catalogRepository: catalog,
          libraryRepository: library,
          playerBloc: player,
        );

        await cubit.loadAlbum('alb1');
        expect(cubit.state.status, CatalogDetailStatus.loaded);
        expect(cubit.state.songs, hasLength(2));

        await cubit.toggleSaved();
        expect(cubit.state.isSaved, isTrue);

        cubit.playAlbum(startIndex: 1);
        final event = player.events.single as SetQueueRequested;
        expect(event.initialIndex, 1);
        expect(event.queue, hasLength(2));
        expect(event.sourceContext, 'album:alb1');

        catalog.onAlbumDetail = (id, _) async => NormalizedAlbum(
          id: 'jiosaavn:album:$id',
          providerId: id,
          title: 'Empty Album',
          songs: const <NormalizedSong>[],
        );
        await cubit.loadAlbum('alb2');
        expect(cubit.state.status, CatalogDetailStatus.empty);

        await cubit.close();
      },
    );
  });

  group('ArtistDetailCubit', () {
    test(
      'loads artist, paginates 0-indexed songs accurately across partial final page, follows artist, and plays tracks',
      () async {
        final page1Gate = Completer<ArtistSongsPage>();
        final catalog = _FakeCatalogRepository();
        catalog.onArtistDetail = (id, _) async => NormalizedArtist(
          id: 'jiosaavn:artist:$id',
          providerId: id,
          name: 'A. R. Rahman',
          topSongsTotal: 5,
          topSongs: <NormalizedSong>[_song('top1', 'Top Track')],
        );
        catalog.onArtistSongs = (id, page, _) {
          if (page == 0) {
            return Future<ArtistSongsPage>.value(
              ArtistSongsPage(
                artistId: id,
                page: 0,
                total: 5,
                songs: <NormalizedSong>[
                  _song('c1', 'Catalog 1'),
                  _song('c2', 'Catalog 2'),
                  _song('c3', 'Catalog 3'),
                ],
              ),
            );
          }
          return page1Gate.future;
        };
        final library = _FakeLibraryRepository();
        final player = _SpyPlayerBloc();
        final cubit = ArtistDetailCubit(
          catalogRepository: catalog,
          libraryRepository: library,
          playerBloc: player,
        );

        await cubit.loadArtist('ar_1');
        expect(cubit.state.status, CatalogDetailStatus.loaded);
        expect(cubit.state.songs, hasLength(3));
        expect(cubit.state.songsPage, 0);
        expect(cubit.state.hasMoreSongs, isTrue);

        // Concurrent loadMoreSongs calls only trigger page 1 once.
        final f1 = cubit.loadMoreSongs();
        final f2 = cubit.loadMoreSongs();
        expect(catalog.artistSongPagesRequested, <int>[0, 1]);

        // Page 1 returns the remaining 2 songs (total 5). Notice that
        // ArtistSongsPage.hasMore computes (1 + 1) * 2 = 4 < 5 (buggy true),
        // while ArtistDetailCubit uses merged length (5 == 5) -> false!
        page1Gate.complete(
          ArtistSongsPage(
            artistId: 'ar_1',
            page: 1,
            total: 5,
            songs: <NormalizedSong>[
              _song('c4', 'Catalog 4'),
              _song('c5', 'Catalog 5'),
            ],
          ),
        );
        await Future.wait(<Future<void>>[f1, f2]);

        expect(cubit.state.songs, hasLength(5));
        expect(cubit.state.songsPage, 1);
        expect(cubit.state.hasMoreSongs, isFalse);

        await cubit.toggleFollow();
        expect(cubit.state.isFollowed, isTrue);

        cubit.playTopSongs();
        cubit.playCatalogSongs(startIndex: 2);
        expect(player.events, hasLength(2));
        expect(
          (player.events[0] as SetQueueRequested).queue.single.providerId,
          'top1',
        );
        expect((player.events[1] as SetQueueRequested).initialIndex, 2);

        await cubit.close();
      },
    );
  });

  group('ProviderPlaylistDetailCubit', () {
    test(
      'supports 1-indexed pagination, full mode, library save toggle, and playback',
      () async {
        final catalog = _FakeCatalogRepository()
          ..onPlaylistDetail = (token, page, pageSize, full, _) async {
            if (page == 1 && !full) {
              return NormalizedPlaylist(
                id: 'jiosaavn:playlist:pl1',
                providerId: 'pl1',
                urlToken: token,
                title: 'Paged Playlist',
                trackCount: 3,
                songs: <NormalizedSong>[
                  _song('p1', 'Track 1'),
                  _song('p2', 'Track 2'),
                ],
              );
            }
            return NormalizedPlaylist(
              id: 'jiosaavn:playlist:pl1',
              providerId: 'pl1',
              urlToken: token,
              title: 'Paged Playlist',
              trackCount: 3,
              songs: <NormalizedSong>[_song('p3', 'Track 3')],
            );
          };
        final library = _FakeLibraryRepository();
        final player = _SpyPlayerBloc();
        final cubit = ProviderPlaylistDetailCubit(
          catalogRepository: catalog,
          libraryRepository: library,
          playerBloc: player,
          defaultPageSize: 2,
        );

        await cubit.loadPlaylist('top-hindi-token');
        expect(cubit.state.status, CatalogDetailStatus.loaded);
        expect(cubit.state.songs, hasLength(2));
        expect(cubit.state.hasMoreTracks, isTrue);

        await cubit.loadMoreTracks();
        expect(cubit.state.songs, hasLength(3));
        expect(cubit.state.hasMoreTracks, isFalse);
        expect(cubit.state.isFullLoaded, isTrue);

        await cubit.toggleSaved();
        expect(cubit.state.isSaved, isTrue);

        cubit.playPlaylist(startIndex: 1);
        final playEvent = player.events.single as SetQueueRequested;
        expect(playEvent.initialIndex, 1);
        expect(playEvent.queue, hasLength(3));
        expect(playEvent.sourceContext, 'provider_playlist:top-hindi-token');

        await cubit.close();
      },
    );
  });
}
