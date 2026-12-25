import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/core/storage/download_destination.dart';
import 'package:boycott_subscription/core/storage/offline_media_storage.dart';
import 'package:boycott_subscription/core/storage/public_media_exporter.dart';
import 'package:boycott_subscription/features/account/models/user_preferences.dart';
import 'package:boycott_subscription/features/catalog/utils/catalog_item_helpers.dart';
import 'package:boycott_subscription/features/downloads/models/download_models.dart';

/// Lifecycle status of the device's Offline Library listing.
enum DownloadsLibraryStatus { initial, loading, loaded, empty, error }

/// Client-side status of a queued, active, finished, failed, or cancelled
/// device download task.
enum DownloadTaskStatus {
  queued,
  downloading,
  completed,
  failed,
  cancelled;

  bool get isActive =>
      this == DownloadTaskStatus.queued ||
      this == DownloadTaskStatus.downloading;
}

/// Represents a single device download task managed by `DownloadsCubit`.
class DownloadTask {
  const DownloadTask({
    required this.providerId,
    required this.song,
    required this.status,
    required this.queuedAt,
    this.selectedQuality,
    this.progress,
    this.error,
    this.ownerUserId,
    this.completedRecord,
    this.exportResult,
    this.exportWarning,
  });

  final String providerId;
  final NormalizedSong song;
  final DownloadTaskStatus status;
  final PlaybackQuality? selectedQuality;

  /// Transfer progress fraction (`0.0`–`1.0`) when the server reports
  /// `Content-Length`, or `null` when indeterminate.
  final double? progress;
  final AppFailure? error;
  final String? ownerUserId;
  final DateTime queuedAt;
  final OfflineTrackRecord? completedRecord;
  final PublicMediaExportResult? exportResult;
  final String? exportWarning;

  bool get isQueued => status == DownloadTaskStatus.queued;
  bool get isDownloading => status == DownloadTaskStatus.downloading;
  bool get isActive => status.isActive;
  bool get isCompleted => status == DownloadTaskStatus.completed;
  bool get isFailed => status == DownloadTaskStatus.failed;
  bool get isCancelled => status == DownloadTaskStatus.cancelled;

  String get title => song.title.isNotEmpty ? song.title : providerId;

  String get artistDisplay {
    if (song.artists.isEmpty) {
      return '';
    }
    return song.artists
        .map((artist) => artist.name)
        .where((name) => name.trim().isNotEmpty)
        .join(', ');
  }

  String? get artworkUrl => song.artworkUrl;

  DownloadTask copyWith({
    NormalizedSong? song,
    DownloadTaskStatus? status,
    PlaybackQuality? selectedQuality,
    double? progress,
    bool clearProgress = false,
    AppFailure? error,
    bool clearError = false,
    String? ownerUserId,
    DateTime? queuedAt,
    OfflineTrackRecord? completedRecord,
    bool clearCompletedRecord = false,
    PublicMediaExportResult? exportResult,
    bool clearExportResult = false,
    String? exportWarning,
    bool clearExportWarning = false,
  }) {
    return DownloadTask(
      providerId: providerId,
      song: song ?? this.song,
      status: status ?? this.status,
      selectedQuality: selectedQuality ?? this.selectedQuality,
      progress: clearProgress ? null : (progress ?? this.progress),
      error: clearError ? null : (error ?? this.error),
      ownerUserId: ownerUserId ?? this.ownerUserId,
      queuedAt: queuedAt ?? this.queuedAt,
      completedRecord: clearCompletedRecord
          ? null
          : (completedRecord ?? this.completedRecord),
      exportResult: clearExportResult
          ? null
          : (exportResult ?? this.exportResult),
      exportWarning: clearExportWarning
          ? null
          : (exportWarning ?? this.exportWarning),
    );
  }
}

/// Immutable state exposed by `DownloadsCubit` for device offline tracks,
/// active/queued transfers, storage accounting, and platform capability notices.
class DownloadsState {
  const DownloadsState({
    required this.status,
    this.offlineTracks = const <OfflineTrackRecord>[],
    this.tasks = const <String, DownloadTask>{},
    this.totalSizeBytes = 0,
    this.maxConcurrentDownloads = 2,
    this.pendingStorageIds = const <String>{},
    this.exportingIds = const <String>{},
    this.isRefreshing = false,
    this.isSupported = true,
    this.supportsPublicExport = false,
    this.supportsCustomExportPicker = false,
    this.hasNativeFilesystemGuarantees = true,
    this.downloadDestination = DownloadDestination.defaultDestination,
    this.isPickingDestination = false,
    this.lastExportMessage,
    this.lastExportWarning,
    this.activeUserId,
    this.error,
    this.mutationError,
  });

