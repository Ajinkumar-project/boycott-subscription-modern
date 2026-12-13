import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/features/account/models/user_preferences.dart';
import 'package:boycott_subscription/features/playback/models/queue_item.dart';
import 'package:flutter/foundation.dart';

/// High-level lifecycle states exposed by `PlayerBloc`.
enum PlaybackStatus {
  idle,
  loading,
  buffering,
  playing,
  paused,
  completed,
  error,
}

/// Queue repeat behavior.
enum RepeatMode { off, one, all }

/// Immutable canonical state for the centralized audio engine.
@immutable
class PlayerState {
  PlayerState({
    List<QueueItem> queue = const <QueueItem>[],
    List<QueueItem> originalQueue = const <QueueItem>[],
    this.currentIndex,
    this.status = PlaybackStatus.idle,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.bufferedPosition = Duration.zero,
    this.volume = 1.0,
    this.shuffleEnabled = false,
    this.repeatMode = RepeatMode.off,
    this.preferredQuality = PlaybackQuality.auto,
    this.activeQuality,
    this.sourceType,
    this.isResolvingSource = false,
    this.isOfflineFallback = false,
    this.sourceContext,
    this.error,
    this.errorMessage,
  }) : queue = List<QueueItem>.unmodifiable(queue),
       originalQueue = List<QueueItem>.unmodifiable(originalQueue);

  factory PlayerState.initial({
    PlaybackQuality preferredQuality = PlaybackQuality.auto,
    double defaultVolume = 1.0,
  }) {
    return PlayerState(
      preferredQuality: preferredQuality,
      volume: defaultVolume.clamp(0.0, 1.0),
    );
  }

  final List<QueueItem> queue;
  final List<QueueItem> originalQueue;
  final int? currentIndex;
  final PlaybackStatus status;
  final Duration position;
  final Duration duration;
  final Duration bufferedPosition;
  final double volume;
  final bool shuffleEnabled;
  final RepeatMode repeatMode;
  final PlaybackQuality preferredQuality;
  final String? activeQuality;
  final PlaybackSourceType? sourceType;
  final bool isResolvingSource;
  final bool isOfflineFallback;
  final String? sourceContext;
  final AppFailure? error;
  final String? errorMessage;

  QueueItem? get currentTrack {
    final index = currentIndex;
    if (index == null || index < 0 || index >= queue.length) {
      return null;
    }
    return queue[index];
  }

  bool get isPlaying => status == PlaybackStatus.playing;
  bool get hasQueue => queue.isNotEmpty;
  bool get hasTrack => currentTrack != null;

  bool get hasNext {
    if (queue.isEmpty) return false;
    final index = currentIndex;
    if (index == null) return false;
    return index + 1 < queue.length || repeatMode == RepeatMode.all;
  }

  bool get hasPrevious {
    if (queue.isEmpty) return false;
    final index = currentIndex;
    if (index == null) return false;
    return index > 0 || repeatMode == RepeatMode.all;
  }

  Duration get clampedPosition {
    if (position <= Duration.zero) {
      return Duration.zero;
    }
    if (duration > Duration.zero && position > duration) {
      return duration;
    }
    return position;
  }

  PlayerState copyWith({
    List<QueueItem>? queue,
    List<QueueItem>? originalQueue,
    int? currentIndex,
    bool clearCurrentIndex = false,
    PlaybackStatus? status,
    Duration? position,
    Duration? duration,
    Duration? bufferedPosition,
    double? volume,
    bool? shuffleEnabled,
    RepeatMode? repeatMode,
    PlaybackQuality? preferredQuality,
    String? activeQuality,
    bool clearActiveQuality = false,
    PlaybackSourceType? sourceType,
    bool clearSourceType = false,
    bool? isResolvingSource,
    bool? isOfflineFallback,
    String? sourceContext,
    bool clearSourceContext = false,
    AppFailure? error,
    bool clearError = false,
    String? errorMessage,
    bool clearErrorMessage = false,
  }) {
    return PlayerState(
      queue: queue ?? this.queue,
      originalQueue: originalQueue ?? this.originalQueue,
      currentIndex: clearCurrentIndex
          ? null
          : (currentIndex ?? this.currentIndex),
      status: status ?? this.status,
      position: position ?? this.position,
      duration: duration ?? this.duration,
      bufferedPosition: bufferedPosition ?? this.bufferedPosition,
      volume: (volume ?? this.volume).clamp(0.0, 1.0),
      shuffleEnabled: shuffleEnabled ?? this.shuffleEnabled,
      repeatMode: repeatMode ?? this.repeatMode,
      preferredQuality: preferredQuality ?? this.preferredQuality,
      activeQuality: clearActiveQuality
          ? null
          : (activeQuality ?? this.activeQuality),
      sourceType: clearSourceType ? null : (sourceType ?? this.sourceType),
      isResolvingSource: isResolvingSource ?? this.isResolvingSource,
      isOfflineFallback: isOfflineFallback ?? this.isOfflineFallback,
      sourceContext: clearSourceContext
          ? null
          : (sourceContext ?? this.sourceContext),
      error: clearError ? null : (error ?? this.error),
      errorMessage: clearErrorMessage
          ? null
          : (errorMessage ?? this.errorMessage),
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is PlayerState &&
            listEquals(other.queue, queue) &&
            listEquals(other.originalQueue, originalQueue) &&
            other.currentIndex == currentIndex &&
            other.status == status &&
            other.position == position &&
            other.duration == duration &&
            other.bufferedPosition == bufferedPosition &&
            other.volume == volume &&
            other.shuffleEnabled == shuffleEnabled &&
            other.repeatMode == repeatMode &&
            other.preferredQuality == preferredQuality &&
            other.activeQuality == activeQuality &&
            other.sourceType == sourceType &&
            other.isResolvingSource == isResolvingSource &&
            other.isOfflineFallback == isOfflineFallback &&
            other.sourceContext == sourceContext &&
            other.error == error &&
            other.errorMessage == errorMessage);
  }

  @override
  int get hashCode => Object.hash(
    Object.hashAll(queue),
    Object.hashAll(originalQueue),
    currentIndex,
    status,
    position,
    duration,
    bufferedPosition,
    volume,
    shuffleEnabled,
    repeatMode,
    preferredQuality,
    activeQuality,
    sourceType,
    isResolvingSource,
    isOfflineFallback,
    sourceContext,
    error,
    errorMessage,
  );
}
