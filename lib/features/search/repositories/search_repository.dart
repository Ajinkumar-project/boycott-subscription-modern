import 'package:boycott_subscription/core/constants/api_constants.dart';
import 'package:boycott_subscription/core/network/api_client.dart';
import 'package:boycott_subscription/core/network/models/api_response.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/features/search/models/search_models.dart';
import 'package:dio/dio.dart';

/// Repository contract for Module 4 (`/api/search/*`).
abstract interface class SearchRepository {
  Future<SearchSuggestions> getSuggestions({
    String query = '',
    CancelToken? cancelToken,
  });

  Future<PaginatedResponse<NormalizedSong>> searchSongs({
    required String query,
    int page = 1,
    int pageSize = 20,
    CancelToken? cancelToken,
  });

  Future<PaginatedResponse<NormalizedAlbum>> searchAlbums({
    required String query,
    int page = 1,
    int pageSize = 20,
    CancelToken? cancelToken,
  });

  Future<PaginatedResponse<NormalizedArtist>> searchArtists({
    required String query,
    int page = 1,
    int pageSize = 20,
    CancelToken? cancelToken,
  });

  Future<PaginatedResponse<NormalizedPlaylist>> searchPlaylists({
    required String query,
    int page = 1,
    int pageSize = 20,
    CancelToken? cancelToken,
  });

  Future<PaginatedResponse<NormalizedBrowseItem>> searchByType({
    required SearchEntityType entityType,
    required String query,
    int page = 1,
    int pageSize = 20,
    CancelToken? cancelToken,
  });
}

/// Django REST implementation of [SearchRepository].
class BackendSearchRepository implements SearchRepository {
  BackendSearchRepository({required ApiClient apiClient})
    : _apiClient = apiClient;

  final ApiClient _apiClient;

  @override
  Future<SearchSuggestions> getSuggestions({
    String query = '',
    CancelToken? cancelToken,
  }) async {
    final response = await _apiClient.get<SearchSuggestions>(
      ApiEndpoints.searchSuggestions,
      queryParameters: <String, dynamic>{'q': query.trim()},
      cancelToken: cancelToken,
      decoder: (json) => SearchSuggestions.fromJson(
        JsonParsers.requireMap(json, context: 'searchSuggestions'),
      ),
    );
    return response.data;
  }

  @override
  Future<PaginatedResponse<NormalizedSong>> searchSongs({
    required String query,
    int page = 1,
    int pageSize = 20,
    CancelToken? cancelToken,
  }) {
    return _searchPaginated<NormalizedSong>(
      path: ApiEndpoints.searchSongs,
      query: query,
      page: page,
      pageSize: pageSize,
      itemFromJson: NormalizedSong.fromJson,
      cancelToken: cancelToken,
    );
  }

  @override
  Future<PaginatedResponse<NormalizedAlbum>> searchAlbums({
    required String query,
    int page = 1,
    int pageSize = 20,
    CancelToken? cancelToken,
  }) {
    return _searchPaginated<NormalizedAlbum>(
      path: ApiEndpoints.searchAlbums,
      query: query,
      page: page,
      pageSize: pageSize,
      itemFromJson: NormalizedAlbum.fromJson,
      cancelToken: cancelToken,
    );
  }

  @override
  Future<PaginatedResponse<NormalizedArtist>> searchArtists({
    required String query,
    int page = 1,
    int pageSize = 20,
    CancelToken? cancelToken,
  }) {
    return _searchPaginated<NormalizedArtist>(
      path: ApiEndpoints.searchArtists,
      query: query,
      page: page,
      pageSize: pageSize,
      itemFromJson: NormalizedArtist.fromJson,
      cancelToken: cancelToken,
    );
  }

  @override
  Future<PaginatedResponse<NormalizedPlaylist>> searchPlaylists({
    required String query,
    int page = 1,
    int pageSize = 20,
    CancelToken? cancelToken,
  }) {
    return _searchPaginated<NormalizedPlaylist>(
      path: ApiEndpoints.searchPlaylists,
      query: query,
      page: page,
      pageSize: pageSize,
      itemFromJson: NormalizedPlaylist.fromJson,
      cancelToken: cancelToken,
    );
  }

  @override
  Future<PaginatedResponse<NormalizedBrowseItem>> searchByType({
    required SearchEntityType entityType,
    required String query,
    int page = 1,
    int pageSize = 20,
    CancelToken? cancelToken,
  }) {
    return _searchPaginated<NormalizedBrowseItem>(
      path: ApiEndpoints.searchByType(entityType.pathSegment),
      query: query,
      page: page,
      pageSize: pageSize,
      itemFromJson: NormalizedBrowseItem.fromJson,
      cancelToken: cancelToken,
    );
  }

  Future<PaginatedResponse<T>> _searchPaginated<T>({
    required String path,
    required String query,
    required int page,
    required int pageSize,
    required T Function(Map<String, dynamic>) itemFromJson,
    CancelToken? cancelToken,
  }) async {
    final trimmedQuery = JsonParsers.validateNonEmptyId(query, name: 'q');
    final response = await _apiClient.get<PaginatedResponse<T>>(
      path,
      queryParameters: <String, dynamic>{
        'q': trimmedQuery,
        'page': page,
        'page_size': pageSize,
      },
      cancelToken: cancelToken,
      decoder: (json) => PaginatedResponse<T>.fromJson(
        JsonParsers.requireMap(json, context: 'searchResults'),
        itemFromJson,
      ),
    );
    return response.data;
  }
}