  const DownloadsState.initial({
    this.maxConcurrentDownloads = 2,
    this.isSupported = true,
    this.supportsPublicExport = false,
    this.supportsCustomExportPicker = false,
    this.hasNativeFilesystemGuarantees = true,
    this.downloadDestination = DownloadDestination.defaultDestination,
    this.activeUserId,
  }) : status = DownloadsLibraryStatus.initial,
       offlineTracks = const <OfflineTrackRecord>[],
       tasks = const <String, DownloadTask>{},
       totalSizeBytes = 0,
       pendingStorageIds = const <String>{},
       exportingIds = const <String>{},
       isRefreshing = false,
       isPickingDestination = false,
       lastExportMessage = null,
       lastExportWarning = null,
       error = null,
       mutationError = null;

  final DownloadsLibraryStatus status;
  final List<OfflineTrackRecord> offlineTracks;
  final Map<String, DownloadTask> tasks;
  final int totalSizeBytes;
  final int maxConcurrentDownloads;
  final Set<String> pendingStorageIds;
  final Set<String> exportingIds;
  final bool isRefreshing;
  final bool isSupported;
  final bool supportsPublicExport;
  final bool supportsCustomExportPicker;
  final bool hasNativeFilesystemGuarantees;
  final DownloadDestination downloadDestination;
  final bool isPickingDestination;
  final String? lastExportMessage;
  final String? lastExportWarning;
  final String? activeUserId;
  final AppFailure? error;
  final AppFailure? mutationError;

  bool get isLoading => status == DownloadsLibraryStatus.loading;
  bool get hasOfflineTracks => offlineTracks.isNotEmpty;
  bool get hasActiveTasks => tasks.values.any((task) => task.isActive);

  List<DownloadTask> get activeTasks {
    final active = tasks.values
        .where((t) => t.isActive)
        .toList(growable: false);
    active.sort((a, b) {
      if (a.status != b.status) {
        return a.isDownloading ? -1 : 1;
      }
      return a.queuedAt.compareTo(b.queuedAt);
    });
    return active;
  }

  List<DownloadTask> get failedOrCancelledTasks {
    final items = tasks.values
        .where((t) => t.isFailed || t.isCancelled)
        .toList(growable: false);
    items.sort((a, b) => b.queuedAt.compareTo(a.queuedAt));
    return items;
  }

  List<DownloadTask> get transferTasks => <DownloadTask>[
    ...activeTasks,
    ...failedOrCancelledTasks,
  ];

  OfflineTrackRecord? findOfflineTrack(String idOrProviderId) {
    final normalized = CatalogItemHelpers.extractProviderId(idOrProviderId);
    if (normalized.isEmpty) {
      return null;
    }
    for (final record in offlineTracks) {
      if (record.providerId.trim() == normalized) {
        return record;
      }
    }
    return null;
  }

  bool isTrackDownloaded(String idOrProviderId) =>
      findOfflineTrack(idOrProviderId) != null;

  DownloadTask? taskForTrack(String idOrProviderId) {
    final normalized = CatalogItemHelpers.extractProviderId(idOrProviderId);
    if (normalized.isEmpty) {
      return null;
    }
    return tasks[normalized];
  }

  bool isStorageBusy(String idOrProviderId) {
    final normalized = CatalogItemHelpers.extractProviderId(idOrProviderId);
    return normalized.isNotEmpty && pendingStorageIds.contains(normalized);
  }

  bool isExportBusy(String idOrProviderId) {
    final normalized = CatalogItemHelpers.extractProviderId(idOrProviderId);
    return normalized.isNotEmpty && exportingIds.contains(normalized);
  }

