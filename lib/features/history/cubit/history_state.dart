import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/features/history/models/history_models.dart';

/// Lifecycle states for `/api/history/recently-played/`.
enum HistoryStatus {
  initial,
  loading,
  loaded,
  empty,
  offline,
  error,
  unauthenticated,
}

/// Immutable state exposed by `HistoryCubit`.
class HistoryState {
  const HistoryState({
    required this.status,
    this.entries = const <HistoryTrackEntry>[],
    this.isRefreshing = false,
    this.isClearing = false,
    this.isFromCache = false,
    this.privateListeningMode,
    this.recordListeningHistory,
    this.isTelemetryPrivacySuppressed = false,
    this.lastClearedCount,
    this.lastUpdatedAt,
    this.error,
    this.mutationError,
  });

  const HistoryState.initial() : this(status: HistoryStatus.initial);

  final HistoryStatus status;
  final List<HistoryTrackEntry> entries;
  final bool isRefreshing;
  final bool isClearing;
  final bool isFromCache;
  final bool? privateListeningMode;
  final bool? recordListeningHistory;
  final bool isTelemetryPrivacySuppressed;
  final int? lastClearedCount;
  final DateTime? lastUpdatedAt;
  final AppFailure? error;
  final AppFailure? mutationError;

  bool get isLoading => status == HistoryStatus.loading;
  bool get hasEntries => entries.isNotEmpty;

  /// True when backend account privacy settings or active playback telemetry
  /// responses indicate that new plays are not being recorded to history.
  bool get isRecordingPaused =>
      privateListeningMode == true ||
      recordListeningHistory == false ||
      isTelemetryPrivacySuppressed;

  HistoryState copyWith({
    HistoryStatus? status,
    List<HistoryTrackEntry>? entries,
    bool? isRefreshing,
    bool? isClearing,
    bool? isFromCache,
    bool? privateListeningMode,
    bool? recordListeningHistory,
    bool? isTelemetryPrivacySuppressed,
    int? lastClearedCount,
    bool clearLastClearedCount = false,
    DateTime? lastUpdatedAt,
    bool clearLastUpdatedAt = false,
    AppFailure? error,
    bool clearError = false,
    AppFailure? mutationError,
    bool clearMutationError = false,
  }) {
    return HistoryState(
      status: status ?? this.status,
      entries: entries ?? this.entries,
      isRefreshing: isRefreshing ?? this.isRefreshing,
      isClearing: isClearing ?? this.isClearing,
      isFromCache: isFromCache ?? this.isFromCache,
      privateListeningMode: privateListeningMode ?? this.privateListeningMode,
      recordListeningHistory:
          recordListeningHistory ?? this.recordListeningHistory,
      isTelemetryPrivacySuppressed:
          isTelemetryPrivacySuppressed ?? this.isTelemetryPrivacySuppressed,
      lastClearedCount: clearLastClearedCount
          ? null
          : (lastClearedCount ?? this.lastClearedCount),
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
