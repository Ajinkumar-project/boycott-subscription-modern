import 'dart:async';

import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/network/auth_api_service.dart';
import 'package:boycott_subscription/core/network/models/auth_models.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_cubit.dart';
import 'package:boycott_subscription/features/downloads/models/download_models.dart';
import 'package:boycott_subscription/features/playback/bloc/player_bloc.dart';
import 'package:boycott_subscription/features/playback/bloc/player_event.dart';
import 'package:boycott_subscription/features/playlists/cubit/playlists_cubit.dart';
import 'package:boycott_subscription/features/playlists/cubit/playlists_state.dart';
import 'package:boycott_subscription/features/playlists/models/playlist_models.dart';
import 'package:boycott_subscription/features/playlists/repositories/playlists_repository.dart';
import 'package:boycott_subscription/features/playlists/services/playlists_cache_storage.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

class _StubAuthApiService implements AuthApiService {
  _StubAuthApiService(this._user);
  final UserProfile _user;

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

class _FakePlaylistsRepository implements PlaylistsRepository {
  int listCalls = 0;
  int addTracksCalls = 0;
  final List<List<int>> reorderRequests = <List<int>>[];

  Future<List<UserPlaylist>> Function()? onList;
  Future<UserPlaylist> Function(CreatePlaylistRequest)? onCreate;
  Future<UserPlaylist> Function(int playlistId)? onGet;
  Future<UserPlaylist> Function(int playlistId, UpdatePlaylistRequest)?
  onUpdate;
  Future<DeleteResourceResponse> Function(int playlistId)? onDelete;
  Future<AddPlaylistTracksResult> Function(
    int playlistId,
    AddPlaylistTracksRequest,
  )?
  onAddTracks;
  Future<UserPlaylist> Function(int playlistId, ReorderPlaylistTracksRequest)?
  onReorder;
  Future<UserPlaylist> Function(int playlistId, int trackId)? onRemoveTrack;

  @override
  Future<List<UserPlaylist>> listPlaylists({CancelToken? cancelToken}) async {
    listCalls++;
    if (onList != null) return onList!();
    return const <UserPlaylist>[];
  }

  @override
  Future<UserPlaylist> createPlaylist(
    CreatePlaylistRequest request, {
    CancelToken? cancelToken,
  }) async {
    if (onCreate != null) return onCreate!(request);
    return UserPlaylist(
      id: 10,
      title: request.title,
      description: request.description,
      visibility: request.visibility,
      trackCount: 0,
      tracks: const <UserPlaylistTrack>[],
    );
  }

  @override
  Future<UserPlaylist> getPlaylist(
    int playlistId, {
    CancelToken? cancelToken,
  }) async {
    if (onGet != null) return onGet!(playlistId);
    return UserPlaylist(
      id: playlistId,
      title: 'Playlist $playlistId',
      tracks: const <UserPlaylistTrack>[],
    );
  }

  @override
  Future<UserPlaylist> updatePlaylist(
    int playlistId,
    UpdatePlaylistRequest request, {
    CancelToken? cancelToken,
  }) async {
    if (onUpdate != null) return onUpdate!(playlistId, request);
    return UserPlaylist(
      id: playlistId,
      title: request.title ?? 'Updated',
      description: request.description,
      visibility: request.visibility,
    );
  }

  @override
  Future<DeleteResourceResponse> deletePlaylist(
    int playlistId, {
    CancelToken? cancelToken,
  }) async {
    if (onDelete != null) return onDelete!(playlistId);
    return const DeleteResourceResponse(deleted: true);
  }

  @override
  Future<AddPlaylistTracksResult> addTracks(
    int playlistId,
    AddPlaylistTracksRequest request, {
    CancelToken? cancelToken,
  }) async {
    addTracksCalls++;
    if (onAddTracks != null) return onAddTracks!(playlistId, request);
    return AddPlaylistTracksResult(
      addedCount: 1,
      playlist: UserPlaylist(id: playlistId, title: 'Updated', trackCount: 1),
    );
  }

  @override
  Future<UserPlaylist> reorderTracks(
    int playlistId,
    ReorderPlaylistTracksRequest request, {
    CancelToken? cancelToken,
  }) async {
    reorderRequests.add(request.trackIds);
    if (onReorder != null) return onReorder!(playlistId, request);
    return UserPlaylist(id: playlistId, title: 'Reordered');
  }

