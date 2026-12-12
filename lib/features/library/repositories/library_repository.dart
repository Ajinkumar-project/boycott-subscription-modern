import 'package:boycott_subscription/core/constants/api_constants.dart';
import 'package:boycott_subscription/core/network/api_client.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/features/downloads/models/download_models.dart';
import 'package:boycott_subscription/features/library/models/library_models.dart';
import 'package:dio/dio.dart';

/// Repository contract for Module 9 (`/api/library/*`).
abstract interface class LibraryRepository {
  Future<LibraryOverviewResponse> getLibraryOverview({
    CancelToken? cancelToken,
  });

  Future<List<LibraryFavoriteItem>> listFavorites({CancelToken? cancelToken});

  Future<SaveLibraryItemResult<LibraryFavoriteItem>> saveFavorite(
    SaveFavoriteRequest request, {
    CancelToken? cancelToken,
  });

  Future<DeleteResourceResponse> removeFavorite(
    String itemId, {
    CancelToken? cancelToken,
  });

  Future<List<LibraryAlbumItem>> listSavedAlbums({CancelToken? cancelToken});

  Future<SaveLibraryItemResult<LibraryAlbumItem>> saveAlbum(
    SaveAlbumRequest request, {
    CancelToken? cancelToken,
  });

  Future<DeleteResourceResponse> removeAlbum(
    String itemId, {
    CancelToken? cancelToken,
  });

  Future<List<LibraryArtistItem>> listFollowedArtists({
    CancelToken? cancelToken,
  });

  Future<SaveLibraryItemResult<LibraryArtistItem>> saveArtist(
    SaveArtistRequest request, {
    CancelToken? cancelToken,
  });

  Future<DeleteResourceResponse> removeArtist(
    String itemId, {
    CancelToken? cancelToken,
  });

  Future<List<LibraryProviderPlaylistItem>> listSavedProviderPlaylists({
    CancelToken? cancelToken,
  });

  Future<SaveLibraryItemResult<LibraryProviderPlaylistItem>>
  saveProviderPlaylist(
    SaveProviderPlaylistRequest request, {
    CancelToken? cancelToken,
  });

  Future<DeleteResourceResponse> removeProviderPlaylist(
    String itemId, {
    CancelToken? cancelToken,
  });
}

/// Django REST implementation of [LibraryRepository].
class BackendLibraryRepository implements LibraryRepository {
  BackendLibraryRepository({required ApiClient apiClient})
    : _apiClient = apiClient;

  final ApiClient _apiClient;

  @override
  Future<LibraryOverviewResponse> getLibraryOverview({
    CancelToken? cancelToken,
  }) async {
    final response = await _apiClient.get<LibraryOverviewResponse>(
      ApiEndpoints.library,
      cancelToken: cancelToken,
      decoder: (json) => LibraryOverviewResponse.fromJson(
        JsonParsers.requireMap(json, context: 'libraryOverview'),
      ),
    );
    return response.data;
  }

  @override
  Future<List<LibraryFavoriteItem>> listFavorites({
    CancelToken? cancelToken,
  }) async {
    final response = await _apiClient.get<List<LibraryFavoriteItem>>(
      ApiEndpoints.libraryFavorites,
      cancelToken: cancelToken,
      decoder: (json) {
        final map = JsonParsers.requireMap(json, context: 'libraryFavorites');
        return JsonParsers.parseObjectList(
          map['results'],
          LibraryFavoriteItem.fromJson,
        );
      },
    );
    return response.data;
  }

  @override
  Future<SaveLibraryItemResult<LibraryFavoriteItem>> saveFavorite(
    SaveFavoriteRequest request, {
    CancelToken? cancelToken,
  }) async {
    final response = await _apiClient
        .post<SaveLibraryItemResult<LibraryFavoriteItem>>(
          ApiEndpoints.libraryFavorites,
          data: request.toJson(),
          cancelToken: cancelToken,
          decoder: (json) =>
              SaveLibraryItemResult.fromEnvelope<LibraryFavoriteItem>(
                JsonParsers.requireMap(json, context: 'saveFavorite'),
                candidateKeys: const <String>['favorite'],
                itemParser: LibraryFavoriteItem.fromJson,
              ),
        );
    return response.data;
  }

  @override
  Future<DeleteResourceResponse> removeFavorite(
    String itemId, {
    CancelToken? cancelToken,
  }) => _deleteById(
    ApiEndpoints.libraryFavoriteItem(
      JsonParsers.validateNonEmptyId(itemId, name: 'item_id'),
    ),
    cancelToken: cancelToken,
  );

  @override
  Future<List<LibraryAlbumItem>> listSavedAlbums({
    CancelToken? cancelToken,
  }) async {
    final response = await _apiClient.get<List<LibraryAlbumItem>>(
      ApiEndpoints.libraryAlbums,
      cancelToken: cancelToken,
      decoder: (json) {
        final map = JsonParsers.requireMap(json, context: 'libraryAlbums');
        return JsonParsers.parseObjectList(
          map['results'],
          LibraryAlbumItem.fromJson,
        );
      },
    );
    return response.data;
  }

