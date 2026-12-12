import 'package:boycott_subscription/core/constants/api_constants.dart';
import 'package:boycott_subscription/core/network/api_client.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/features/home/models/home_models.dart';
import 'package:dio/dio.dart';

/// Repository contract for Module 3 (`/api/home/`, `/api/discover/*`).
abstract interface class HomeRepository {
  Future<HomeFeedResponse> getHomeFeed({
    String? language,
    CancelToken? cancelToken,
  });

  Future<DiscoverBrowseResponse> getBrowseModules({
    String? language,
    CancelToken? cancelToken,
  });

  Future<DiscoverListResponse> getTrending({
    String? language,
    CancelToken? cancelToken,
  });

  Future<DiscoverListResponse> getCharts({
    String? language,
    CancelToken? cancelToken,
  });
}

/// Django REST implementation of [HomeRepository].
class BackendHomeRepository implements HomeRepository {
  BackendHomeRepository({required ApiClient apiClient})
    : _apiClient = apiClient;

  final ApiClient _apiClient;

  @override
  Future<HomeFeedResponse> getHomeFeed({
    String? language,
    CancelToken? cancelToken,
  }) async {
    final response = await _apiClient.get<HomeFeedResponse>(
      ApiEndpoints.home,
      queryParameters: _languageQuery(language),
      cancelToken: cancelToken,
      decoder: (json) => HomeFeedResponse.fromJson(
        JsonParsers.requireMap(json, context: 'homeFeed'),
      ),
    );
    return response.data;
  }

  @override
  Future<DiscoverBrowseResponse> getBrowseModules({
    String? language,
    CancelToken? cancelToken,
  }) async {
    final response = await _apiClient.get<DiscoverBrowseResponse>(
      ApiEndpoints.discoverBrowse,
      queryParameters: _languageQuery(language),
      cancelToken: cancelToken,
      decoder: (json) => DiscoverBrowseResponse.fromJson(
        JsonParsers.requireMap(json, context: 'discoverBrowse'),
      ),
    );
    return response.data;
  }

  @override
  Future<DiscoverListResponse> getTrending({
    String? language,
    CancelToken? cancelToken,
  }) async {
    final response = await _apiClient.get<DiscoverListResponse>(
      ApiEndpoints.discoverTrending,
      queryParameters: _languageQuery(language),
      cancelToken: cancelToken,
      decoder: (json) => DiscoverListResponse.fromJson(
        JsonParsers.requireMap(json, context: 'discoverTrending'),
      ),
    );
    return response.data;
  }

  @override
  Future<DiscoverListResponse> getCharts({
    String? language,
    CancelToken? cancelToken,
  }) async {
    final response = await _apiClient.get<DiscoverListResponse>(
      ApiEndpoints.discoverCharts,
      queryParameters: _languageQuery(language),
      cancelToken: cancelToken,
      decoder: (json) => DiscoverListResponse.fromJson(
        JsonParsers.requireMap(json, context: 'discoverCharts'),
      ),
    );
    return response.data;
  }

  static Map<String, dynamic>? _languageQuery(String? language) {
    final trimmed = language?.trim();
    if (trimmed == null || trimmed.isEmpty) {
      return null;
    }
    return <String, dynamic>{'language': trimmed};
  }
}