  @override
  Future<UserPlaylist> removeTrack(
    int playlistId,
    int trackId, {
    CancelToken? cancelToken,
  }) async {
    if (onRemoveTrack != null) return onRemoveTrack!(playlistId, trackId);
    return UserPlaylist(
      id: playlistId,
      title: 'Playlist',
      trackCount: 0,
      tracks: const <UserPlaylistTrack>[],
    );
  }
}

void main() {
  const songA = NormalizedSong(
    id: 'jiosaavn:song:a',
    provider: 'jiosaavn',
    providerId: 'a',
    title: 'Track A',
  );
  const songB = NormalizedSong(
    id: 'jiosaavn:song:b',
    provider: 'jiosaavn',
    providerId: 'b',
    title: 'Track B',
  );
  const track1 = UserPlaylistTrack(trackId: 101, position: 1, song: songA);
  const track2 = UserPlaylistTrack(trackId: 102, position: 2, song: songB);

  group('PlaylistsCubit', () {
    test(
      'validates empty titles on create and update before hitting repository',
      () async {
        final repo = _FakePlaylistsRepository();
        final cubit = PlaylistsCubit(playlistsRepository: repo);

        final created = await cubit.createPlaylist(title: '   ');
        expect(created, isNull);
        expect(cubit.state.mutationError, isA<ValidationFailure>());

        final updated = await cubit.updatePlaylist(playlistId: 1, title: ' ');
        expect(updated, isNull);
        expect(cubit.state.mutationError, isA<ValidationFailure>());
        await cubit.close();
      },
    );

    test(
      'creates, loads detail, updates metadata preserving tracks, and deletes playlists',
      () async {
        final repo = _FakePlaylistsRepository();
        repo.onGet = (id) async => UserPlaylist(
          id: id,
          title: 'Roadtrip',
          description: 'Vibes',
          visibility: PlaylistVisibility.private,
          trackCount: 2,
          tracks: const <UserPlaylistTrack>[track1, track2],
        );
        repo.onUpdate = (id, req) async => UserPlaylist(
          id: id,
          title: req.title ?? 'Roadtrip',
          description: req.description,
          visibility: req.visibility,
        );

        final cubit = PlaylistsCubit(
          playlistsRepository: repo,
          cacheStorage: InMemoryPlaylistsCacheStorage(),
        );

        final created = await cubit.createPlaylist(
          title: 'Roadtrip',
          description: 'Vibes',
          visibility: PlaylistVisibility.private,
        );
        expect(created?.id, 10);
        expect(cubit.state.status, PlaylistsStatus.loaded);

        await cubit.loadPlaylistDetail(10);
        expect(cubit.state.detailStatus, PlaylistDetailStatus.loaded);
        expect(cubit.state.selectedTracks.map((t) => t.trackId), [101, 102]);

        await cubit.updatePlaylist(
          playlistId: 10,
          title: 'Roadtrip Mix',
          visibility: PlaylistVisibility.public,
        );
        expect(cubit.state.selectedPlaylist?.title, 'Roadtrip Mix');
        expect(cubit.state.selectedTracks.length, 2);

        final deleted = await cubit.deletePlaylist(10);
        expect(deleted, isTrue);
        expect(cubit.state.playlists, isEmpty);
        expect(cubit.state.selectedPlaylist, isNull);
        await cubit.close();
      },
    );

    test(
      'prevents duplicate concurrent addTrack submissions for the same track',
      () async {
        final repo = _FakePlaylistsRepository();
        final gate = Completer<AddPlaylistTracksResult>();
        repo.onAddTracks = (_, _) => gate.future;

        final cubit = PlaylistsCubit(playlistsRepository: repo);
        final first = cubit.addTrack(5, songA);
        final second = cubit.addTrack(5, songA);

        expect(repo.addTracksCalls, 1);
        expect(await second, isFalse);

        gate.complete(
          const AddPlaylistTracksResult(
            addedCount: 1,
            playlist: UserPlaylist(
              id: 5,
              title: 'Gym',
              trackCount: 1,
              tracks: <UserPlaylistTrack>[track1],
            ),
          ),
        );
        expect(await first, isTrue);
        expect(cubit.state.playlists.first.trackCount, 1);
        await cubit.close();
      },
    );

    test(
      'reorders tracks via track_ids and rolls back cleanly when request fails',
      () async {
        final repo = _FakePlaylistsRepository()
          ..onGet = (id) async => UserPlaylist(
            id: id,
            title: 'Mix',
            trackCount: 2,
            tracks: const <UserPlaylistTrack>[track1, track2],
          );

        final cubit = PlaylistsCubit(playlistsRepository: repo);
        await cubit.loadPlaylistDetail(7);
        expect(cubit.state.selectedTracks.map((t) => t.trackId), [101, 102]);

        // Success reorder: move index 0 -> 2 (track 101 moves after track 102).
        repo.onReorder = (id, req) async => UserPlaylist(
          id: id,
          title: 'Mix',
          trackCount: 2,
          tracks: const <UserPlaylistTrack>[track2, track1],
        );
        final ok = await cubit.reorderTracks(7, oldIndex: 0, newIndex: 2);
        expect(ok, isTrue);
        expect(repo.reorderRequests.last, [102, 101]);
        expect(cubit.state.selectedTracks.map((t) => t.trackId), [102, 101]);

        // Failure reorder: attempt to revert 0 -> 2, expect rollback back to [102, 101].
        repo.onReorder = (_, _) async =>
            throw const ServerFailure(message: 'Reorder failed');
        final failed = await cubit.reorderTracks(7, oldIndex: 0, newIndex: 2);
        expect(failed, isFalse);
        expect(cubit.state.selectedTracks.map((t) => t.trackId), [102, 101]);
        expect(cubit.state.mutationError, isA<ServerFailure>());
        await cubit.close();
      },
    );

    test(
      'removes track using UserPlaylistTrack.trackId and rolls back on failure',
      () async {
        final repo = _FakePlaylistsRepository();
        repo.onGet = (id) async => UserPlaylist(
          id: id,
          title: 'Mix',
          trackCount: 2,
          tracks: const <UserPlaylistTrack>[track1, track2],
        );
        repo.onRemoveTrack = (id, trackId) async => UserPlaylist(
          id: id,
          title: 'Mix',
          trackCount: 1,
          tracks: const <UserPlaylistTrack>[track2],
        );

        final cubit = PlaylistsCubit(playlistsRepository: repo);
        await cubit.loadPlaylistDetail(7);

        expect(await cubit.removeTrack(7, 101), isTrue);
        expect(cubit.state.selectedTracks.map((t) => t.trackId), [102]);

        repo.onRemoveTrack = (_, _) async =>
            throw const NetworkFailure(message: 'Offline');
        expect(await cubit.removeTrack(7, 102), isFalse);
        expect(cubit.state.selectedTracks.map((t) => t.trackId), [102]);
        await cubit.close();
      },
    );

    test(
      'plays playlist and enqueues tracks via PlayerBloc, and isolates on auth change',
      () async {
        final authApi = _StubAuthApiService(
          const UserProfile(id: 1, email: 'a@example.com'),
        );
        final authCubit = AuthCubit(
          authApiService: authApi,
          clearLocalSession: () async {},
        );
        final playerBloc = _SpyPlayerBloc();
        final cache = InMemoryPlaylistsCacheStorage();
        final repo = _FakePlaylistsRepository();
        repo.onList = () async => const <UserPlaylist>[
          UserPlaylist(id: 3, title: 'Focus', trackCount: 2),
        ];
        repo.onGet = (id) async => UserPlaylist(
          id: id,
          title: 'Focus',
          trackCount: 2,
          tracks: const <UserPlaylistTrack>[track1, track2],
        );

        final cubit = PlaylistsCubit(
          playlistsRepository: repo,
          cacheStorage: cache,
          authCubit: authCubit,
          playerBloc: playerBloc,
        );

        await authCubit.login(email: 'a@example.com', password: 'secret');
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(cubit.state.playlists, hasLength(1));

        await cubit.playPlaylist(
          playlist: cubit.state.playlists.first,
          startIndex: 1,
        );
        cubit.addTrackToQueue(songA, playlistId: 3, playNext: true);

        expect(
          playerBloc.addedEvents.whereType<SetQueueRequested>(),
          hasLength(1),
        );
        expect(
          playerBloc.addedEvents.whereType<AddToQueueRequested>(),
          hasLength(1),
        );

        await authCubit.logout();
        await Future<void>.delayed(Duration.zero);
        expect(cubit.state.status, PlaylistsStatus.unauthenticated);
        expect(cubit.state.playlists, isEmpty);
        expect(await cache.loadSnapshot(), isNull);

        await cubit.close();
        await authCubit.close();
      },
    );
  });
}
