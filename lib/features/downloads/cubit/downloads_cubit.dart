import 'dart:async';

import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/errors/app_failure_mapper.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/core/storage/download_destination.dart';
import 'package:boycott_subscription/core/storage/offline_media_storage.dart';
import 'package:boycott_subscription/core/storage/preferences_storage.dart';
import 'package:boycott_subscription/core/storage/public_media_exporter.dart';
import 'package:boycott_subscription/features/account/models/user_preferences.dart';
import 'package:boycott_subscription/features/account/repositories/account_repository.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_cubit.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_state.dart';
import 'package:boycott_subscription/features/catalog/utils/catalog_item_helpers.dart';
import 'package:boycott_subscription/features/downloads/cubit/downloads_state.dart';
import 'package:boycott_subscription/features/downloads/models/download_models.dart';
import 'package:boycott_subscription/features/downloads/services/offline_download_service.dart';
import 'package:boycott_subscription/features/playback/bloc/player_bloc.dart';
import 'package:boycott_subscription/features/playback/bloc/player_event.dart';
import 'package:boycott_subscription/features/playback/models/queue_item.dart';
import 'package:dio/dio.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Application state manager for device-local offline downloads and the Offline
/// Library.
///
/// Manages download queueing, configurable concurrency, progress reporting,
/// cancellation, retry, duplicate avoidance, local file reconciliation,
/// rename/delete actions, offline playback dispatch into [PlayerBloc], and
/// authentication lifecycle isolation (cancelling active network downloads on
/// sign-out or account change while keeping saved offline audio playable).
class DownloadsCubit extends Cubit<DownloadsState> {
  DownloadsCubit({
    required OfflineDownloadCoordinator coordinator,
    required OfflineMediaStorage offlineStorage,
    AccountRepository? accountRepository,
    AuthCubit? authCubit,
    PlayerBloc? playerBloc,
    PublicMediaExporter? publicMediaExporter,
    PreferencesStorage? preferencesStorage,
    int maxConcurrentDownloads = 2,
    DateTime Function()? clock,
  }) : assert(
         maxConcurrentDownloads >= 1,
         'maxConcurrentDownloads must be >= 1',
       ),
       _coordinator = coordinator,
       _offlineStorage = offlineStorage,
       _accountRepository = accountRepository,
       _authCubit = authCubit,
       _playerBloc = playerBloc,
       _publicMediaExporter = publicMediaExporter,
       _preferencesStorage = preferencesStorage,
       _maxConcurrentDownloads = maxConcurrentDownloads,
       _clock = clock ?? DateTime.now,
       _activeUserId = authCubit?.state.user?.id.toString(),
       super(
         DownloadsState.initial(
           maxConcurrentDownloads: maxConcurrentDownloads,
           isSupported: offlineStorage.isSupported,
           supportsPublicExport: publicMediaExporter?.isSupported ?? false,
           supportsCustomExportPicker:
               publicMediaExporter?.supportsCustomDestinationPicker ?? false,
           hasNativeFilesystemGuarantees:
               offlineStorage.hasNativeFilesystemGuarantees,
           downloadDestination: DownloadDestinationStore.read(
             preferencesStorage,
           ),
           activeUserId: authCubit?.state.user?.id.toString(),
         ),
       ) {
    _bindAuthLifecycle();
  }

  final OfflineDownloadCoordinator _coordinator;
  final OfflineMediaStorage _offlineStorage;
  final AccountRepository? _accountRepository;
  final AuthCubit? _authCubit;
  final PlayerBloc? _playerBloc;
  final PublicMediaExporter? _publicMediaExporter;
  final PreferencesStorage? _preferencesStorage;
  final int _maxConcurrentDownloads;
  final DateTime Function() _clock;

  StreamSubscription<AuthState>? _authSubscription;
  String? _activeUserId;
  int _epoch = 0;

  final List<String> _queuedIds = <String>[];
  final Map<String, CancelToken> _activeCancelTokens = <String, CancelToken>{};
  Future<void>? _inFlightLoad;
  Object? _inFlightLoadToken;

  void _bindAuthLifecycle() {
    final auth = _authCubit;
    if (auth == null) {
      return;
    }
    _authSubscription = auth.stream.listen((authState) {
      if (isClosed) {
        return;
      }
      if (authState is AuthUnauthenticated) {
        unawaited(_handleSignedOut());
        return;
      }
      if (authState is AuthAuthenticated) {
        final nextUserId = authState.user.id.toString();
        final userChanged =
            _activeUserId != null && _activeUserId != nextUserId;
        _activeUserId = nextUserId;
        if (userChanged) {
          unawaited(_handleAccountChanged(nextUserId));
        } else if (state.activeUserId != nextUserId) {
          _safeEmit(state.copyWith(activeUserId: nextUserId));
        }
      }
    });
  }

