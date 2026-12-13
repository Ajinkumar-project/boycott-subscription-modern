import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:flutter/foundation.dart';

/// Lifecycle states for Smart Queue recommendation generation.
enum SmartQueueStatus { idle, loading, ready, empty, error }

/// Immutable state for `SmartQueueCubit`.
@immutable
class SmartQueueState {
  SmartQueueState({
    this.status = SmartQueueStatus.idle,
    this.smartQueueEnabled = true,
    this.autoplaySimilar = true,
    this.discoveryBalance = 50,
    this.excludeRecent = true,
    List<String> preferredLanguages = const <String>[],
    this.explicitEnabled = true,
    this.isGenerating = false,
    this.isSyncingPreferences = false,
    this.lastSeedSongId,
    this.lastAddedCount = 0,
    Map<String, String> reasonMap = const <String, String>{},
    List<String> skippedIds = const <String>[],
    this.error,
  }) : preferredLanguages = List<String>.unmodifiable(preferredLanguages),
       reasonMap = Map<String, String>.unmodifiable(reasonMap),
       skippedIds = List<String>.unmodifiable(skippedIds);

  const SmartQueueState.initial()
    : status = SmartQueueStatus.idle,
      smartQueueEnabled = true,
      autoplaySimilar = true,
      discoveryBalance = 50,
      excludeRecent = true,
      preferredLanguages = const <String>[],
      explicitEnabled = true,
      isGenerating = false,
      isSyncingPreferences = false,
      lastSeedSongId = null,
      lastAddedCount = 0,
      reasonMap = const <String, String>{},
      skippedIds = const <String>[],
      error = null;

  final SmartQueueStatus status;
  final bool smartQueueEnabled;
  final bool autoplaySimilar;
  final int discoveryBalance;
  final bool excludeRecent;
  final List<String> preferredLanguages;
  final bool explicitEnabled;
  final bool isGenerating;
  final bool isSyncingPreferences;
  final String? lastSeedSongId;
  final int lastAddedCount;
  final Map<String, String> reasonMap;
  final List<String> skippedIds;
  final AppFailure? error;

  String? reasonFor(String providerId) => reasonMap[providerId.trim()];

  SmartQueueState copyWith({
    SmartQueueStatus? status,
    bool? smartQueueEnabled,
    bool? autoplaySimilar,
    int? discoveryBalance,
    bool? excludeRecent,
    List<String>? preferredLanguages,
    bool? explicitEnabled,
    bool? isGenerating,
    bool? isSyncingPreferences,
    String? lastSeedSongId,
    bool clearLastSeedSongId = false,
    int? lastAddedCount,
    Map<String, String>? reasonMap,
    List<String>? skippedIds,
    AppFailure? error,
    bool clearError = false,
  }) {
    return SmartQueueState(
      status: status ?? this.status,
      smartQueueEnabled: smartQueueEnabled ?? this.smartQueueEnabled,
      autoplaySimilar: autoplaySimilar ?? this.autoplaySimilar,
      discoveryBalance: (discoveryBalance ?? this.discoveryBalance).clamp(
        0,
        100,
      ),
      excludeRecent: excludeRecent ?? this.excludeRecent,
      preferredLanguages: preferredLanguages ?? this.preferredLanguages,
      explicitEnabled: explicitEnabled ?? this.explicitEnabled,
      isGenerating: isGenerating ?? this.isGenerating,
      isSyncingPreferences: isSyncingPreferences ?? this.isSyncingPreferences,
      lastSeedSongId: clearLastSeedSongId
          ? null
          : (lastSeedSongId ?? this.lastSeedSongId),
      lastAddedCount: lastAddedCount ?? this.lastAddedCount,
      reasonMap: reasonMap ?? this.reasonMap,
      skippedIds: skippedIds ?? this.skippedIds,
      error: clearError ? null : (error ?? this.error),
    );
  }
}