  /// Tracks downloaded by the current signed-in user (or legacy tracks without
  /// owner metadata when viewing locally).
  List<OfflineTrackRecord> get tracksOwnedByActiveAccount {
    final current = activeUserId?.trim();
    if (current == null || current.isEmpty) {
      return offlineTracks;
    }
    return offlineTracks
        .where(
          (t) =>
              t.ownerUserId == null ||
              t.ownerUserId!.isEmpty ||
              t.ownerUserId == current,
        )
        .toList(growable: false);
  }

  /// Local device tracks originally saved under a different account. Remains
  /// playable offline without deletion.
  List<OfflineTrackRecord> get tracksFromOtherAccounts {
    final current = activeUserId?.trim();
    if (current == null || current.isEmpty) {
      return const <OfflineTrackRecord>[];
    }
    return offlineTracks
        .where(
          (t) =>
              t.ownerUserId != null &&
              t.ownerUserId!.isNotEmpty &&
              t.ownerUserId != current,
        )
        .toList(growable: false);
  }

  DownloadsState copyWith({
    DownloadsLibraryStatus? status,
    List<OfflineTrackRecord>? offlineTracks,
    Map<String, DownloadTask>? tasks,
    int? totalSizeBytes,
    int? maxConcurrentDownloads,
    Set<String>? pendingStorageIds,
    Set<String>? exportingIds,
    bool? isRefreshing,
    bool? isSupported,
    bool? supportsPublicExport,
    bool? supportsCustomExportPicker,
    bool? hasNativeFilesystemGuarantees,
    DownloadDestination? downloadDestination,
    bool? isPickingDestination,
    String? lastExportMessage,
    bool clearLastExportMessage = false,
    String? lastExportWarning,
    bool clearLastExportWarning = false,
    String? activeUserId,
    bool clearActiveUserId = false,
    AppFailure? error,
    bool clearError = false,
    AppFailure? mutationError,
    bool clearMutationError = false,
  }) {
    return DownloadsState(
      status: status ?? this.status,
      offlineTracks: offlineTracks != null
          ? List<OfflineTrackRecord>.unmodifiable(offlineTracks)
          : this.offlineTracks,
      tasks: tasks != null
          ? Map<String, DownloadTask>.unmodifiable(tasks)
          : this.tasks,
      totalSizeBytes: totalSizeBytes ?? this.totalSizeBytes,
      maxConcurrentDownloads:
          maxConcurrentDownloads ?? this.maxConcurrentDownloads,
      pendingStorageIds: pendingStorageIds != null
          ? Set<String>.unmodifiable(pendingStorageIds)
          : this.pendingStorageIds,
      exportingIds: exportingIds != null
          ? Set<String>.unmodifiable(exportingIds)
          : this.exportingIds,
      isRefreshing: isRefreshing ?? this.isRefreshing,
      isSupported: isSupported ?? this.isSupported,
      supportsPublicExport: supportsPublicExport ?? this.supportsPublicExport,
      supportsCustomExportPicker:
          supportsCustomExportPicker ?? this.supportsCustomExportPicker,
      hasNativeFilesystemGuarantees:
          hasNativeFilesystemGuarantees ?? this.hasNativeFilesystemGuarantees,
      downloadDestination: downloadDestination ?? this.downloadDestination,
      isPickingDestination: isPickingDestination ?? this.isPickingDestination,
      lastExportMessage: clearLastExportMessage
          ? null
          : (lastExportMessage ?? this.lastExportMessage),
      lastExportWarning: clearLastExportWarning
          ? null
          : (lastExportWarning ?? this.lastExportWarning),
      activeUserId: clearActiveUserId
          ? null
          : (activeUserId ?? this.activeUserId),
      error: clearError ? null : (error ?? this.error),
      mutationError: clearMutationError
          ? null
          : (mutationError ?? this.mutationError),
    );
  }
}

/// Helper to parse available [PlaybackQuality] options advertised by
/// [DownloadResolveResponse].
List<PlaybackQuality> parseAvailableDownloadQualities(
  DownloadResolveResponse resolution,
) {
  final qualities = <PlaybackQuality>[];
  final seen = <PlaybackQuality>{};
  for (final raw in <String>[
    ...resolution.availableQualities,
    ...resolution.candidateQualities,
  ]) {
    final parsed = PlaybackQuality.tryFromWire(raw);
    if (parsed != null && seen.add(parsed)) {
      qualities.add(parsed);
    }
  }
  return qualities;
}