  Future<void> _handleSignedOut() async {
    _activeUserId = null;
    _epoch++;
    _cancelAllNetworkTransfers(reason: 'Signed out');
    final nextTasks = _clearTransientTasksOnAuthBoundary(state.tasks);
    _safeEmit(
      state.copyWith(
        tasks: nextTasks,
        clearActiveUserId: true,
        clearMutationError: true,
      ),
    );
    await loadOfflineLibrary(forceRefresh: true);
  }

  Future<void> _handleAccountChanged(String nextUserId) async {
    _epoch++;
    _cancelAllNetworkTransfers(reason: 'Account switched');
    final nextTasks = _clearTransientTasksOnAuthBoundary(state.tasks);
    _safeEmit(
      state.copyWith(
        tasks: nextTasks,
        activeUserId: nextUserId,
        clearMutationError: true,
      ),
    );
    await loadOfflineLibrary(forceRefresh: true);
  }

  Map<String, DownloadTask> _clearTransientTasksOnAuthBoundary(
    Map<String, DownloadTask> current,
  ) {
    final updated = <String, DownloadTask>{};
    for (final entry in current.entries) {
      if (entry.value.isActive) {
        updated[entry.key] = entry.value.copyWith(
          status: DownloadTaskStatus.cancelled,
          clearProgress: true,
          clearError: true,
        );
      }
    }
    return updated;
  }

  void _cancelAllNetworkTransfers({required String reason}) {
    _queuedIds.clear();
    final tokens = _activeCancelTokens.values.toList(growable: false);
    _activeCancelTokens.clear();
    for (final token in tokens) {
      if (!token.isCancelled) {
        token.cancel(reason);
      }
    }
  }

  /// Loads persisted offline tracks and total byte usage from local storage,
  /// optionally cleaning orphaned `.part` staging files on startup/refresh.
  Future<void> loadOfflineLibrary({
    bool forceRefresh = false,
    bool cleanupStaging = false,
  }) {
    final existing = _inFlightLoad;
    if (existing != null) {
      return existing;
    }
    if (!forceRefresh &&
        (state.status == DownloadsLibraryStatus.loaded ||
            state.status == DownloadsLibraryStatus.empty)) {
      return Future<void>.value();
    }

    final loadToken = Object();
    _inFlightLoadToken = loadToken;

    Future<void> runLoad() async {
      final epoch = _epoch;
      final hasTracks = state.offlineTracks.isNotEmpty;
      if (!hasTracks && state.status == DownloadsLibraryStatus.initial) {
        _safeEmit(
          state.copyWith(
            status: DownloadsLibraryStatus.loading,
            clearError: true,
          ),
        );
      } else {
        _safeEmit(state.copyWith(isRefreshing: true, clearError: true));
      }

      try {
        if (cleanupStaging) {
          await _coordinator.cleanupOrphanedStagingFiles();
        }
        final tracks = await _coordinator.listOfflineTracks();
        final totalBytes = await _coordinator.computeTotalSizeBytes();
        if (isClosed || epoch != _epoch) {
          return;
        }
        _safeEmit(
          state.copyWith(
            status: tracks.isEmpty
                ? DownloadsLibraryStatus.empty
                : DownloadsLibraryStatus.loaded,
            offlineTracks: tracks,
            totalSizeBytes: totalBytes,
            isRefreshing: false,
            clearError: true,
          ),
        );
      } catch (error, stackTrace) {
        if (isClosed || epoch != _epoch) {
          return;
        }
        final failure = AppFailureMapper.mapError(error, stackTrace);
        _safeEmit(
          state.copyWith(
            status: state.offlineTracks.isEmpty
                ? DownloadsLibraryStatus.error
                : DownloadsLibraryStatus.loaded,
            isRefreshing: false,
            error: failure,
          ),
        );
      } finally {
        if (identical(_inFlightLoadToken, loadToken)) {
          _inFlightLoadToken = null;
          _inFlightLoad = null;
        }
      }
    }

    final future = runLoad();
    if (identical(_inFlightLoadToken, loadToken)) {
      _inFlightLoad = future;
    }
    return future;
  }