  @override
  Future<SaveLibraryItemResult<LibraryAlbumItem>> saveAlbum(
    SaveAlbumRequest request, {
    CancelToken? cancelToken,
  }) async {
    final response = await _apiClient
        .post<SaveLibraryItemResult<LibraryAlbumItem>>(
          ApiEndpoints.libraryAlbums,
          data: request.toJson(),
          cancelToken: cancelToken,
          decoder: (json) =>
              SaveLibraryItemResult.fromEnvelope<LibraryAlbumItem>(
                JsonParsers.requireMap(json, context: 'saveAlbum'),
                candidateKeys: const <String>['album'],
                itemParser: LibraryAlbumItem.fromJson,
              ),
        );
    return response.data;
  }

  @override
  Future<DeleteResourceResponse> removeAlbum(
    String itemId, {
    CancelToken? cancelToken,
  }) => _deleteById(
    ApiEndpoints.libraryAlbumItem(
      JsonParsers.validateNonEmptyId(itemId, name: 'item_id'),
    ),
    cancelToken: cancelToken,
  );

  @override
  Future<List<LibraryArtistItem>> listFollowedArtists({
    CancelToken? cancelToken,
  }) async {
    final response = await _apiClient.get<List<LibraryArtistItem>>(
      ApiEndpoints.libraryArtists,
      cancelToken: cancelToken,
      decoder: (json) {
        final map = JsonParsers.requireMap(json, context: 'libraryArtists');
        return JsonParsers.parseObjectList(
          map['results'],
          LibraryArtistItem.fromJson,
        );
      },
    );
    return response.data;
  }

  @override
  Future<SaveLibraryItemResult<LibraryArtistItem>> saveArtist(
    SaveArtistRequest request, {
    CancelToken? cancelToken,
  }) async {
    final response = await _apiClient
        .post<SaveLibraryItemResult<LibraryArtistItem>>(
          ApiEndpoints.libraryArtists,
          data: request.toJson(),
          cancelToken: cancelToken,
          decoder: (json) =>
              SaveLibraryItemResult.fromEnvelope<LibraryArtistItem>(
                JsonParsers.requireMap(json, context: 'saveArtist'),
                candidateKeys: const <String>['artist'],
                itemParser: LibraryArtistItem.fromJson,
              ),
        );
    return response.data;
  }

  @override
  Future<DeleteResourceResponse> removeArtist(
    String itemId, {
    CancelToken? cancelToken,
  }) => _deleteById(
    ApiEndpoints.libraryArtistItem(
      JsonParsers.validateNonEmptyId(itemId, name: 'item_id'),
    ),
    cancelToken: cancelToken,
  );

  @override
  Future<List<LibraryProviderPlaylistItem>> listSavedProviderPlaylists({
    CancelToken? cancelToken,
  }) async {
    final response = await _apiClient.get<List<LibraryProviderPlaylistItem>>(
      ApiEndpoints.libraryProviderPlaylists,
      cancelToken: cancelToken,
      decoder: (json) {
        final map = JsonParsers.requireMap(
          json,
          context: 'libraryProviderPlaylists',
        );
        return JsonParsers.parseObjectList(
          map['results'],
          LibraryProviderPlaylistItem.fromJson,
        );
      },
    );
    return response.data;
  }

  @override
  Future<SaveLibraryItemResult<LibraryProviderPlaylistItem>>
  saveProviderPlaylist(
    SaveProviderPlaylistRequest request, {
    CancelToken? cancelToken,
  }) async {
    final response = await _apiClient
        .post<SaveLibraryItemResult<LibraryProviderPlaylistItem>>(
          ApiEndpoints.libraryProviderPlaylists,
          data: request.toJson(),
          cancelToken: cancelToken,
          decoder: (json) =>
              SaveLibraryItemResult.fromEnvelope<LibraryProviderPlaylistItem>(
                JsonParsers.requireMap(json, context: 'saveProviderPlaylist'),
                candidateKeys: const <String>['provider_playlist', 'playlist'],
                itemParser: LibraryProviderPlaylistItem.fromJson,
              ),
        );
    return response.data;
  }

  @override
  Future<DeleteResourceResponse> removeProviderPlaylist(
    String itemId, {
    CancelToken? cancelToken,
  }) => _deleteById(
    ApiEndpoints.libraryProviderPlaylistItem(
      JsonParsers.validateNonEmptyId(itemId, name: 'item_id'),
    ),
    cancelToken: cancelToken,
  );

  Future<DeleteResourceResponse> _deleteById(
    String path, {
    CancelToken? cancelToken,
  }) async {
    final response = await _apiClient.delete<DeleteResourceResponse>(
      path,
      cancelToken: cancelToken,
      decoder: (json) => DeleteResourceResponse.fromJson(
        JsonParsers.requireMap(json, context: 'deleteLibraryItem'),
      ),
    );
    return response.data;
  }
}
