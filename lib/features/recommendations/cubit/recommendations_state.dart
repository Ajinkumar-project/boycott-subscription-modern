import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/features/recommendations/models/recommendation_models.dart';
import 'package:flutter/foundation.dart';

/// Lifecycle states for personalized recommendations, mixes, and similar tracks.
enum RecommendationsStatus {
  initial,
  loading,
  loaded,
  empty,
  unauthenticated,
  offline,
  error,
}

/// Resolves an ordered, deduplicated list of [RecommendedTrack]s from a
/// [SimilarTracksResponse], preferring structured `items` and falling back to
/// `results` + `reasons`.
List<RecommendedTrack> resolveSimilarRecommendedTracks(
  SimilarTracksResponse response,
) {
  final tracks = <RecommendedTrack>[];
  final seenIds = <String>{};

  if (response.items.isNotEmpty) {
    for (final item in response.items) {
      final id = item.song.effectiveProviderId;
      if (id.isNotEmpty && !seenIds.add(id)) {
        continue;
      }
      final fallbackReason =
          response.reasons[id] ?? response.reasons[item.song.id];
      tracks.add(
        (item.reason == null || item.reason!.trim().isEmpty) &&
                fallbackReason != null
            ? RecommendedTrack(
                song: item.song,
                reason: fallbackReason,
                score: item.score,
                primarySignal: item.primarySignal,
                extra: item.extra,
              )
            : item,
      );
    }
    return List<RecommendedTrack>.unmodifiable(tracks);
  }

  for (final song in response.results) {
    final id = song.effectiveProviderId;
    if (id.isNotEmpty && !seenIds.add(id)) {
      continue;
    }
    final reason = response.reasons[id] ?? response.reasons[song.id];
    tracks.add(RecommendedTrack(song: song, reason: reason));
  }
  return List<RecommendedTrack>.unmodifiable(tracks);
}

/// Immutable state for `RecommendationsCubit`.
@immutable
class RecommendationsState {
  RecommendationsState({
    this.status = RecommendationsStatus.initial,
    List<RecommendedTrack> tracks = const <RecommendedTrack>[],
    this.coldStart,
    this.label,
    this.selectedLanguage,
    List<CuratedMix> mixes = const <CuratedMix>[],
    this.isMixesLoading = false,
    this.mixesError,
    this.similarStatus = RecommendationsStatus.initial,
    this.similarSeedSongId,
    this.similarSeedSong,
    this.similarLabel,
    this.similarSource,
    List<RecommendedTrack> similarTracks = const <RecommendedTrack>[],
    this.similarError,
    this.feedbackSummary = const RecommendationFeedbackSummary(),
    this.isFeedbackLoading = false,
    this.feedbackError,
    Set<String> pendingFeedbackIds = const <String>{},
    this.isRefreshing = false,
    this.isFromCache = false,
    this.lastUpdatedAt,
    this.error,
    this.mutationError,
  }) : tracks = List<RecommendedTrack>.unmodifiable(tracks),
       mixes = List<CuratedMix>.unmodifiable(mixes),
       similarTracks = List<RecommendedTrack>.unmodifiable(similarTracks),
       pendingFeedbackIds = Set<String>.unmodifiable(pendingFeedbackIds);

  const RecommendationsState.initial()
    : status = RecommendationsStatus.initial,
      tracks = const <RecommendedTrack>[],
      coldStart = null,
      label = null,
      selectedLanguage = null,
      mixes = const <CuratedMix>[],
      isMixesLoading = false,
      mixesError = null,
      similarStatus = RecommendationsStatus.initial,
      similarSeedSongId = null,
      similarSeedSong = null,
      similarLabel = null,
      similarSource = null,
      similarTracks = const <RecommendedTrack>[],
      similarError = null,
      feedbackSummary = const RecommendationFeedbackSummary(),
      isFeedbackLoading = false,
      feedbackError = null,
      pendingFeedbackIds = const <String>{},
      isRefreshing = false,
      isFromCache = false,
      lastUpdatedAt = null,
      error = null,
      mutationError = null;

  final RecommendationsStatus status;
  final List<RecommendedTrack> tracks;
  final bool? coldStart;
  final String? label;
  final String? selectedLanguage;

  final List<CuratedMix> mixes;
  final bool isMixesLoading;
  final AppFailure? mixesError;

  final RecommendationsStatus similarStatus;
  final String? similarSeedSongId;
  final NormalizedSong? similarSeedSong;
  final String? similarLabel;
  final String? similarSource;
  final List<RecommendedTrack> similarTracks;
  final AppFailure? similarError;

  final RecommendationFeedbackSummary feedbackSummary;
  final bool isFeedbackLoading;
  final AppFailure? feedbackError;

  final Set<String> pendingFeedbackIds;
  final bool isRefreshing;
  final bool isFromCache;
  final DateTime? lastUpdatedAt;
  final AppFailure? error;
  final AppFailure? mutationError;

  bool get isLoading => status == RecommendationsStatus.loading;

  Set<String> get dismissedIds => feedbackSummary.dismissedIds.toSet();
  Set<String> get moreLikeIds => feedbackSummary.moreLikeIds.toSet();
  Set<String> get lessLikeIds => feedbackSummary.lessLikeIds.toSet();