  /// Resolves backend download permissions and available/recommended qualities
  /// before queuing a transfer (used by the quality picker dialog).
  Future<DownloadResolveResponse> resolveDownloadOptions(
    String idOrProviderId, {
    PlaybackQuality? quality,
  }) async {
    final providerId = CatalogItemHelpers.extractProviderId(idOrProviderId);
    final resolvedQuality = quality ?? await _resolvePreferredQuality();
    return _coordinator.resolveDownloadOptions(
      providerId,
      quality: resolvedQuality,
    );
  }

  /// Enqueues [song] for device download, avoiding duplicates and honoring
  /// [_maxConcurrentDownloads].
  Future<void> enqueueDownload(
    NormalizedSong song, {
    PlaybackQuality? quality,
  }) async {
    final providerId = song.effectiveProviderId;
    if (providerId.isEmpty) {
      _safeEmit(
        state.copyWith(
          mutationError: const ValidationFailure(
            message: 'Track provider_id is missing for download.',
            code: 'VALIDATION_ERROR',
            statusCode: 400,
          ),
        ),
      );
      return;
    }

    if (!_offlineStorage.isSupported) {
      _safeEmit(
        state.copyWith(
          mutationError: const ConfigurationFailure(
            message: 'Offline downloads are not supported on this platform.',
            code: 'OFFLINE_STORAGE_UNSUPPORTED',
          ),
        ),
      );
      return;
    }

    final existingTask = state.tasks[providerId];
    if (existingTask != null && existingTask.isActive) {
      return;
    }

    if (state.isTrackDownloaded(providerId) ||
        await _offlineStorage.hasAudio(providerId)) {
      await loadOfflineLibrary(forceRefresh: true);
      return;
    }

    final preferredQuality = quality ?? await _resolvePreferredQuality();
    if (isClosed) {
      return;
    }

    final nextTasks = Map<String, DownloadTask>.from(state.tasks);
    nextTasks[providerId] = DownloadTask(
      providerId: providerId,
      song: song,
      status: DownloadTaskStatus.queued,
      selectedQuality: preferredQuality,
      ownerUserId: _activeUserId,
      queuedAt: _clock().toUtc(),
    );
    if (!_queuedIds.contains(providerId)) {
      _queuedIds.add(providerId);
    }

    _safeEmit(state.copyWith(tasks: nextTasks, clearMutationError: true));
    _pumpQueue();
  }

  /// Cancels an active or queued download cleanly, cleaning up `.part` files.
  void cancelDownload(String idOrProviderId) {
    final providerId = CatalogItemHelpers.extractProviderId(idOrProviderId);
    if (providerId.isEmpty) {
      return;
    }

    final existingTask = state.tasks[providerId];
    if (existingTask == null || !existingTask.isActive) {
      return;
    }

    _queuedIds.remove(providerId);
    final cancelToken = _activeCancelTokens.remove(providerId);
    if (cancelToken != null && !cancelToken.isCancelled) {
      cancelToken.cancel('Cancelled by user.');
    }

    final nextTasks = Map<String, DownloadTask>.from(state.tasks);
    nextTasks[providerId] = existingTask.copyWith(
      status: DownloadTaskStatus.cancelled,
      clearProgress: true,
      clearError: true,
    );
    _safeEmit(state.copyWith(tasks: nextTasks, clearMutationError: true));
    _pumpQueue();
  }

  /// Re-queues a failed or cancelled download task.
  Future<void> retryDownload(
    String idOrProviderId, {
    PlaybackQuality? quality,
  }) async {
    final providerId = CatalogItemHelpers.extractProviderId(idOrProviderId);
    if (providerId.isEmpty) {
      return;
    }
    final existingTask = state.tasks[providerId];
    if (existingTask == null || existingTask.isActive) {
      return;
    }

    if (await _offlineStorage.hasAudio(providerId)) {
      final nextTasks = Map<String, DownloadTask>.from(state.tasks);
      nextTasks.remove(providerId);
      _safeEmit(state.copyWith(tasks: nextTasks));
      await loadOfflineLibrary(forceRefresh: true);
      return;
    }

    final nextTasks = Map<String, DownloadTask>.from(state.tasks);
    nextTasks[providerId] = existingTask.copyWith(
      status: DownloadTaskStatus.queued,
      selectedQuality: quality ?? existingTask.selectedQuality,
      ownerUserId: _activeUserId ?? existingTask.ownerUserId,
      queuedAt: _clock().toUtc(),
      clearProgress: true,
      clearError: true,
      clearCompletedRecord: true,
    );
    if (!_queuedIds.contains(providerId)) {
      _queuedIds.add(providerId);
    }
    _safeEmit(state.copyWith(tasks: nextTasks, clearMutationError: true));
    _pumpQueue();
  }

