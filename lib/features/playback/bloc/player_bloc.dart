import 'dart:async';
import 'dart:math';

import 'package:boycott_subscription/core/constants/api_constants.dart';
import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/features/account/models/user_preferences.dart';
import 'package:boycott_subscription/features/lyrics/cubit/lyrics_cubit.dart';
import 'package:boycott_subscription/features/playback/bloc/player_event.dart';
import 'package:boycott_subscription/features/playback/bloc/player_state.dart';
import 'package:boycott_subscription/features/playback/models/queue_item.dart';
import 'package:boycott_subscription/features/playback/services/audio_playback_driver.dart';
import 'package:boycott_subscription/features/playback/services/audio_session_coordinator.dart';
import 'package:boycott_subscription/features/playback/services/boycott_audio_handler.dart';
import 'package:boycott_subscription/features/playback/services/playback_media_bridge.dart';
import 'package:boycott_subscription/features/playback/services/playback_queue_storage.dart';
import 'package:boycott_subscription/features/playback/services/playback_source_resolver.dart';
import 'package:boycott_subscription/features/playback/services/playback_telemetry_service.dart';
import 'package:dio/dio.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

// Internal events translating driver stream callbacks into serialized Bloc updates.
final class _DriverSnapshotReceived extends PlayerEvent {
  const _DriverSnapshotReceived(this.snapshot);
  final DriverPlaybackSnapshot snapshot;
}

final class _DriverPositionReceived extends PlayerEvent {
  const _DriverPositionReceived(this.position);
  final Duration position;
}

final class _DriverDurationReceived extends PlayerEvent {
  const _DriverDurationReceived(this.duration);
  final Duration? duration;
}

final class _DriverBufferedPositionReceived extends PlayerEvent {
  const _DriverBufferedPositionReceived(this.bufferedPosition);
  final Duration bufferedPosition;
}

final class _DriverErrorReceived extends PlayerEvent {
  const _DriverErrorReceived(this.error);
  final DriverPlaybackError error;
}

final class _AudioInterruptionPauseRequested extends PlayerEvent {
  const _AudioInterruptionPauseRequested();
}

final class _AudioInterruptionResumeRequested extends PlayerEvent {
  const _AudioInterruptionResumeRequested();
}

final class _AudioDuckVolumeRequested extends PlayerEvent {
  const _AudioDuckVolumeRequested(this.targetVolume);
  final double targetVolume;
}

/// Centralized cross-platform playback engine state manager.
///
/// Coordinates queue mutations, local-first + signed `?st=` source resolution,
/// HTTP 401 stream ticket recovery preserving playback position, telemetry
/// reporting, optional lyrics synchronization, and queue restoration.
class PlayerBloc extends Bloc<PlayerEvent, PlayerState> {
  PlayerBloc({
    required BoycottAudioHandler audioHandler,
    required PlaybackSourceResolver sourceResolver,
    required PlaybackTelemetryService telemetryService,
    PlaybackQueueStorage? queueStorage,
    LyricsCubit? lyricsCubit,
    PlaybackMediaBridge? mediaBridge,
    AudioSessionCoordinator? audioSessionCoordinator,
    this.maxTicketRefreshAttempts = 1,
    Duration proactiveTicketRefreshMargin = const Duration(seconds: 30),
    PlaybackQuality initialQuality = PlaybackQuality.auto,
    double initialVolume = 1.0,
    bool initialPreloadNextTrack = false,
    Random? random,
    DateTime Function()? clock,
  }) : _audioHandler = audioHandler,
       _sourceResolver = sourceResolver,
       _telemetryService = telemetryService,
       _queueStorage = queueStorage,
       _lyricsCubit = lyricsCubit,
       _mediaBridge = mediaBridge ?? const NoOpPlaybackMediaBridge(),
       _audioSessionCoordinator = audioSessionCoordinator,
       _proactiveTicketRefreshMargin = proactiveTicketRefreshMargin,
       _preloadNextTrackEnabled = initialPreloadNextTrack,
       _random = random ?? Random(),
       _clock = clock ?? DateTime.now,
       super(
         PlayerState.initial(
           preferredQuality: initialQuality,
           defaultVolume: initialVolume,
         ),
       ) {
    on<PlayTrackRequested>(_onPlayTrackRequested);
    on<SetQueueRequested>(_onSetQueueRequested);
    on<PlayItemAtIndexRequested>(_onPlayItemAtIndexRequested);
    on<AddToQueueRequested>(_onAddToQueueRequested);
    on<AppendSmartQueueTracksRequested>(_onAppendSmartQueueTracksRequested);
    on<RemoveFromQueueRequested>(_onRemoveFromQueueRequested);
    on<ReorderQueueRequested>(_onReorderQueueRequested);
    on<ClearQueueRequested>(_onClearQueueRequested);
    on<PlayRequested>(_onPlayRequested);
    on<PauseRequested>(_onPauseRequested);
    on<TogglePlayPauseRequested>(_onTogglePlayPauseRequested);
    on<StopRequested>(_onStopRequested);
    on<SeekRequested>(_onSeekRequested);
    on<NextTrackRequested>(_onNextTrackRequested);
    on<PreviousTrackRequested>(_onPreviousTrackRequested);
    on<ShuffleToggled>(_onShuffleToggled);
    on<RepeatModeCycled>(_onRepeatModeCycled);
    on<VolumeChanged>(_onVolumeChanged);
    on<QualityChanged>(_onQualityChanged);
    on<PreloadNextTrackChanged>(_onPreloadNextTrackChanged);
    on<SkipSilenceChanged>(_onSkipSilenceChanged);
    on<EqualizerChanged>(_onEqualizerChanged);
    on<RestoreSavedQueueRequested>(_onRestoreSavedQueueRequested);
    on<_DriverSnapshotReceived>(_onDriverSnapshotReceived);
    on<_DriverPositionReceived>(_onDriverPositionReceived);
    on<_DriverDurationReceived>(_onDriverDurationReceived);
    on<_DriverBufferedPositionReceived>(_onDriverBufferedPositionReceived);
    on<_DriverErrorReceived>(_onDriverErrorReceived);
    on<_AudioInterruptionPauseRequested>(_onAudioInterruptionPauseRequested);
    on<_AudioInterruptionResumeRequested>(_onAudioInterruptionResumeRequested);
    on<_AudioDuckVolumeRequested>(_onAudioDuckVolumeRequested);

    _bindDriverStreams();
    _bindMediaBridge();
    _bindAudioSession();
  }

  final BoycottAudioHandler _audioHandler;
  final PlaybackSourceResolver _sourceResolver;
  final PlaybackTelemetryService _telemetryService;
  final PlaybackQueueStorage? _queueStorage;
  final LyricsCubit? _lyricsCubit;
  final PlaybackMediaBridge _mediaBridge;
  final AudioSessionCoordinator? _audioSessionCoordinator;
  final int maxTicketRefreshAttempts;
  final Duration _proactiveTicketRefreshMargin;
  final Random _random;
  final DateTime Function() _clock;

