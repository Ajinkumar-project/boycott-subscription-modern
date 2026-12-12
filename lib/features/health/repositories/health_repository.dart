import 'package:boycott_subscription/core/constants/api_constants.dart';
import 'package:boycott_subscription/core/network/api_client.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/features/health/models/health_status.dart';
import 'package:dio/dio.dart';

/// Repository contract for `GET /api/health/`.
abstract interface class HealthRepository {
  Future<HealthStatus> checkHealth({CancelToken? cancelToken});
}

/// Django REST implementation of [HealthRepository].
class BackendHealthRepository implements HealthRepository {
  BackendHealthRepository({required ApiClient apiClient})
    : _apiClient = apiClient;

  final ApiClient _apiClient;

  @override
  Future<HealthStatus> checkHealth({CancelToken? cancelToken}) async {
    final response = await _apiClient.get<HealthStatus>(
      ApiEndpoints.health,
      requiresAuth: false,
      cancelToken: cancelToken,
      decoder: (json) => HealthStatus.fromJson(
        JsonParsers.requireMap(json, context: 'health'),
      ),
    );
    return response.data;
  }
}