  /// Removes a completed, failed, or cancelled transfer row from the queue view.
  void dismissTask(String idOrProviderId) {
    final providerId = CatalogItemHelpers.extractProviderId(idOrProviderId);
    final existingTask = state.tasks[providerId];
    if (existingTask == null || existingTask.isActive) {
      return;
    }
    final nextTasks = Map<String, DownloadTask>.from(state.tasks)
      ..remove(providerId);
    _safeEmit(state.copyWith(tasks: nextTasks));
  }

  void _pumpQueue() {
    while (_activeCancelTokens.length < _maxConcurrentDownloads &&
        _queuedIds.isNotEmpty) {
      final nextId = _queuedIds.removeAt(0);
      final task = state.tasks[nextId];
      if (task == null || !task.isQueued) {
        continue;
      }
      unawaited(_executeTask(nextId));
    }
  }

  Future<void> _executeTask(String providerId) async {
    final task = state.tasks[providerId];
    if (task == null || isClosed) {
      return;
    }

    final epoch = _epoch;
    final cancelToken = CancelToken();
    _activeCancelTokens[providerId] = cancelToken;

    final startTasks = Map<String, DownloadTask>.from(state.tasks);
    startTasks[providerId] = task.copyWith(
      status: DownloadTaskStatus.downloading,
      clearProgress: true,
      clearError: true,
    );
    _safeEmit(state.copyWith(tasks: startTasks));

    try {
      final record = await _coordinator.downloadTrack(
        providerId: providerId,
        quality: task.selectedQuality,
        fallbackSong: task.song,
        ownerUserId: task.ownerUserId ?? _activeUserId,
        cancelToken: cancelToken,
        onProgress: (progress) {
          if (isClosed || epoch != _epoch || cancelToken.isCancelled) {
            return;
          }
          final currentTask = state.tasks[providerId];
          if (currentTask == null || !currentTask.isDownloading) {
            return;
          }
          final progressTasks = Map<String, DownloadTask>.from(state.tasks);
          progressTasks[providerId] = currentTask.copyWith(
            progress: progress,
            clearProgress: progress == null,
          );
          _safeEmit(state.copyWith(tasks: progressTasks));
        },
      );

      _activeCancelTokens.remove(providerId);
      if (isClosed || epoch != _epoch || cancelToken.isCancelled) {
        _pumpQueue();
        return;
      }

      var savedRecord = record;
      PublicMediaExportResult? autoExportResult;
      String? autoExportMessage;
      String? autoExportWarning;
      DownloadDestination? updatedDestination;

      final exporter = _publicMediaExporter;
      if (exporter != null && exporter.isSupported) {
        final destination = state.downloadDestination;
        try {
          final exportOutcome = await exporter.exportTrackToDestination(
            record,
            destination: destination,
          );
          autoExportResult = exportOutcome;
          savedRecord =
              await _offlineStorage.getTrack(providerId) ?? savedRecord;
          final folderLabel = exportOutcome.audioRelativePath.trim().isNotEmpty
              ? exportOutcome.audioRelativePath.trim()
              : destination.displayPath;
          if (exportOutcome.alreadyExported) {
            autoExportMessage =
                exportOutcome.lyricsExported &&
                    exportOutcome.lyricsFilename != null
                ? 'Already saved in $folderLabel: ${exportOutcome.audioFilename} + ${exportOutcome.lyricsFilename}'
                : 'Already saved in $folderLabel: ${exportOutcome.audioFilename}';
          } else if (exportOutcome.lyricsExported &&
              exportOutcome.lyricsFilename != null) {
            autoExportMessage =
                'Saved ${exportOutcome.audioFilename} and ${exportOutcome.lyricsFilename} to $folderLabel';
          } else {
            autoExportMessage =
                'Saved ${exportOutcome.audioFilename} to $folderLabel';
          }
          if (exportOutcome.lyricsWarning != null &&
              exportOutcome.lyricsWarning!.trim().isNotEmpty) {
            autoExportWarning = exportOutcome.lyricsWarning!.trim();
          }
          if (destination.isCustomSaf && !destination.isAccessValid) {
            updatedDestination = destination.copyWith(
              isAccessValid: true,
              clearStatusMessage: true,
            );
          }
        } catch (exportError, exportStack) {
          final exportFailure = AppFailureMapper.mapError(
            exportError,
            exportStack,
          );
          final accessLost =
              exportFailure.code == 'DESTINATION_INACCESSIBLE' ||
              exportFailure.code == 'EXPORT_PERMISSION_DENIED' ||
              exportFailure.code == 'DESTINATION_INVALID';
          if (destination.isCustomSaf && accessLost) {
            final reason =
                'Folder access lost for ${destination.displayPath}. Please choose a folder again in Settings.';
            updatedDestination = destination.copyWith(
              isAccessValid: false,
              statusMessage: reason,
            );
            autoExportWarning =
                'Saved in Offline Library, but could not write to ${destination.displayPath}. Please choose a folder again in Settings.';
          } else {
            autoExportWarning =
                'Saved in Offline Library, but could not copy to ${destination.displayPath}: ${exportFailure.message}';
          }
        }
      }

      if (isClosed || epoch != _epoch || cancelToken.isCancelled) {
        _pumpQueue();
        return;
      }

      final tracks = await _coordinator.listOfflineTracks();
      final totalBytes = await _coordinator.computeTotalSizeBytes();
      if (isClosed || epoch != _epoch) {
        _pumpQueue();
        return;
      }

      final completedTasks = Map<String, DownloadTask>.from(state.tasks);
      final latestTask = completedTasks[providerId] ?? task;
      completedTasks[providerId] = latestTask.copyWith(
        status: DownloadTaskStatus.completed,
        progress: 1.0,
        completedRecord: savedRecord,
        exportResult: autoExportResult,
        exportWarning: autoExportWarning,
        clearExportWarning: autoExportWarning == null,
        clearError: true,
      );

      _safeEmit(
        state.copyWith(
          status: tracks.isEmpty
              ? DownloadsLibraryStatus.empty
              : DownloadsLibraryStatus.loaded,
          offlineTracks: tracks,
          totalSizeBytes: totalBytes,
          tasks: completedTasks,
          downloadDestination: updatedDestination,
          lastExportMessage: autoExportMessage,
          clearLastExportMessage: autoExportMessage == null,
          lastExportWarning: autoExportWarning,
          clearLastExportWarning: autoExportWarning == null,
          clearError: true,
          clearMutationError: true,
        ),
      );
    } catch (error, stackTrace) {
      _activeCancelTokens.remove(providerId);
      if (isClosed || epoch != _epoch) {
        _pumpQueue();
        return;
      }

      final failure = AppFailureMapper.mapError(error, stackTrace);
      final wasCancelled =
          cancelToken.isCancelled || failure.code == 'REQUEST_CANCELLED';

      final updatedTasks = Map<String, DownloadTask>.from(state.tasks);
      final latestTask = updatedTasks[providerId] ?? task;
      updatedTasks[providerId] = latestTask.copyWith(
        status: wasCancelled
            ? DownloadTaskStatus.cancelled
            : DownloadTaskStatus.failed,
        clearProgress: true,
        error: wasCancelled ? null : failure,
        clearError: wasCancelled,
      );

      _safeEmit(
        state.copyWith(
          tasks: updatedTasks,
          mutationError: wasCancelled ? null : failure,
          clearMutationError: wasCancelled,
        ),
      );
    } finally {
      _pumpQueue();
    }
  }