  final List<StreamSubscription<dynamic>> _subscriptions =
      <StreamSubscription<dynamic>>[];

  int _loadEpoch = 0;
  CancelToken? _resolveCancelToken;
  CancelToken? _preloadCancelToken;
  String? _preloadedProviderId;
  bool _preloadNextTrackEnabled;
  String? _resolvingProviderId;
  int _consecutive401RecoveryCount = 0;
  bool _isRecoveringTicket = false;
  Duration? _recoveryAnchorPosition;
  bool _handledCompletionForCurrentLoad = false;
  bool _lastDriverPlaying = false;
  bool _pauseRequestedDuringLoad = false;
  DateTime? _lastQueuePersistAt;

  bool get preloadNextTrackEnabled => _preloadNextTrackEnabled;

  void _bindMediaBridge() {
    _mediaBridge.bindCallbacks(
      PlaybackMediaCallbacks(
        onPlay: () {
          if (!isClosed) add(const PlayRequested());
        },
        onPause: () {
          if (!isClosed) add(const PauseRequested());
        },
        onStop: () {
          if (!isClosed) add(const StopRequested());
        },
        onSeek: (position) {
          if (!isClosed) add(SeekRequested(position));
        },
        onSkipToNext: () {
          if (!isClosed) add(const NextTrackRequested());
        },
        onSkipToPrevious: () {
          if (!isClosed) add(const PreviousTrackRequested());
        },
      ),
    );
    _mediaBridge.syncState(state);
  }

  void _bindAudioSession() {
    final coordinator = _audioSessionCoordinator;
    if (coordinator == null) return;
    unawaited(
      coordinator.initialize(
        isPlaybackActive: () =>
            state.isPlaying ||
            state.status == PlaybackStatus.loading ||
            state.status == PlaybackStatus.buffering ||
            state.isResolvingSource ||
            _audioHandler.playing,
        getCurrentVolume: () => state.volume,
        onPauseRequested: () {
          if (!isClosed) add(const _AudioInterruptionPauseRequested());
        },
        onResumeRequested: () {
          if (!isClosed) add(const _AudioInterruptionResumeRequested());
        },
        onDuckVolumeChanged: (targetVolume) {
          if (!isClosed) add(_AudioDuckVolumeRequested(targetVolume));
        },
      ),
    );
  }

  @override
  void onChange(Change<PlayerState> change) {
    super.onChange(change);
    _mediaBridge.syncState(change.nextState);
  }

  void _bindDriverStreams() {
    _subscriptions.add(
      _audioHandler.playbackSnapshotStream.listen((snapshot) {
        if (!isClosed) add(_DriverSnapshotReceived(snapshot));
      }),
    );
    _subscriptions.add(
      _audioHandler.positionStream.listen((position) {
        if (!isClosed) add(_DriverPositionReceived(position));
      }),
    );
    _subscriptions.add(
      _audioHandler.durationStream.listen((duration) {
        if (!isClosed) add(_DriverDurationReceived(duration));
      }),
    );
    _subscriptions.add(
      _audioHandler.bufferedPositionStream.listen((buffered) {
        if (!isClosed) add(_DriverBufferedPositionReceived(buffered));
      }),
    );
    _subscriptions.add(
      _audioHandler.errorStream.listen((error) {
        if (!isClosed) add(_DriverErrorReceived(error));
      }),
    );
  }

  Future<void> _onPlayTrackRequested(
    PlayTrackRequested event,
    Emitter<PlayerState> emit,
  ) async {
    final targetItem = event.sourceContext != null
        ? event.track.copyWith(sourceContext: event.sourceContext)
        : event.track;

    if (event.queue != null) {
      final suppliedQueue = _applySourceContext(
        event.queue!,
        event.sourceContext,
      );
      if (suppliedQueue.isEmpty) {
        return;
      }
      var targetIndex =
          event.initialIndex ??
          suppliedQueue.indexWhere(
            (entry) => entry.providerId == targetItem.providerId,
          );
      if (targetIndex < 0 || targetIndex >= suppliedQueue.length) {
        targetIndex = 0;
      }
      await _setQueueAndMaybePlay(
        emit: emit,
        rawQueue: suppliedQueue,
        initialIndex: targetIndex,
        initialPosition: event.initialPosition,
        autoPlay: true,
        quality: event.quality,
        sourceContext: event.sourceContext,
      );
      return;
    }

    // Duplicate tap suppression while identical track is still resolving.
    if (state.isResolvingSource &&
        _resolvingProviderId == targetItem.providerId) {
      return;
    }

    final existingIdx = state.queue.indexWhere(
      (entry) => entry.providerId == targetItem.providerId,
    );

    if (existingIdx >= 0) {
      await _loadAndPlayIndex(
        emit,
        existingIdx,
        initialPosition: event.initialPosition,
        autoPlay: true,
        qualityOverride: event.quality,
      );
      return;
    }

    final updatedOriginal = List<QueueItem>.from(state.originalQueue)
      ..add(targetItem);
    final updatedQueue = List<QueueItem>.from(state.queue)..add(targetItem);
    final newIndex = updatedQueue.length - 1;

    emit(
      state.copyWith(
        queue: updatedQueue,
        originalQueue: updatedOriginal,
        currentIndex: newIndex,
        preferredQuality: event.quality ?? state.preferredQuality,
        sourceContext: event.sourceContext ?? targetItem.sourceContext,
        clearError: true,
        clearErrorMessage: true,
      ),
    );

    await _loadAndPlayIndex(
      emit,
      newIndex,
      initialPosition: event.initialPosition,
      autoPlay: true,
      qualityOverride: event.quality,
    );
  }

  Future<void> _onSetQueueRequested(
    SetQueueRequested event,
    Emitter<PlayerState> emit,
  ) async {
    final normalizedQueue = _applySourceContext(
      event.queue,
      event.sourceContext,
    );
    await _setQueueAndMaybePlay(
      emit: emit,
      rawQueue: normalizedQueue,
      initialIndex: event.initialIndex,
      initialPosition: event.initialPosition,
      autoPlay: event.autoPlay,
      quality: event.quality,
      sourceContext: event.sourceContext,
    );
  }

