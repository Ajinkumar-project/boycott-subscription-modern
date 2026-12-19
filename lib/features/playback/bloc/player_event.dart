import 'package:boycott_subscription/features/account/models/user_preferences.dart';
import 'package:boycott_subscription/features/playback/bloc/player_state.dart';
import 'package:boycott_subscription/features/playback/models/queue_item.dart';
import 'package:flutter/foundation.dart';

/// Typed playback and queue events processed by `PlayerBloc`.
@immutable
abstract class PlayerEvent {
  const PlayerEvent();
}

/// Starts playing [track], optionally replacing the active queue when [queue]
/// is supplied or appending when missing.
final class PlayTrackRequested extends PlayerEvent {
  const PlayTrackRequested({
    required this.track,
    this.queue,
    this.initialIndex,
    this.initialPosition = Duration.zero,
    this.quality,
    this.sourceContext,
  });

  final QueueItem track;
  final List<QueueItem>? queue;
  final int? initialIndex;
  final Duration initialPosition;
  final PlaybackQuality? quality;
  final String? sourceContext;
}

/// Replaces the queue with [queue] and optionally starts playback at [initialIndex].
final class SetQueueRequested extends PlayerEvent {
  const SetQueueRequested({
    required this.queue,
    this.initialIndex = 0,
    this.initialPosition = Duration.zero,
    this.autoPlay = true,
    this.quality,
    this.sourceContext,
  });

  final List<QueueItem> queue;
  final int initialIndex;
  final Duration initialPosition;
  final bool autoPlay;
  final PlaybackQuality? quality;
  final String? sourceContext;
}

/// Plays the queue item at [index] if valid.
final class PlayItemAtIndexRequested extends PlayerEvent {
  const PlayItemAtIndexRequested(
    this.index, {
    this.initialPosition = Duration.zero,
  });

  final int index;
  final Duration initialPosition;
}

/// Adds [item] either immediately after the current track (`playNext: true`)
/// or at the end of the queue.
final class AddToQueueRequested extends PlayerEvent {
  const AddToQueueRequested(this.item, {this.playNext = false});

  final QueueItem item;
  final bool playNext;
}

/// Appends non-duplicate Smart Queue [items] after all existing and manually
/// queued tracks without interrupting current playback or queue order.
final class AppendSmartQueueTracksRequested extends PlayerEvent {
  const AppendSmartQueueTracksRequested(this.items);

  final List<QueueItem> items;
}

/// Removes the item at [index], adjusting `currentIndex` safely.
final class RemoveFromQueueRequested extends PlayerEvent {
  const RemoveFromQueueRequested(this.index);

  final int index;
}

/// Moves a queue item from [oldIndex] to [newIndex].
final class ReorderQueueRequested extends PlayerEvent {
  const ReorderQueueRequested(this.oldIndex, this.newIndex);

  final int oldIndex;
  final int newIndex;
}

/// Stops playback and clears all queued tracks.
final class ClearQueueRequested extends PlayerEvent {
  const ClearQueueRequested();
}

final class PlayRequested extends PlayerEvent {
  const PlayRequested();
}

final class PauseRequested extends PlayerEvent {
  const PauseRequested();
}

final class TogglePlayPauseRequested extends PlayerEvent {
  const TogglePlayPauseRequested();
}

final class StopRequested extends PlayerEvent {
  const StopRequested();
}

final class SeekRequested extends PlayerEvent {
  const SeekRequested(this.position);

  final Duration position;
}

final class NextTrackRequested extends PlayerEvent {
  const NextTrackRequested();
}

final class PreviousTrackRequested extends PlayerEvent {
  const PreviousTrackRequested();
}

final class ShuffleToggled extends PlayerEvent {
  const ShuffleToggled([this.enabled]);

  final bool? enabled;
}

final class RepeatModeCycled extends PlayerEvent {
  const RepeatModeCycled([this.mode]);

  final RepeatMode? mode;
}

final class VolumeChanged extends PlayerEvent {
  const VolumeChanged(this.volume);

  final double volume;
}

final class QualityChanged extends PlayerEvent {
  const QualityChanged(this.quality, {this.reloadActiveTrack = false});

  final PlaybackQuality quality;
  final bool reloadActiveTrack;
}

final class PreloadNextTrackChanged extends PlayerEvent {
  const PreloadNextTrackChanged(this.enabled);

  final bool enabled;
}

final class SkipSilenceChanged extends PlayerEvent {
  const SkipSilenceChanged(this.enabled);

  final bool enabled;
}

final class EqualizerChanged extends PlayerEvent {
  const EqualizerChanged(this.preset, {this.bands});

  final String preset;
  final List<num>? bands;
}

/// Restores a previously saved queue metadata snapshot without auto-playing.
final class RestoreSavedQueueRequested extends PlayerEvent {
  const RestoreSavedQueueRequested();
}
