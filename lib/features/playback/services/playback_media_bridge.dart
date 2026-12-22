import 'package:boycott_subscription/features/playback/bloc/player_state.dart';

/// Callbacks dispatched from native OS media notification / lock-screen /
/// headset controls into `PlayerBloc`.
class PlaybackMediaCallbacks {
  const PlaybackMediaCallbacks({
    required this.onPlay,
    required this.onPause,
    required this.onStop,
    required this.onSeek,
    required this.onSkipToNext,
    required this.onSkipToPrevious,
  });

  final void Function() onPlay;
  final void Function() onPause;
  final void Function() onStop;
  final void Function(Duration position) onSeek;
  final void Function() onSkipToNext;
  final void Function() onSkipToPrevious;
}

/// Platform-neutral bridge synchronizing `PlayerBloc` state with an OS media
/// session (Android MediaSession notification/lock-screen controls) without
/// importing `dart:io` or `audio_service` on Web or tests.
abstract interface class PlaybackMediaBridge {
  void bindCallbacks(PlaybackMediaCallbacks callbacks);
  void unbindCallbacks();
  void syncState(PlayerState state);
}

/// Default no-op media bridge used on Web, desktop, and unit tests.
class NoOpPlaybackMediaBridge implements PlaybackMediaBridge {
  const NoOpPlaybackMediaBridge();

  @override
  void bindCallbacks(PlaybackMediaCallbacks callbacks) {}

  @override
  void unbindCallbacks() {}

  @override
  void syncState(PlayerState state) {}
}
