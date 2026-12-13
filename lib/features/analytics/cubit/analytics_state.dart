import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/features/analytics/models/analytics_models.dart';
import 'package:flutter/foundation.dart';

/// Lifecycle states for Listening Analytics summary loading.
enum AnalyticsStatus {
  initial,
  loading,
  loaded,
  empty,
  unauthenticated,
  offline,
  error,
}

/// Returns true only when every reported listening analytics count and list is
/// zero/empty, avoiding fabricated fallback metrics.
bool isAnalyticsSummaryEmpty(AnalyticsSummary summary) {
  return summary.qualifiedPlays <= 0 &&
      summary.listeningMinutes <= 0 &&
      summary.favoritesCount <= 0 &&
      summary.savedAlbumsCount <= 0 &&
      summary.followedArtistsCount <= 0 &&
      summary.topLanguages.isEmpty &&
      summary.topArtists.isEmpty;
}

/// Immutable state for `AnalyticsCubit`.
@immutable
class AnalyticsState {
  const AnalyticsState({
    this.status = AnalyticsStatus.initial,
    this.summary,
    this.isRefreshing = false,
    this.isFromCache = false,
    this.lastUpdatedAt,
    this.error,
  });

  const AnalyticsState.initial()
    : status = AnalyticsStatus.initial,
      summary = null,
      isRefreshing = false,
      isFromCache = false,
      lastUpdatedAt = null,
      error = null;

  final AnalyticsStatus status;
  final AnalyticsSummary? summary;
  final bool isRefreshing;
  final bool isFromCache;
  final DateTime? lastUpdatedAt;
  final AppFailure? error;

  bool get isLoading => status == AnalyticsStatus.loading;
  bool get hasSummary => summary != null;

  AnalyticsState copyWith({
    AnalyticsStatus? status,
    AnalyticsSummary? summary,
    bool clearSummary = false,
    bool? isRefreshing,
    bool? isFromCache,
    DateTime? lastUpdatedAt,
    bool clearLastUpdatedAt = false,
    AppFailure? error,
    bool clearError = false,
  }) {
    return AnalyticsState(
      status: status ?? this.status,
      summary: clearSummary ? null : (summary ?? this.summary),
      isRefreshing: isRefreshing ?? this.isRefreshing,
      isFromCache: isFromCache ?? this.isFromCache,
      lastUpdatedAt: clearLastUpdatedAt
          ? null
          : (lastUpdatedAt ?? this.lastUpdatedAt),
      error: clearError ? null : (error ?? this.error),
    );
  }
}
