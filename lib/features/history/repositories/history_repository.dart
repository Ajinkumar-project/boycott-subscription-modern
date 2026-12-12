import 'package:boycott_subscription/core/constants/api_constants.dart';
import 'package:boycott_subscription/core/network/api_client.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/features/history/models/history_models.dart';
import 'package:dio/dio.dart';

/// Repository contract for Module 11 (`/api/history/*`).
abstract interface class HistoryRepository {
  Future<RecentlyPlayedResponse> getRecentlyPlayed({CancelToken? cancelToken});

  Future<ClearHistoryResponse> clearHistory({CancelToken? cancelToken});
}

/// Django REST implementation of [HistoryRepository].
class BackendHistoryRepository implements HistoryRepository {
  BackendHistoryRepository({required ApiClient apiClient})
    : _apiClient = apiClient;

  final ApiClient _apiClient;

  @override
  Future<RecentlyPlayedResponse> getRecentlyPlayed({
    CancelToken? cancelToken,
  }) async {
    final response = await _apiClient.get<RecentlyPlayedResponse>(
      ApiEndpoints.historyRecentlyPlayed,
      cancelToken: cancelToken,
      decoder: (json) => RecentlyPlayedResponse.fromJson(
        JsonParsers.requireMap(json, context: 'recentlyPlayed'),
      ),
    );
    return response.data;
  }

  @override
  Future<ClearHistoryResponse> clearHistory({CancelToken? cancelToken}) async {
    final response = await _apiClient.delete<ClearHistoryResponse>(
      ApiEndpoints.history,
      cancelToken: cancelToken,
      decoder: (json) => ClearHistoryResponse.fromJson(
        JsonParsers.requireMap(json, context: 'clearHistory'),
      ),
    );
    return response.data;
  }
}