  /// Renames the local offline track metadata title without creating or
  /// mutating any server DownloadRecord.
  Future<bool> renameOfflineTrack(
    String idOrProviderId,
    String newTitle,
  ) async {
    final providerId = CatalogItemHelpers.extractProviderId(idOrProviderId);
    final trimmed = newTitle.trim();
    if (providerId.isEmpty || trimmed.isEmpty) {
      _safeEmit(
        state.copyWith(
          mutationError: const ValidationFailure(
            message: 'Track title must not be empty.',
            code: 'VALIDATION_ERROR',
            statusCode: 400,
          ),
        ),
      );
      return false;
    }

    if (state.pendingStorageIds.contains(providerId)) {
      return false;
    }

    _safeEmit(
      state.copyWith(
        pendingStorageIds: <String>{...state.pendingStorageIds, providerId},
        clearMutationError: true,
      ),
    );

    try {
      await _coordinator.renameOfflineTrack(providerId, trimmed);
      final tracks = await _coordinator.listOfflineTracks();
      final totalBytes = await _coordinator.computeTotalSizeBytes();
      if (isClosed) {
        return false;
      }
      final nextPending = Set<String>.from(state.pendingStorageIds)
        ..remove(providerId);
      _safeEmit(
        state.copyWith(
          status: tracks.isEmpty
              ? DownloadsLibraryStatus.empty
              : DownloadsLibraryStatus.loaded,
          offlineTracks: tracks,
          totalSizeBytes: totalBytes,
          pendingStorageIds: nextPending,
          clearMutationError: true,
        ),
      );
      return true;
    } catch (error, stackTrace) {
      if (isClosed) {
        return false;
      }
      final nextPending = Set<String>.from(state.pendingStorageIds)
        ..remove(providerId);
      _safeEmit(
        state.copyWith(
          pendingStorageIds: nextPending,
          mutationError: AppFailureMapper.mapError(error, stackTrace),
        ),
      );
      return false;
    }
  }