  Future<void> _setQueueAndMaybePlay({
    required Emitter<PlayerState> emit,
    required List<QueueItem> rawQueue,
    required int initialIndex,
    required Duration initialPosition,
    required bool autoPlay,
    PlaybackQuality? quality,
    String? sourceContext,
  }) async {
    if (rawQueue.isEmpty) {
      await _clearQueueInternal(emit);
      return;
    }

    final safeIndex = initialIndex.clamp(0, rawQueue.length - 1);
    final originalQueue = List<QueueItem>.unmodifiable(rawQueue);
    late final List<QueueItem> activeQueue;
    late final int activeIndex;

    if (state.shuffleEnabled && rawQueue.length > 1) {
      final selected = rawQueue[safeIndex];
      final rest = List<QueueItem>.from(rawQueue)..removeAt(safeIndex);
      rest.shuffle(_random);
      activeQueue = List<QueueItem>.unmodifiable(<QueueItem>[
        selected,
        ...rest,
      ]);
      activeIndex = 0;
    } else {
      activeQueue = originalQueue;
      activeIndex = safeIndex;
    }

    // Suppress redundant rapid re-selection of the already-resolving item.
    final nextItem = activeQueue[activeIndex];
    if (state.isResolvingSource &&
        _resolvingProviderId == nextItem.providerId &&
        state.currentIndex == activeIndex &&
        state.queue.length == activeQueue.length) {
      return;
    }

    await _telemetryService.onSkipped(state.position);
    _telemetryService.resetSession();

    emit(
      state.copyWith(
        queue: activeQueue,
        originalQueue: originalQueue,
        currentIndex: activeIndex,
        preferredQuality: quality ?? state.preferredQuality,
        sourceContext: sourceContext ?? nextItem.sourceContext,
        position: initialPosition,
        duration: nextItem.metadataDuration ?? Duration.zero,
        bufferedPosition: Duration.zero,
        clearError: true,
        clearErrorMessage: true,
      ),
    );

    unawaited(_persistQueueSnapshot(positionOverride: initialPosition));

    await _loadAndPlayIndex(
      emit,
      activeIndex,
      initialPosition: initialPosition,
      autoPlay: autoPlay,
      qualityOverride: quality,
    );
  }

  Future<void> _onPlayItemAtIndexRequested(
    PlayItemAtIndexRequested event,
    Emitter<PlayerState> emit,
  ) async {
    if (event.index < 0 || event.index >= state.queue.length) {
      return;
    }
    final target = state.queue[event.index];
    if (state.isResolvingSource &&
        state.currentIndex == event.index &&
        _resolvingProviderId == target.providerId) {
      return;
    }
    await _telemetryService.onSkipped(state.position);
    _telemetryService.resetSession();

    await _loadAndPlayIndex(
      emit,
      event.index,
      initialPosition: event.initialPosition,
      autoPlay: true,
    );
  }

  Future<void> _onAddToQueueRequested(
    AddToQueueRequested event,
    Emitter<PlayerState> emit,
  ) async {
    final currentIdx = state.currentIndex;
    final nextQueue = List<QueueItem>.from(state.queue);
    final nextOriginal = List<QueueItem>.from(state.originalQueue);

    if (event.playNext &&
        currentIdx != null &&
        currentIdx >= 0 &&
        currentIdx < nextQueue.length) {
      nextQueue.insert(currentIdx + 1, event.item);
    } else {
      nextQueue.add(event.item);
    }
    nextOriginal.add(event.item);

    final resolvedIndex = nextQueue.isEmpty ? null : (currentIdx ?? 0);
    emit(
      state.copyWith(
        queue: nextQueue,
        originalQueue: nextOriginal,
        currentIndex: resolvedIndex,
      ),
    );
    unawaited(_persistQueueSnapshot());
  }

  Future<void> _onAppendSmartQueueTracksRequested(
    AppendSmartQueueTracksRequested event,
    Emitter<PlayerState> emit,
  ) async {
    if (event.items.isEmpty || state.queue.isEmpty) {
      return;
    }

    final existingIds = state.queue.map((item) => item.providerId).toSet();
    final uniqueAdditions = <QueueItem>[];
    for (final rawItem in event.items) {
      final id = rawItem.providerId.trim();
      if (id.isEmpty || !existingIds.add(id)) {
        continue;
      }
      uniqueAdditions.add(
        rawItem.sourceContext == null
            ? rawItem.copyWith(sourceContext: 'smart_queue')
            : rawItem,
      );
    }

    if (uniqueAdditions.isEmpty) {
      return;
    }

    final nextQueue = List<QueueItem>.from(state.queue)
      ..addAll(uniqueAdditions);
    final nextOriginal = List<QueueItem>.from(state.originalQueue)
      ..addAll(uniqueAdditions);

    emit(
      state.copyWith(
        queue: nextQueue,
        originalQueue: nextOriginal,
        currentIndex: state.currentIndex ?? 0,
      ),
    );
    unawaited(_persistQueueSnapshot());
  }

  Future<void> _onRemoveFromQueueRequested(
    RemoveFromQueueRequested event,
    Emitter<PlayerState> emit,
  ) async {
    final idx = event.index;
    if (idx < 0 || idx >= state.queue.length) {
      return;
    }

    final removedItem = state.queue[idx];
    final nextQueue = List<QueueItem>.from(state.queue)..removeAt(idx);
    final nextOriginal = List<QueueItem>.from(state.originalQueue)
      ..remove(removedItem);

    if (nextQueue.isEmpty) {
      await _clearQueueInternal(emit);
      return;
    }

    final currentIdx = state.currentIndex;
    if (currentIdx == null) {
      emit(
        state.copyWith(
          queue: nextQueue,
          originalQueue: nextOriginal,
          currentIndex: 0,
        ),
      );
      unawaited(_persistQueueSnapshot());
      return;
    }

    if (idx < currentIdx) {
      emit(
        state.copyWith(
          queue: nextQueue,
          originalQueue: nextOriginal,
          currentIndex: currentIdx - 1,
        ),
      );
      unawaited(_persistQueueSnapshot());
      return;
    }

    if (idx == currentIdx) {
      final wasPlaying =
          state.isPlaying ||
          state.status == PlaybackStatus.loading ||
          state.status == PlaybackStatus.buffering;
      await _telemetryService.onSkipped(state.position);
      _telemetryService.resetSession();

      final replacementIndex = idx.clamp(0, nextQueue.length - 1);
      emit(
        state.copyWith(
          queue: nextQueue,
          originalQueue: nextOriginal,
          currentIndex: replacementIndex,
          position: Duration.zero,
          bufferedPosition: Duration.zero,
        ),
      );
      await _loadAndPlayIndex(
        emit,
        replacementIndex,
        initialPosition: Duration.zero,
        autoPlay: wasPlaying,
      );
      return;
    }

    emit(state.copyWith(queue: nextQueue, originalQueue: nextOriginal));
    unawaited(_persistQueueSnapshot());
  }

