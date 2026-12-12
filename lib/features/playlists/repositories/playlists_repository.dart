import 'package:boycott_subscription/core/constants/api_constants.dart';
import 'package:boycott_subscription/core/network/api_client.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/features/downloads/models/download_models.dart';
import 'package:boycott_subscription/features/playlists/models/playlist_models.dart';
import 'package:dio/dio.dart';

/// Repository contract for Module 10 (`/api/playlists/*`).
abstract interface class PlaylistsRepository {
  Future<List<UserPlaylist>> listPlaylists({CancelToken? cancelToken});

  Future<UserPlaylist> createPlaylist(
    CreatePlaylistRequest request, {
    CancelToken? cancelToken,
  });

  Future<UserPlaylist> getPlaylist(int playlistId, {CancelToken? cancelToken});

  Future<UserPlaylist> updatePlaylist(
    int playlistId,
    UpdatePlaylistRequest request, {
    CancelToken? cancelToken,
  });

  Future<DeleteResourceResponse> deletePlaylist(
    int playlistId, {
    CancelToken? cancelToken,
  });

  Future<AddPlaylistTracksResult> addTracks(
    int playlistId,
    AddPlaylistTracksRequest request, {
    CancelToken? cancelToken,
  });

  Future<UserPlaylist> reorderTracks(
    int playlistId,
    ReorderPlaylistTracksRequest request, {
    CancelToken? cancelToken,
  });

  Future<UserPlaylist> removeTrack(
    int playlistId,
    int trackId, {
    CancelToken? cancelToken,
  });
}

/// Django REST implementation of [PlaylistsRepository].
class BackendPlaylistsRepository implements PlaylistsRepository {
  BackendPlaylistsRepository({required ApiClient apiClient})
    : _apiClient = apiClient;

  final ApiClient _apiClient;

  @override
  Future<List<UserPlaylist>> listPlaylists({CancelToken? cancelToken}) async {
    final response = await _apiClient.get<List<UserPlaylist>>(
      ApiEndpoints.playlists,
      cancelToken: cancelToken,
      decoder: (json) {
        final map = JsonParsers.requireMap(json, context: 'listPlaylists');
        return JsonParsers.parseObjectList(
          map['results'],
          UserPlaylist.fromJson,
        );
      },
    );
    return response.data;
  }

  @override
  Future<UserPlaylist> createPlaylist(
    CreatePlaylistRequest request, {
    CancelToken? cancelToken,
  }) async {
    final response = await _apiClient.post<UserPlaylist>(
      ApiEndpoints.playlists,
      data: request.toJson(),
      cancelToken: cancelToken,
      decoder: (json) => UserPlaylist.fromJson(
        JsonParsers.requireMap(json, context: 'createPlaylist'),
      ),
    );
    return response.data;
  }

  @override
  Future<UserPlaylist> getPlaylist(
    int playlistId, {
    CancelToken? cancelToken,
  }) async {
    final response = await _apiClient.get<UserPlaylist>(
      ApiEndpoints.playlistDetail(playlistId),
      cancelToken: cancelToken,
      decoder: (json) => UserPlaylist.fromJson(
        JsonParsers.requireMap(json, context: 'playlistDetail'),
      ),
    );
    return response.data;
  }

  @override
  Future<UserPlaylist> updatePlaylist(
    int playlistId,
    UpdatePlaylistRequest request, {
    CancelToken? cancelToken,
  }) async {
    final response = await _apiClient.patch<UserPlaylist>(
      ApiEndpoints.playlistDetail(playlistId),
      data: request.toJson(),
      cancelToken: cancelToken,
      decoder: (json) => UserPlaylist.fromJson(
        JsonParsers.requireMap(json, context: 'updatePlaylist'),
      ),
    );
    return response.data;
  }

  @override
  Future<DeleteResourceResponse> deletePlaylist(
    int playlistId, {
    CancelToken? cancelToken,
  }) async {
    final response = await _apiClient.delete<DeleteResourceResponse>(
      ApiEndpoints.playlistDetail(playlistId),
      cancelToken: cancelToken,
      decoder: (json) => DeleteResourceResponse.fromJson(
        JsonParsers.requireMap(json, context: 'deletePlaylist'),
      ),
    );
    return response.data;
  }

  @override
  Future<AddPlaylistTracksResult> addTracks(
    int playlistId,
    AddPlaylistTracksRequest request, {
    CancelToken? cancelToken,
  }) async {
    final response = await _apiClient.post<AddPlaylistTracksResult>(
      ApiEndpoints.playlistTracks(playlistId),
      data: request.toJson(),
      cancelToken: cancelToken,
      decoder: (json) => AddPlaylistTracksResult.fromJson(
        JsonParsers.requireMap(json, context: 'addPlaylistTracks'),
      ),
    );
    return response.data;
  }

  @override
  Future<UserPlaylist> reorderTracks(
    int playlistId,
    ReorderPlaylistTracksRequest request, {
    CancelToken? cancelToken,
  }) async {
    final response = await _apiClient.patch<UserPlaylist>(
      ApiEndpoints.playlistTracksReorder(playlistId),
      data: request.toJson(),
      cancelToken: cancelToken,
      decoder: (json) => UserPlaylist.fromJson(
        JsonParsers.requireMap(json, context: 'reorderPlaylistTracks'),
      ),
    );
    return response.data;
  }

  @override
  Future<UserPlaylist> removeTrack(
    int playlistId,
    int trackId, {
    CancelToken? cancelToken,
  }) async {
    final response = await _apiClient.delete<UserPlaylist>(
      ApiEndpoints.playlistTrackItem(playlistId, trackId),
      cancelToken: cancelToken,
      decoder: (json) => UserPlaylist.fromJson(
        JsonParsers.requireMap(json, context: 'removePlaylistTrack'),
      ),
    );
    return response.data;
  }
}