  /// Deletes the local audio file, lyrics sidecar, and metadata for [idOrProviderId].
  Future<bool> deleteOfflineTrack(String idOrProviderId) async {
    final providerId = CatalogItemHelpers.extractProviderId(idOrProviderId);
    if (providerId.isEmpty || state.pendingStorageIds.contains(providerId)) {
      return false;
    }

    _safeEmit(
      state.copyWith(
        pendingStorageIds: <String>{...state.pendingStorageIds, providerId},
        clearMutationError: true,
      ),
    );

    try {
      await _coordinator.deleteOfflineTrack(providerId);
      final tracks = await _coordinator.listOfflineTracks();
      final totalBytes = await _coordinator.computeTotalSizeBytes();
      if (isClosed) {
        return false;
      }
      final nextPending = Set<String>.from(state.pendingStorageIds)
        ..remove(providerId);
      final nextTasks = Map<String, DownloadTask>.from(state.tasks);
      final existingTask = nextTasks[providerId];
      if (existingTask != null && !existingTask.isActive) {
        nextTasks.remove(providerId);
      }

      _safeEmit(
        state.copyWith(
          status: tracks.isEmpty
              ? DownloadsLibraryStatus.empty
              : DownloadsLibraryStatus.loaded,
          offlineTracks: tracks,
          totalSizeBytes: totalBytes,
          tasks: nextTasks,
          pendingStorageIds: nextPending,
          clearMutationError: true,
        ),
      );
      return true;
    } catch (error, stackTrace) {
      if (isClosed) {
        return false;
      }
      final nextPending = Set<String>.from(state.pendingStorageIds)
        ..remove(providerId);
      _safeEmit(
        state.copyWith(
          pendingStorageIds: nextPending,
          mutationError: AppFailureMapper.mapError(error, stackTrace),
        ),
      );
      return false;
    }
  }

  /// Exports an app-private offline track (and matching `.lrc` sidecar when
  /// available) into public `Music/Boycott Sub/` storage on Android without
  /// altering or deleting the private offline copy.
  Future<PublicMediaExportResult?> exportOfflineTrack(
    OfflineTrackRecord record,
  ) async {
    final exporter = _publicMediaExporter;
    if (exporter == null || !exporter.isSupported) {
      _safeEmit(
        state.copyWith(
          mutationError: const ConfigurationFailure(
            message: 'Public Music export is only supported on Android.',
            code: 'PUBLIC_EXPORT_UNSUPPORTED',
          ),
        ),
      );
      return null;
    }

    final providerId = CatalogItemHelpers.extractProviderId(record.providerId);
    if (providerId.isEmpty || state.exportingIds.contains(providerId)) {
      return null;
    }

    _safeEmit(
      state.copyWith(
        exportingIds: <String>{...state.exportingIds, providerId},
        clearMutationError: true,
      ),
    );

    try {
      final result = await exporter.exportTrack(record);
      final tracks = await _coordinator.listOfflineTracks();
      if (isClosed) {
        return result;
      }
      final nextExporting = Set<String>.from(state.exportingIds)
        ..remove(providerId);
      _safeEmit(
        state.copyWith(
          offlineTracks: tracks,
          exportingIds: nextExporting,
          clearMutationError: true,
        ),
      );
      return result;
    } catch (error, stackTrace) {
      if (isClosed) {
        return null;
      }
      final nextExporting = Set<String>.from(state.exportingIds)
        ..remove(providerId);
      _safeEmit(
        state.copyWith(
          exportingIds: nextExporting,
          mutationError: AppFailureMapper.mapError(error, stackTrace),
        ),
      );
      return null;
    }
  }

  /// Exports an app-private offline track (and matching `.lrc` sidecar when
  /// available) into a user-selected Android SAF directory.
  Future<PublicMediaExportResult?> exportOfflineTrackToUserFolder(
    OfflineTrackRecord record,
  ) async {
    return _runCustomExport(
      record,
      action: (exporter) => exporter.exportTrackToUserFolder(record),
      unsupportedMessage:
          'Choosing an export folder is only supported on Android.',
    );
  }