  Future<void> _onReorderQueueRequested(
    ReorderQueueRequested event,
    Emitter<PlayerState> emit,
  ) async {
    final count = state.queue.length;
    if (count <= 1 ||
        event.oldIndex < 0 ||
        event.oldIndex >= count ||
        event.newIndex < 0 ||
        event.newIndex > count) {
      return;
    }

    var targetIndex = event.newIndex;
    if (event.newIndex == count) {
      targetIndex = count - 1;
    }
    if (targetIndex == event.oldIndex) {
      return;
    }

    final nextQueue = List<QueueItem>.from(state.queue);
    final moved = nextQueue.removeAt(event.oldIndex);
    nextQueue.insert(targetIndex, moved);

    int? nextCurrentIndex = state.currentIndex;
    if (nextCurrentIndex != null) {
      if (nextCurrentIndex == event.oldIndex) {
        nextCurrentIndex = targetIndex;
      } else if (event.oldIndex < nextCurrentIndex &&
          targetIndex >= nextCurrentIndex) {
        nextCurrentIndex -= 1;
      } else if (event.oldIndex > nextCurrentIndex &&
          targetIndex <= nextCurrentIndex) {
        nextCurrentIndex += 1;
      }
    }

    emit(
      state.copyWith(
        queue: nextQueue,
        originalQueue: state.shuffleEnabled ? state.originalQueue : nextQueue,
        currentIndex: nextCurrentIndex,
      ),
    );
    unawaited(_persistQueueSnapshot());
  }

  Future<void> _onClearQueueRequested(
    ClearQueueRequested event,
    Emitter<PlayerState> emit,
  ) async {
    await _clearQueueInternal(emit);
  }

  Future<void> _clearQueueInternal(Emitter<PlayerState> emit) async {
    _audioSessionCoordinator?.notifyUserPlaybackIntentChanged();
    _cancelResolution();
    _loadEpoch++;
    _consecutive401RecoveryCount = 0;
    await _telemetryService.onSkipped(state.position);
    _telemetryService.resetSession();
    _lyricsCubit?.clear();

    try {
      await _audioHandler.stop();
    } catch (_) {
      // Stop cleanly even if driver reports an idle error.
    }

    emit(
      PlayerState.initial(
        preferredQuality: state.preferredQuality,
        defaultVolume: state.volume,
        preloadNextTrack: state.preloadNextTrack,
        skipSilenceEnabled: state.skipSilenceEnabled,
        eqPreset: state.eqPreset,
        eqBands: state.eqBands,
      ).copyWith(
        shuffleEnabled: state.shuffleEnabled,
        repeatMode: state.repeatMode,
      ),
    );
    await _queueStorage?.clear();
  }

  Future<void> _onPlayRequested(
    PlayRequested event,
    Emitter<PlayerState> emit,
  ) async {
    _audioSessionCoordinator?.notifyUserPlaybackIntentChanged();
    final track = state.currentTrack;
    final idx = state.currentIndex;
    if (track == null || idx == null) {
      return;
    }

    if (state.isResolvingSource) {
      _pauseRequestedDuringLoad = false;
      return;
    }

    if (state.status == PlaybackStatus.error ||
        (track.resolvedStreamUri == null && track.localAudioLocation == null)) {
      await _loadAndPlayIndex(
        emit,
        idx,
        initialPosition: state.clampedPosition,
        autoPlay: true,
        forceRemoteRefresh: state.error is AuthenticationFailure,
      );
      return;
    }

    // Proactively refresh a remote signed `?st=` ticket when resuming after a
    // long pause approaching or exceeding the 900s TTL.
    if (track.sourceType == PlaybackSourceType.remote &&
        _isRemoteTicketNearExpiry(track)) {
      await _recoverExpiredTicket(
        emit,
        trackIndex: idx,
        resumePosition: state.clampedPosition,
        autoPlay: true,
      );
      return;
    }

    if (state.status == PlaybackStatus.completed) {
      await _audioHandler.seek(Duration.zero);
    }

    try {
      await _audioHandler.play();
      _lastDriverPlaying = true;
      emit(
        state.copyWith(
          status: PlaybackStatus.playing,
          clearError: true,
          clearErrorMessage: true,
        ),
      );
      await _telemetryService.onResumed(state.position);
    } on DriverPlaybackError catch (error) {
      if (error.isUnauthorized &&
          track.sourceType == PlaybackSourceType.remote) {
        await _recoverExpiredTicket(
          emit,
          trackIndex: idx,
          resumePosition: state.clampedPosition,
          autoPlay: true,
        );
        return;
      }
      _emitPlaybackError(emit, error);
    }
  }

  Future<void> _onPauseRequested(
    PauseRequested event,
    Emitter<PlayerState> emit,
  ) async {
    _audioSessionCoordinator?.notifyUserPlaybackIntentChanged();
    await _pausePlaybackInternal(emit);
  }

  Future<void> _pausePlaybackInternal(Emitter<PlayerState> emit) async {
    if (state.currentTrack == null) {
      return;
    }
    if (state.isResolvingSource) {
      _pauseRequestedDuringLoad = true;
    }
    try {
      await _audioHandler.pause();
      _lastDriverPlaying = false;
      emit(
        state.copyWith(
          status: PlaybackStatus.paused,
          isResolvingSource: state.isResolvingSource ? false : null,
        ),
      );
      await _telemetryService.onPaused(state.position);
      unawaited(_persistQueueSnapshot());
    } on DriverPlaybackError catch (error) {
      _emitPlaybackError(emit, error);
    }
  }

  Future<void> _onTogglePlayPauseRequested(
    TogglePlayPauseRequested event,
    Emitter<PlayerState> emit,
  ) async {
    if (state.isPlaying ||
        _audioHandler.playing ||
        (state.isResolvingSource && !_pauseRequestedDuringLoad)) {
      await _onPauseRequested(const PauseRequested(), emit);
    } else {
      await _onPlayRequested(const PlayRequested(), emit);
    }
  }

  Future<void> _onStopRequested(
    StopRequested event,
    Emitter<PlayerState> emit,
  ) async {
    _audioSessionCoordinator?.notifyUserPlaybackIntentChanged();
    _cancelResolution();
    await _telemetryService.onPaused(state.position);
    _telemetryService.resetSession();

    try {
      await _audioHandler.stop();
    } catch (_) {}

    _lastDriverPlaying = false;
    emit(
      state.copyWith(
        status: state.hasQueue ? PlaybackStatus.paused : PlaybackStatus.idle,
        position: Duration.zero,
        bufferedPosition: Duration.zero,
        isResolvingSource: false,
      ),
    );
    unawaited(_persistQueueSnapshot(positionOverride: Duration.zero));
  }

  Future<void> _onSeekRequested(
    SeekRequested event,
    Emitter<PlayerState> emit,
  ) async {
    if (state.currentTrack == null) {
      return;
    }
    var target = event.position;
    if (target < Duration.zero) {
      target = Duration.zero;
    }
    if (state.duration > Duration.zero && target > state.duration) {
      target = state.duration;
    }

    try {
      await _audioHandler.seek(target);
      emit(state.copyWith(position: target));
      _lyricsCubit?.syncPosition(target);
    } on DriverPlaybackError catch (error) {
      final track = state.currentTrack;
      final idx = state.currentIndex;
      if (error.isUnauthorized &&
          track != null &&
          idx != null &&
          track.sourceType == PlaybackSourceType.remote) {
        await _recoverExpiredTicket(
          emit,
          trackIndex: idx,
          resumePosition: target,
          autoPlay: state.isPlaying,
        );
        return;
      }
      _emitPlaybackError(emit, error);
    }
  }

