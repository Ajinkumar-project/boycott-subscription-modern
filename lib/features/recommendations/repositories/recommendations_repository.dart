import 'package:boycott_subscription/core/constants/api_constants.dart';
import 'package:boycott_subscription/core/network/api_client.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/features/recommendations/models/recommendation_models.dart';
import 'package:dio/dio.dart';

/// Repository contract for Module 12 (`/api/recommendations/*`).
abstract interface class RecommendationsRepository {
  Future<RecommendationsResponse> getRecommendations({
    String? language,
    CancelToken? cancelToken,
  });

  Future<RecommendationMixesResponse> getMixes({CancelToken? cancelToken});

  Future<RecommendationFeedbackSummary> getFeedback({CancelToken? cancelToken});

  Future<RecommendationFeedbackSummary> submitFeedback(
    RecommendationFeedbackRequest request, {
    CancelToken? cancelToken,
  });

  Future<RecommendationFeedbackSummary> deleteFeedback(
    String providerId, {
    CancelToken? cancelToken,
  });

  Future<SimilarTracksResponse> getSimilarTracks(
    String providerSongId, {
    SimilarTracksQuery query = const SimilarTracksQuery(),
    CancelToken? cancelToken,
  });
}

/// Django REST implementation of [RecommendationsRepository].
class BackendRecommendationsRepository implements RecommendationsRepository {
  BackendRecommendationsRepository({required ApiClient apiClient})
    : _apiClient = apiClient;

  final ApiClient _apiClient;

  @override
  Future<RecommendationsResponse> getRecommendations({
    String? language,
    CancelToken? cancelToken,
  }) async {
    final trimmed = language?.trim();
    final response = await _apiClient.get<RecommendationsResponse>(
      ApiEndpoints.recommendations,
      queryParameters: (trimmed != null && trimmed.isNotEmpty)
          ? <String, dynamic>{'language': trimmed}
          : null,
      cancelToken: cancelToken,
      decoder: (json) => RecommendationsResponse.fromJson(
        JsonParsers.requireMap(json, context: 'recommendations'),
      ),
    );
    return response.data;
  }

  @override
  Future<RecommendationMixesResponse> getMixes({
    CancelToken? cancelToken,
  }) async {
    final response = await _apiClient.get<RecommendationMixesResponse>(
      ApiEndpoints.recommendationsMixes,
      cancelToken: cancelToken,
      decoder: (json) => RecommendationMixesResponse.fromJson(
        JsonParsers.requireMap(json, context: 'recommendationMixes'),
      ),
    );
    return response.data;
  }

  @override
  Future<RecommendationFeedbackSummary> getFeedback({
    CancelToken? cancelToken,
  }) async {
    final response = await _apiClient.get<RecommendationFeedbackSummary>(
      ApiEndpoints.recommendationsFeedback,
      cancelToken: cancelToken,
      decoder: (json) => RecommendationFeedbackSummary.fromJson(
        JsonParsers.requireMap(json, context: 'recommendationFeedback'),
      ),
    );
    return response.data;
  }

  @override
  Future<RecommendationFeedbackSummary> submitFeedback(
    RecommendationFeedbackRequest request, {
    CancelToken? cancelToken,
  }) async {
    final response = await _apiClient.post<RecommendationFeedbackSummary>(
      ApiEndpoints.recommendationsFeedback,
      data: request.toJson(),
      cancelToken: cancelToken,
      decoder: (json) => RecommendationFeedbackSummary.fromJson(
        JsonParsers.requireMap(json, context: 'submitRecommendationFeedback'),
      ),
    );
    return response.data;
  }

  @override
  Future<RecommendationFeedbackSummary> deleteFeedback(
    String providerId, {
    CancelToken? cancelToken,
  }) async {
    final id = JsonParsers.validateNonEmptyId(providerId, name: 'provider_id');
    final response = await _apiClient.delete<RecommendationFeedbackSummary>(
      ApiEndpoints.recommendationsFeedback,
      queryParameters: <String, dynamic>{'provider_id': id},
      cancelToken: cancelToken,
      decoder: (json) => RecommendationFeedbackSummary.fromJson(
        JsonParsers.requireMap(json, context: 'deleteRecommendationFeedback'),
      ),
    );
    return response.data;
  }

  @override
  Future<SimilarTracksResponse> getSimilarTracks(
    String providerSongId, {
    SimilarTracksQuery query = const SimilarTracksQuery(),
    CancelToken? cancelToken,
  }) async {
    final id = JsonParsers.validateNonEmptyId(
      providerSongId,
      name: 'provider_song_id',
    );
    final queryParams = query.toQueryParameters();
    final response = await _apiClient.get<SimilarTracksResponse>(
      ApiEndpoints.recommendationsSimilar(id),
      queryParameters: queryParams.isEmpty ? null : queryParams,
      cancelToken: cancelToken,
      decoder: (json) => SimilarTracksResponse.fromJson(
        JsonParsers.requireMap(json, context: 'similarTracks'),
      ),
    );
    return response.data;
  }
}