  /// Exports only the matching `.lrc` lyrics sidecar for [record] into a
  /// user-selected Android SAF directory. Never creates fake or empty files.
  Future<PublicMediaExportResult?> exportOfflineLyricsToUserFolder(
    OfflineTrackRecord record,
  ) async {
    return _runCustomExport(
      record,
      action: (exporter) => exporter.exportLyricsToUserFolder(record),
      unsupportedMessage:
          'Exporting lyrics to a folder is only supported on Android.',
    );
  }

  Future<PublicMediaExportResult?> _runCustomExport(
    OfflineTrackRecord record, {
    required Future<PublicMediaExportResult> Function(
      PublicMediaExporter exporter,
    )
    action,
    required String unsupportedMessage,
  }) async {
    final exporter = _publicMediaExporter;
    if (exporter == null || !exporter.supportsCustomDestinationPicker) {
      _safeEmit(
        state.copyWith(
          mutationError: ConfigurationFailure(
            message: unsupportedMessage,
            code: 'PUBLIC_EXPORT_UNSUPPORTED',
          ),
        ),
      );
      return null;
    }

    final providerId = CatalogItemHelpers.extractProviderId(record.providerId);
    if (providerId.isEmpty || state.exportingIds.contains(providerId)) {
      return null;
    }

    _safeEmit(
      state.copyWith(
        exportingIds: <String>{...state.exportingIds, providerId},
        clearMutationError: true,
      ),
    );

    try {
      final result = await action(exporter);
      if (isClosed) {
        return result;
      }
      final nextExporting = Set<String>.from(state.exportingIds)
        ..remove(providerId);
      _safeEmit(
        state.copyWith(exportingIds: nextExporting, clearMutationError: true),
      );
      return result;
    } catch (error, stackTrace) {
      if (isClosed) {
        return null;
      }
      final nextExporting = Set<String>.from(state.exportingIds)
        ..remove(providerId);
      _safeEmit(
        state.copyWith(
          exportingIds: nextExporting,
          mutationError: AppFailureMapper.mapError(error, stackTrace),
        ),
      );
      return null;
    }
  }

  /// Exports all saved offline tracks sequentially into `Music/Boycott Sub/`.
  Future<({int exported, int skipped, int failed})>
  exportAllOfflineTracks() async {
    var exported = 0;
    var skipped = 0;
    var failed = 0;
    final snapshot = List<OfflineTrackRecord>.from(state.offlineTracks);
    for (final record in snapshot) {
      final result = await exportOfflineTrack(record);
      if (result == null) {
        failed++;
      } else if (result.alreadyExported) {
        skipped++;
      } else {
        exported++;
      }
    }
    return (exported: exported, skipped: skipped, failed: failed);
  }

  /// Dispatches offline track playback through [PlayerBloc], populating the
  /// offline queue context.
  void playTrack(
    OfflineTrackRecord record, {
    List<OfflineTrackRecord>? tracks,
    int? index,
  }) {
    final bloc = _playerBloc;
    if (bloc == null) {
      return;
    }
    final sourceList = tracks ?? state.offlineTracks;
    final queue = sourceList
        .map(
          (item) =>
              QueueItem.fromOfflineRecord(item, sourceContext: 'downloads'),
        )
        .toList(growable: false);

    var resolvedIndex = index ?? -1;
    if (resolvedIndex < 0 || resolvedIndex >= queue.length) {
      resolvedIndex = sourceList.indexWhere(
        (item) => item.providerId == record.providerId,
      );
    }

    final targetItem = resolvedIndex >= 0
        ? queue[resolvedIndex]
        : QueueItem.fromOfflineRecord(record, sourceContext: 'downloads');

    bloc.add(
      PlayTrackRequested(
        track: targetItem,
        queue: queue.isEmpty ? <QueueItem>[targetItem] : queue,
        initialIndex: resolvedIndex >= 0 ? resolvedIndex : 0,
        sourceContext: 'downloads',
      ),
    );
  }

  /// Starts playing all locally downloaded tracks in order via [PlayerBloc].
  void playAll({List<OfflineTrackRecord>? tracks}) {
    final bloc = _playerBloc;
    final list = tracks ?? state.offlineTracks;
    if (bloc == null || list.isEmpty) {
      return;
    }
    final queue = list
        .map(
          (item) =>
              QueueItem.fromOfflineRecord(item, sourceContext: 'downloads'),
        )
        .toList(growable: false);
    bloc.add(
      SetQueueRequested(
        queue: queue,
        initialIndex: 0,
        autoPlay: true,
        sourceContext: 'downloads',
      ),
    );
  }

