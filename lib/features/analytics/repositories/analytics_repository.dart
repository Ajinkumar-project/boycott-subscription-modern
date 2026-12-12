import 'package:boycott_subscription/core/constants/api_constants.dart';
import 'package:boycott_subscription/core/network/api_client.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/features/analytics/models/analytics_models.dart';
import 'package:dio/dio.dart';

/// Repository contract for Module 13 (`/api/analytics/summary/`).
abstract interface class AnalyticsRepository {
  Future<AnalyticsSummary> getSummary({CancelToken? cancelToken});
}

/// Django REST implementation of [AnalyticsRepository].
class BackendAnalyticsRepository implements AnalyticsRepository {
  BackendAnalyticsRepository({required ApiClient apiClient})
    : _apiClient = apiClient;

  final ApiClient _apiClient;

  @override
  Future<AnalyticsSummary> getSummary({CancelToken? cancelToken}) async {
    final response = await _apiClient.get<AnalyticsSummary>(
      ApiEndpoints.analyticsSummary,
      cancelToken: cancelToken,
      decoder: (json) => AnalyticsSummary.fromJson(
        JsonParsers.requireMap(json, context: 'analyticsSummary'),
      ),
    );
    return response.data;
  }
}