  Future<void> _onNextTrackRequested(
    NextTrackRequested event,
    Emitter<PlayerState> emit,
  ) async {
    final currentIdx = state.currentIndex;
    if (state.queue.isEmpty || currentIdx == null) {
      return;
    }

    int? nextIdx;
    if (currentIdx + 1 < state.queue.length) {
      nextIdx = currentIdx + 1;
    } else if (state.repeatMode == RepeatMode.all) {
      nextIdx = 0;
    }

    if (nextIdx == null) {
      return;
    }

    await _telemetryService.onSkipped(state.position);
    _telemetryService.resetSession();

    await _loadAndPlayIndex(
      emit,
      nextIdx,
      initialPosition: Duration.zero,
      autoPlay: true,
    );
  }

  Future<void> _onPreviousTrackRequested(
    PreviousTrackRequested event,
    Emitter<PlayerState> emit,
  ) async {
    final currentIdx = state.currentIndex;
    if (state.queue.isEmpty || currentIdx == null) {
      return;
    }

    if (state.position > const Duration(seconds: 3)) {
      await _onSeekRequested(const SeekRequested(Duration.zero), emit);
      return;
    }

    final int prevIdx;
    if (currentIdx > 0) {
      prevIdx = currentIdx - 1;
    } else if (state.repeatMode == RepeatMode.all) {
      prevIdx = state.queue.length - 1;
    } else {
      await _onSeekRequested(const SeekRequested(Duration.zero), emit);
      return;
    }

    await _telemetryService.onSkipped(state.position);
    _telemetryService.resetSession();

    await _loadAndPlayIndex(
      emit,
      prevIdx,
      initialPosition: Duration.zero,
      autoPlay: true,
    );
  }

  Future<void> _onShuffleToggled(
    ShuffleToggled event,
    Emitter<PlayerState> emit,
  ) async {
    final nextShuffle = event.enabled ?? !state.shuffleEnabled;
    if (nextShuffle == state.shuffleEnabled) {
      return;
    }

    if (state.queue.isEmpty) {
      emit(state.copyWith(shuffleEnabled: nextShuffle));
      return;
    }

    final current = state.currentTrack;
    if (nextShuffle) {
      final source = state.originalQueue.isNotEmpty
          ? state.originalQueue
          : state.queue;
      final remaining = List<QueueItem>.from(source);
      if (current != null) {
        remaining.remove(current);
      }
      remaining.shuffle(_random);
      final shuffled = current != null
          ? <QueueItem>[current, ...remaining]
          : remaining;
      emit(
        state.copyWith(
          shuffleEnabled: true,
          queue: shuffled,
          originalQueue: source,
          currentIndex: current != null ? 0 : state.currentIndex,
        ),
      );
    } else {
      final restored = state.originalQueue.isNotEmpty
          ? state.originalQueue
          : state.queue;
      final restoredIdx = current != null
          ? restored.indexWhere((e) => e.providerId == current.providerId)
          : state.currentIndex;
      emit(
        state.copyWith(
          shuffleEnabled: false,
          queue: restored,
          currentIndex: (restoredIdx != null && restoredIdx >= 0)
              ? restoredIdx
              : (restored.isNotEmpty ? 0 : null),
        ),
      );
    }
    unawaited(_persistQueueSnapshot());
  }

  Future<void> _onRepeatModeCycled(
    RepeatModeCycled event,
    Emitter<PlayerState> emit,
  ) async {
    final nextMode =
        event.mode ??
        switch (state.repeatMode) {
          RepeatMode.off => RepeatMode.one,
          RepeatMode.one => RepeatMode.all,
          RepeatMode.all => RepeatMode.off,
        };
    emit(state.copyWith(repeatMode: nextMode));
    unawaited(_persistQueueSnapshot());
  }

  Future<void> _onVolumeChanged(
    VolumeChanged event,
    Emitter<PlayerState> emit,
  ) async {
    _audioSessionCoordinator?.notifyUserVolumeChanged();
    final clamped = event.volume.clamp(0.0, 1.0);
    await _audioHandler.setVolume(clamped);
    emit(state.copyWith(volume: clamped));
  }

  Future<void> _onAudioInterruptionPauseRequested(
    _AudioInterruptionPauseRequested event,
    Emitter<PlayerState> emit,
  ) async {
    if (state.currentTrack == null) {
      return;
    }
    final isActive =
        state.isPlaying ||
        state.status == PlaybackStatus.loading ||
        state.status == PlaybackStatus.buffering ||
        state.isResolvingSource ||
        _audioHandler.playing;
    if (!isActive) {
      return;
    }
    await _pausePlaybackInternal(emit);
  }

  Future<void> _onAudioInterruptionResumeRequested(
    _AudioInterruptionResumeRequested event,
    Emitter<PlayerState> emit,
  ) async {
    if (state.currentTrack == null ||
        state.currentIndex == null ||
        state.status != PlaybackStatus.paused ||
        state.isResolvingSource) {
      return;
    }
    await _onPlayRequested(const PlayRequested(), emit);
  }

  Future<void> _onAudioDuckVolumeRequested(
    _AudioDuckVolumeRequested event,
    Emitter<PlayerState> emit,
  ) async {
    final target = event.targetVolume.clamp(0.0, 1.0);
    try {
      await _audioHandler.setVolume(target);
    } catch (_) {
      // Transient ducking must never disrupt playback state.
    }
  }

  Future<void> _onQualityChanged(
    QualityChanged event,
    Emitter<PlayerState> emit,
  ) async {
    emit(state.copyWith(preferredQuality: event.quality));
    unawaited(_persistQueueSnapshot());

    if (event.reloadActiveTrack &&
        state.currentIndex != null &&
        state.currentTrack != null &&
        state.sourceType == PlaybackSourceType.remote) {
      await _loadAndPlayIndex(
        emit,
        state.currentIndex!,
        initialPosition: state.clampedPosition,
        autoPlay: state.isPlaying,
        qualityOverride: event.quality,
        forceRemoteRefresh: true,
      );
    }
  }

  Future<void> _onPreloadNextTrackChanged(
    PreloadNextTrackChanged event,
    Emitter<PlayerState> emit,
  ) async {
    _preloadNextTrackEnabled = event.enabled;
    emit(state.copyWith(preloadNextTrack: event.enabled));
    if (!event.enabled) {
      _cancelPreload();
      return;
    }
    final currentIdx = state.currentIndex;
    if (currentIdx != null &&
        !state.isResolvingSource &&
        state.currentTrack != null) {
      _scheduleNextTrackPreload(
        currentIdx,
        requestedQuality: state.preferredQuality,
      );
    }
  }