  /// Appends (or plays next) a locally stored track into [PlayerBloc].
  void addToQueue(OfflineTrackRecord record, {bool playNext = false}) {
    final bloc = _playerBloc;
    if (bloc == null) {
      return;
    }
    bloc.add(
      AddToQueueRequested(
        QueueItem.fromOfflineRecord(record, sourceContext: 'downloads'),
        playNext: playNext,
      ),
    );
  }

  Future<PlaybackQuality?> _resolvePreferredQuality() async {
    final accountRepo = _accountRepository;
    if (accountRepo == null || _authCubit?.state is AuthUnauthenticated) {
      return null;
    }
    try {
      final prefs = await accountRepo.getPreferences();
      return prefs.settingsData?.downloadQuality ?? prefs.playbackQuality;
    } catch (_) {
      return null;
    }
  }

  /// Validates whether the currently persisted custom SAF folder still has
  /// writable permission. Marks `isAccessValid = false` gracefully if revoked.
  Future<void> validateDownloadDestination() async {
    final destination = state.downloadDestination;
    final exporter = _publicMediaExporter;
    if (!destination.isCustomSaf || exporter == null || !exporter.isSupported) {
      return;
    }
    final valid = await exporter.hasPersistedFolderAccess(destination.treeUri!);
    if (isClosed) {
      return;
    }
    if (state.downloadDestination.treeUri != destination.treeUri) {
      return;
    }
    if (!valid) {
      _safeEmit(
        state.copyWith(
          downloadDestination: destination.copyWith(
            isAccessValid: false,
            statusMessage:
                'Folder access was revoked or is unavailable. Please select a folder again.',
          ),
        ),
      );
    } else if (!destination.isAccessValid ||
        destination.statusMessage != null) {
      _safeEmit(
        state.copyWith(
          downloadDestination: destination.copyWith(
            isAccessValid: true,
            clearStatusMessage: true,
          ),
        ),
      );
    }
  }

  /// Opens the Android SAF folder picker and persists the selected folder URI
  /// across app restarts. Returns `null` if cancelled or unsupported.
  Future<DownloadDestination?> selectDownloadFolder() async {
    final exporter = _publicMediaExporter;
    if (exporter == null || !exporter.supportsCustomDestinationPicker) {
      _safeEmit(
        state.copyWith(
          mutationError: const ConfigurationFailure(
            message: 'Choosing a download folder is only supported on Android.',
            code: 'PUBLIC_EXPORT_UNSUPPORTED',
          ),
        ),
      );
      return null;
    }
    if (state.isPickingDestination) {
      return null;
    }
    _safeEmit(
      state.copyWith(isPickingDestination: true, clearMutationError: true),
    );
    try {
      final selected = await exporter.pickDownloadFolder();
      if (isClosed) {
        return selected;
      }
      if (selected == null) {
        _safeEmit(state.copyWith(isPickingDestination: false));
        return null;
      }
      await DownloadDestinationStore.save(_preferencesStorage, selected);
      if (isClosed) {
        return selected;
      }
      _safeEmit(
        state.copyWith(
          downloadDestination: selected,
          isPickingDestination: false,
          clearMutationError: true,
        ),
      );
      return selected;
    } catch (error, stackTrace) {
      if (isClosed) {
        return null;
      }
      _safeEmit(
        state.copyWith(
          isPickingDestination: false,
          mutationError: AppFailureMapper.mapError(error, stackTrace),
        ),
      );
      return null;
    }
  }

  /// Resets the Download Song Path back to `Music/Boycott Sub` (default).
  Future<void> resetDownloadDestinationToDefault() async {
    await DownloadDestinationStore.resetToDefault(_preferencesStorage);
    if (isClosed) {
      return;
    }
    _safeEmit(
      state.copyWith(
        downloadDestination: DownloadDestination.defaultDestination,
        clearMutationError: true,
      ),
    );
  }

  void clearLastExportFeedback() {
    if (state.lastExportMessage != null || state.lastExportWarning != null) {
      _safeEmit(
        state.copyWith(
          clearLastExportMessage: true,
          clearLastExportWarning: true,
        ),
      );
    }
  }

  void clearMutationError() {
    if (state.mutationError != null) {
      _safeEmit(state.copyWith(clearMutationError: true));
    }
  }

  void _safeEmit(DownloadsState nextState) {
    if (!isClosed) {
      emit(nextState);
    }
  }

  @override
  Future<void> close() async {
    _epoch++;
    await _authSubscription?.cancel();
    _authSubscription = null;
    _cancelAllNetworkTransfers(reason: 'DownloadsCubit closed');
    return super.close();
  }
}