  /// Tracks currently visible after excluding dismissed items.
  List<RecommendedTrack> get visibleTracks {
    final dismissed = dismissedIds;
    if (dismissed.isEmpty) {
      return tracks;
    }
    return tracks
        .where((track) => !dismissed.contains(track.song.effectiveProviderId))
        .toList(growable: false);
  }

  /// Similar tracks excluding dismissed items.
  List<RecommendedTrack> get visibleSimilarTracks {
    final dismissed = dismissedIds;
    if (dismissed.isEmpty) {
      return similarTracks;
    }
    return similarTracks
        .where((track) => !dismissed.contains(track.song.effectiveProviderId))
        .toList(growable: false);
  }

  bool get hasAnyContent =>
      visibleTracks.isNotEmpty ||
      mixes.isNotEmpty ||
      feedbackSummary.items.isNotEmpty;

  bool isFeedbackPending(String providerId) =>
      pendingFeedbackIds.contains(providerId.trim());

  /// Resolves the active feedback classification for [providerId], if any.
  RecommendationFeedbackType? feedbackFor(String providerId) {
    final normalized = providerId.trim();
    if (normalized.isEmpty) {
      return null;
    }
    for (final item in feedbackSummary.items) {
      if (item.providerId.trim() == normalized && item.feedbackType != null) {
        return item.feedbackType;
      }
    }
    if (dismissedIds.contains(normalized)) {
      return RecommendationFeedbackType.dismiss;
    }
    if (moreLikeIds.contains(normalized)) {
      return RecommendationFeedbackType.moreLike;
    }
    if (lessLikeIds.contains(normalized)) {
      return RecommendationFeedbackType.lessLike;
    }
    return null;
  }

  RecommendationsState copyWith({
    RecommendationsStatus? status,
    List<RecommendedTrack>? tracks,
    bool? coldStart,
    bool clearColdStart = false,
    String? label,
    bool clearLabel = false,
    String? selectedLanguage,
    bool clearSelectedLanguage = false,
    List<CuratedMix>? mixes,
    bool? isMixesLoading,
    AppFailure? mixesError,
    bool clearMixesError = false,
    RecommendationsStatus? similarStatus,
    String? similarSeedSongId,
    bool clearSimilarSeed = false,
    NormalizedSong? similarSeedSong,
    String? similarLabel,
    String? similarSource,
    List<RecommendedTrack>? similarTracks,
    AppFailure? similarError,
    bool clearSimilarError = false,
    RecommendationFeedbackSummary? feedbackSummary,
    bool? isFeedbackLoading,
    AppFailure? feedbackError,
    bool clearFeedbackError = false,
    Set<String>? pendingFeedbackIds,
    bool? isRefreshing,
    bool? isFromCache,
    DateTime? lastUpdatedAt,
    bool clearLastUpdatedAt = false,
    AppFailure? error,
    bool clearError = false,
    AppFailure? mutationError,
    bool clearMutationError = false,
  }) {
    return RecommendationsState(
      status: status ?? this.status,
      tracks: tracks ?? this.tracks,
      coldStart: clearColdStart ? null : (coldStart ?? this.coldStart),
      label: clearLabel ? null : (label ?? this.label),
      selectedLanguage: clearSelectedLanguage
          ? null
          : (selectedLanguage ?? this.selectedLanguage),
      mixes: mixes ?? this.mixes,
      isMixesLoading: isMixesLoading ?? this.isMixesLoading,
      mixesError: clearMixesError ? null : (mixesError ?? this.mixesError),
      similarStatus: similarStatus ?? this.similarStatus,
      similarSeedSongId: clearSimilarSeed
          ? null
          : (similarSeedSongId ?? this.similarSeedSongId),
      similarSeedSong: clearSimilarSeed
          ? null
          : (similarSeedSong ?? this.similarSeedSong),
      similarLabel: clearSimilarSeed
          ? null
          : (similarLabel ?? this.similarLabel),
      similarSource: clearSimilarSeed
          ? null
          : (similarSource ?? this.similarSource),
      similarTracks: clearSimilarSeed
          ? const <RecommendedTrack>[]
          : (similarTracks ?? this.similarTracks),
      similarError: clearSimilarError
          ? null
          : (similarError ?? this.similarError),
      feedbackSummary: feedbackSummary ?? this.feedbackSummary,
      isFeedbackLoading: isFeedbackLoading ?? this.isFeedbackLoading,
      feedbackError: clearFeedbackError
          ? null
          : (feedbackError ?? this.feedbackError),
      pendingFeedbackIds: pendingFeedbackIds ?? this.pendingFeedbackIds,
      isRefreshing: isRefreshing ?? this.isRefreshing,
      isFromCache: isFromCache ?? this.isFromCache,
      lastUpdatedAt: clearLastUpdatedAt
          ? null
          : (lastUpdatedAt ?? this.lastUpdatedAt),
      error: clearError ? null : (error ?? this.error),
      mutationError: clearMutationError
          ? null
          : (mutationError ?? this.mutationError),
    );
  }
}