  Future<void> _onSkipSilenceChanged(
    SkipSilenceChanged event,
    Emitter<PlayerState> emit,
  ) async {
    emit(state.copyWith(skipSilenceEnabled: event.enabled));
    try {
      await _audioHandler.setSkipSilence(event.enabled);
    } catch (_) {
      // DSP control failures must never disrupt playback state.
    }
  }

  Future<void> _onEqualizerChanged(
    EqualizerChanged event,
    Emitter<PlayerState> emit,
  ) async {
    final normalizedPreset = event.preset.trim().isEmpty
        ? 'flat'
        : event.preset.trim().toLowerCase();
    final nextBands = event.bands ?? state.eqBands;
    emit(state.copyWith(eqPreset: normalizedPreset, eqBands: nextBands));
    try {
      await _audioHandler.setEqualizerPreset(
        normalizedPreset,
        bands: nextBands,
      );
    } catch (_) {
      // DSP control failures must never disrupt playback state.
    }
  }

  Future<void> _onRestoreSavedQueueRequested(
    RestoreSavedQueueRequested event,
    Emitter<PlayerState> emit,
  ) async {
    final storage = _queueStorage;
    if (storage == null || state.queue.isNotEmpty) {
      return;
    }
    final snapshot = await storage.loadSnapshot();
    if (snapshot == null || snapshot.queue.isEmpty || isClosed) {
      return;
    }

    final restoredIdx = snapshot.currentIndex ?? 0;
    final current = snapshot.queue[restoredIdx];
    emit(
      state.copyWith(
        queue: snapshot.queue,
        originalQueue: snapshot.queue,
        currentIndex: restoredIdx,
        status: PlaybackStatus.paused,
        position: snapshot.position,
        duration: current.metadataDuration ?? Duration.zero,
        repeatMode: snapshot.repeatMode,
        shuffleEnabled: snapshot.shuffleEnabled,
        preferredQuality: snapshot.preferredQuality,
      ),
    );
  }

  Future<void> _onDriverSnapshotReceived(
    _DriverSnapshotReceived event,
    Emitter<PlayerState> emit,
  ) async {
    if (state.currentTrack == null) {
      return;
    }
    final snap = event.snapshot;

    if (state.isResolvingSource) {
      // Ignore stale idle/ready emissions while stopping the previous track or
      // resolving the next source, while still surfacing active buffering.
      if (snap.processingState == DriverProcessingState.buffering &&
          state.status != PlaybackStatus.buffering) {
        emit(state.copyWith(status: PlaybackStatus.buffering));
      } else if (snap.processingState == DriverProcessingState.loading &&
          state.status != PlaybackStatus.loading) {
        emit(state.copyWith(status: PlaybackStatus.loading));
      }
      return;
    }

    if (snap.processingState == DriverProcessingState.completed) {
      if (_handledCompletionForCurrentLoad) {
        return;
      }
      _handledCompletionForCurrentLoad = true;
      await _handleNaturalCompletion(emit);
      return;
    }

    _handledCompletionForCurrentLoad = false;

    final nextStatus = switch (snap.processingState) {
      DriverProcessingState.idle =>
        state.status == PlaybackStatus.error
            ? PlaybackStatus.error
            : (state.hasQueue ? PlaybackStatus.paused : PlaybackStatus.idle),
      DriverProcessingState.loading => PlaybackStatus.loading,
      DriverProcessingState.buffering => PlaybackStatus.buffering,
      DriverProcessingState.ready =>
        snap.playing ? PlaybackStatus.playing : PlaybackStatus.paused,
      DriverProcessingState.completed => PlaybackStatus.completed,
    };

    if (snap.playing && !_lastDriverPlaying && state.currentTrack != null) {
      unawaited(
        _telemetryService.onTrackStarted(
          state.currentTrack!,
          position: state.position,
        ),
      );
    } else if (!snap.playing &&
        _lastDriverPlaying &&
        (snap.processingState == DriverProcessingState.ready ||
            snap.processingState == DriverProcessingState.idle)) {
      unawaited(_telemetryService.onPaused(state.position));
      unawaited(_persistQueueSnapshot());
    }
    _lastDriverPlaying = snap.playing;

    if (nextStatus != state.status) {
      emit(state.copyWith(status: nextStatus));
    }
  }

  Future<void> _handleNaturalCompletion(Emitter<PlayerState> emit) async {
    final track = state.currentTrack;
    final idx = state.currentIndex;
    if (track == null || idx == null) {
      return;
    }

    await _telemetryService.onCompleted(
      state.duration > Duration.zero ? state.duration : state.position,
    );
    _lastDriverPlaying = false;

    if (state.repeatMode == RepeatMode.one) {
      _telemetryService.resetSession();
      _handledCompletionForCurrentLoad = false;
      await _audioHandler.seek(Duration.zero);
      await _audioHandler.play();
      _lastDriverPlaying = true;
      emit(
        state.copyWith(status: PlaybackStatus.playing, position: Duration.zero),
      );
      unawaited(
        _telemetryService.onTrackStarted(track, position: Duration.zero),
      );
      return;
    }

    if (idx + 1 < state.queue.length) {
      _telemetryService.resetSession();
      await _loadAndPlayIndex(
        emit,
        idx + 1,
        initialPosition: Duration.zero,
        autoPlay: true,
      );
      return;
    }

    if (state.repeatMode == RepeatMode.all && state.queue.isNotEmpty) {
      _telemetryService.resetSession();
      await _loadAndPlayIndex(
        emit,
        0,
        initialPosition: Duration.zero,
        autoPlay: true,
      );
      return;
    }

    emit(
      state.copyWith(
        status: PlaybackStatus.completed,
        position: state.duration > Duration.zero
            ? state.duration
            : state.position,
      ),
    );
  }

  Future<void> _onDriverPositionReceived(
    _DriverPositionReceived event,
    Emitter<PlayerState> emit,
  ) async {
    if (state.currentTrack == null) {
      return;
    }

    var pos = event.position;
    if (pos < Duration.zero) pos = Duration.zero;
    if (state.duration > Duration.zero && pos > state.duration) {
      pos = state.duration;
    }

    // Allow future 401 recovery after playback meaningfully advances on the
    // currently loaded source.
    if (state.isPlaying &&
        _consecutive401RecoveryCount > 0 &&
        (_recoveryAnchorPosition == null ||
            (pos - _recoveryAnchorPosition!).abs() >=
                const Duration(seconds: 2))) {
      _consecutive401RecoveryCount = 0;
      _recoveryAnchorPosition = null;
    }

    if (pos != state.position) {
      emit(state.copyWith(position: pos));
    }

    _lyricsCubit?.syncPosition(pos);
    unawaited(
      _telemetryService.onPositionUpdated(pos, isPlaying: state.isPlaying),
    );

    final now = _clock();
    if (_lastQueuePersistAt == null ||
        now.difference(_lastQueuePersistAt!) >= const Duration(seconds: 10)) {
      _lastQueuePersistAt = now;
      unawaited(_persistQueueSnapshot(positionOverride: pos));
    }
  }

  Future<void> _onDriverDurationReceived(
    _DriverDurationReceived event,
    Emitter<PlayerState> emit,
  ) async {
    final nextDuration = event.duration ?? Duration.zero;
    if (nextDuration >= Duration.zero && nextDuration != state.duration) {
      emit(state.copyWith(duration: nextDuration));
    }
  }

  Future<void> _onDriverBufferedPositionReceived(
    _DriverBufferedPositionReceived event,
    Emitter<PlayerState> emit,
  ) async {
    final nextBuffered = event.bufferedPosition < Duration.zero
        ? Duration.zero
        : event.bufferedPosition;
    if (nextBuffered != state.bufferedPosition) {
      emit(state.copyWith(bufferedPosition: nextBuffered));
    }
  }

  Future<void> _onDriverErrorReceived(
    _DriverErrorReceived event,
    Emitter<PlayerState> emit,
  ) async {
    final track = state.currentTrack;
    final idx = state.currentIndex;
    if (track == null || idx == null || event.error.isInterrupted) {
      return;
    }

    if (event.error.isUnauthorized &&
        track.sourceType == PlaybackSourceType.remote) {
      await _recoverExpiredTicket(
        emit,
        trackIndex: idx,
        resumePosition: state.clampedPosition,
        autoPlay: true,
      );
      return;
    }

    _emitPlaybackError(emit, event.error);
  }

  Future<void> _loadAndPlayIndex(
    Emitter<PlayerState> emit,
    int index, {
    required Duration initialPosition,
    required bool autoPlay,
    PlaybackQuality? qualityOverride,
    bool forceRemoteRefresh = false,
    bool isTicketRecovery = false,
  }) async {
    if (index < 0 || index >= state.queue.length) {
      return;
    }

    _cancelResolution();
    final epoch = ++_loadEpoch;
    final cancelToken = CancelToken();
    _resolveCancelToken = cancelToken;

    if (!isTicketRecovery) {
      _audioSessionCoordinator?.notifyUserPlaybackIntentChanged();
      _consecutive401RecoveryCount = 0;
      _recoveryAnchorPosition = null;
    }
    _handledCompletionForCurrentLoad = false;
    _pauseRequestedDuringLoad = false;
    _lastDriverPlaying = false;

    final track = state.queue[index];
    _resolvingProviderId = track.providerId;
    final requestedQuality = qualityOverride ?? state.preferredQuality;

    if (!isTicketRecovery) {
      unawaited(_lyricsCubit?.loadLyricsForTrack(track.providerId));
    }

    emit(
      state.copyWith(
        currentIndex: index,
        status: PlaybackStatus.loading,
        isResolvingSource: true,
        position: initialPosition,
        duration: track.metadataDuration ?? state.duration,
        bufferedPosition: Duration.zero,
        sourceContext: track.sourceContext ?? state.sourceContext,
        clearError: true,
        clearErrorMessage: true,
      ),
    );

    // Immediately stop any previously playing track before resolving or
    // buffering the new source so old audio never keeps playing on skip.
    try {
      await _audioHandler.haltForTrackChange();
    } on DriverPlaybackError catch (_) {
      // Best-effort halt; do not block loading the requested track.
    }

    if (isClosed || epoch != _loadEpoch) {
      return;
    }

    try {
      final resolved = await _sourceResolver.resolve(
        track,
        quality: requestedQuality,
        forceRemoteRefresh: forceRemoteRefresh,
        cancelToken: cancelToken,
      );

      if (isClosed || epoch != _loadEpoch) {
        return;
      }

      final updatedTrack = track.copyWith(
        song: mergeSongFromResolution(track.song, resolved.remoteResolution),
        sourceType: resolved.sourceType,
        localAudioLocation: resolved.localAudioLocation,
        clearLocalAudioLocation: resolved.localAudioLocation == null,
        remoteStreamUrl: resolved.remoteResolution?.streamUrl,
        clearRemoteStreamUrl: resolved.remoteResolution == null,
        resolvedStreamUri: resolved.sourceUri,
        selectedQuality:
            PlaybackQuality.tryFromWire(resolved.effectiveQuality) ??
            track.selectedQuality,
        streamResolvedAt: resolved.resolvedAt,
      );

      final updatedQueue = List<QueueItem>.from(state.queue);
      updatedQueue[index] = updatedTrack;

      emit(
        state.copyWith(
          queue: updatedQueue,
          currentIndex: index,
          sourceType: resolved.sourceType,
          activeQuality: resolved.effectiveQuality,
          clearActiveQuality: resolved.effectiveQuality == null,
          isOfflineFallback: resolved.fellBackFromUnreadableOffline,
          duration:
              updatedTrack.metadataDuration ??
              (resolved.remoteResolution?.durationSeconds != null
                  ? Duration(
                      seconds: resolved.remoteResolution!.durationSeconds!,
                    )
                  : state.duration),
        ),
      );

      final remainedCurrent = await _audioHandler.loadTrack(
        updatedTrack,
        resolved.sourceUri,
        initialPosition: initialPosition,
        autoPlay: autoPlay,
        shouldAutoPlay: () =>
            !isClosed && epoch == _loadEpoch && !_pauseRequestedDuringLoad,
      );

      if (isClosed || epoch != _loadEpoch || !remainedCurrent) {
        if (epoch == _loadEpoch) {
          _resolvingProviderId = null;
        }
        return;
      }

      final shouldBePlaying = autoPlay && !_pauseRequestedDuringLoad;
      _resolvingProviderId = null;
      _lastDriverPlaying = shouldBePlaying;
      emit(
        state.copyWith(
          isResolvingSource: false,
          status: shouldBePlaying
              ? PlaybackStatus.playing
              : PlaybackStatus.paused,
          position: initialPosition,
          clearError: true,
          clearErrorMessage: true,
        ),
      );

      if (shouldBePlaying) {
        await _telemetryService.onTrackStarted(
          updatedTrack,
          position: initialPosition,
        );
      }
      unawaited(_persistQueueSnapshot(positionOverride: initialPosition));
      if (!isTicketRecovery && _preloadNextTrackEnabled) {
        _scheduleNextTrackPreload(index, requestedQuality: requestedQuality);
      }
    } on DioException catch (dioError) {
      if (CancelToken.isCancel(dioError) || isClosed || epoch != _loadEpoch) {
        return;
      }
      _resolvingProviderId = null;
      _emitAppFailure(
        emit,
        NetworkFailure(
          message: dioError.message ?? 'Unable to resolve playback stream.',
          statusCode: dioError.response?.statusCode,
          cause: dioError,
        ),
      );
    } on AppFailure catch (failure) {
      if (isClosed || epoch != _loadEpoch) {
        return;
      }
      _resolvingProviderId = null;
      _emitAppFailure(emit, failure);
    } on DriverPlaybackError catch (driverError) {
      if (driverError.isInterrupted || isClosed || epoch != _loadEpoch) {
        return;
      }
      _resolvingProviderId = null;
      final currentTrack = state.queue[index];
      if (driverError.isUnauthorized &&
          currentTrack.sourceType == PlaybackSourceType.remote) {
        if (!isTicketRecovery && !_isRecoveringTicket) {
          await _recoverExpiredTicket(
            emit,
            trackIndex: index,
            resumePosition: initialPosition,
            autoPlay: autoPlay,
          );
          return;
        }
        if (_consecutive401RecoveryCount < maxTicketRefreshAttempts) {
          await _recoverExpiredTicket(
            emit,
            trackIndex: index,
            resumePosition: initialPosition,
            autoPlay: autoPlay,
            bypassInProgressGuard: true,
          );
          return;
        }
        _emitAppFailure(
          emit,
          const AuthenticationFailure(
            message:
                'Stream authorization ticket expired and could not be refreshed.',
            code: ApiErrorCodes.unauthorized,
            statusCode: 401,
          ),
        );
        return;
      }
      _emitPlaybackError(emit, driverError);
    } catch (error, stackTrace) {
      if (isClosed || epoch != _loadEpoch) {
        return;
      }
      _resolvingProviderId = null;
      _emitAppFailure(
        emit,
        UnexpectedFailure(
          message: 'Playback failed unexpectedly.',
          cause: error,
          stackTrace: stackTrace,
        ),
      );
    }
  }

  Future<void> _recoverExpiredTicket(
    Emitter<PlayerState> emit, {
    required int trackIndex,
    required Duration resumePosition,
    required bool autoPlay,
    bool bypassInProgressGuard = false,
  }) async {
    if (_consecutive401RecoveryCount >= maxTicketRefreshAttempts) {
      _emitAppFailure(
        emit,
        const AuthenticationFailure(
          message:
              'Stream authorization ticket expired and could not be refreshed.',
          code: ApiErrorCodes.unauthorized,
          statusCode: 401,
        ),
      );
      return;
    }
    if (_isRecoveringTicket && !bypassInProgressGuard) {
      return;
    }

    _isRecoveringTicket = true;
    _consecutive401RecoveryCount++;
    _recoveryAnchorPosition = resumePosition;
    try {
      await _loadAndPlayIndex(
        emit,
        trackIndex,
        initialPosition: resumePosition,
        autoPlay: autoPlay,
        forceRemoteRefresh: true,
        isTicketRecovery: true,
      );
    } finally {
      _isRecoveringTicket = false;
    }
  }

  bool _isRemoteTicketNearExpiry(QueueItem track) {
    final resolvedAt = track.streamResolvedAt;
    if (resolvedAt == null) return false;
    final age = _clock().toUtc().difference(resolvedAt.toUtc());
    return age >= ApiConstants.streamTicketTtl - _proactiveTicketRefreshMargin;
  }

  void _emitPlaybackError(
    Emitter<PlayerState> emit,
    DriverPlaybackError error,
  ) {
    final failure = error.isUnauthorized
        ? AuthenticationFailure(
            message: error.message,
            code: ApiErrorCodes.unauthorized,
            statusCode: 401,
            cause: error,
          )
        : (error.isNetworkError
              ? NetworkFailure(message: error.message, cause: error)
              : ServerFailure(
                  message: error.message,
                  code: ApiErrorCodes.streamUnavailable,
                  statusCode: error.httpStatusCode,
                  cause: error,
                ));
    _emitAppFailure(emit, failure);
  }

  void _emitAppFailure(Emitter<PlayerState> emit, AppFailure failure) {
    _lastDriverPlaying = false;
    emit(
      state.copyWith(
        status: PlaybackStatus.error,
        isResolvingSource: false,
        error: failure,
        errorMessage: failure.message,
      ),
    );
  }

  Future<void> _persistQueueSnapshot({Duration? positionOverride}) async {
    final storage = _queueStorage;
    if (storage == null) return;
    if (state.queue.isEmpty) {
      await storage.clear();
      return;
    }
    await storage.saveSnapshot(
      PlaybackQueueSnapshot(
        queue: state.queue,
        currentIndex: state.currentIndex,
        position: positionOverride ?? state.clampedPosition,
        repeatMode: state.repeatMode,
        shuffleEnabled: state.shuffleEnabled,
        preferredQuality: state.preferredQuality,
      ),
    );
  }

  static List<QueueItem> _applySourceContext(
    List<QueueItem> items,
    String? sourceContext,
  ) {
    if (sourceContext == null || sourceContext.trim().isEmpty) {
      return items;
    }
    return items
        .map(
          (item) => item.sourceContext == null
              ? item.copyWith(sourceContext: sourceContext)
              : item,
        )
        .toList(growable: false);
  }

  void _scheduleNextTrackPreload(
    int currentIndex, {
    required PlaybackQuality requestedQuality,
  }) {
    if (!_preloadNextTrackEnabled || isClosed || state.queue.length <= 1) {
      return;
    }

    int? nextIdx;
    if (currentIndex + 1 < state.queue.length) {
      nextIdx = currentIndex + 1;
    } else if (state.repeatMode == RepeatMode.all) {
      nextIdx = 0;
    }

    if (nextIdx == null || nextIdx == currentIndex) {
      return;
    }

    final nextTrack = state.queue[nextIdx];
    final nextId = nextTrack.providerId.trim();
    if (nextId.isEmpty || _preloadedProviderId == nextId) {
      return;
    }

    _cancelPreload();
    final token = CancelToken();
    _preloadCancelToken = token;
    _preloadedProviderId = nextId;

    unawaited(
      _sourceResolver
          .preload(nextTrack, quality: requestedQuality, cancelToken: token)
          .catchError((_) => null),
    );
  }

  void _cancelPreload() {
    _preloadedProviderId = null;
    if (_preloadCancelToken != null && !_preloadCancelToken!.isCancelled) {
      _preloadCancelToken!.cancel('Preload superseded.');
    }
    _preloadCancelToken = null;
  }

  void _cancelResolution() {
    _resolvingProviderId = null;
    if (_resolveCancelToken != null && !_resolveCancelToken!.isCancelled) {
      _resolveCancelToken!.cancel('Superseded by newer playback command.');
    }
    _resolveCancelToken = null;
    _cancelPreload();
  }

  @override
  Future<void> close() async {
    _cancelResolution();
    _mediaBridge.unbindCallbacks();
    await _audioSessionCoordinator?.dispose();
    for (final sub in _subscriptions) {
      await sub.cancel();
    }
    _subscriptions.clear();
    return super.close();
  }
}
