import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:boycott_subscription/features/playback/bloc/player_state.dart';
import 'package:boycott_subscription/features/playback/models/queue_item.dart';
import 'package:boycott_subscription/features/playback/services/boycott_audio_handler.dart';
import 'package:boycott_subscription/features/playback/services/playback_media_bridge.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

/// Queue-aware `audio_service` handler backing Android media notifications and
/// lock-screen/headset transport controls.
///
/// Mirrors `PlayerBloc` state into `playbackState`, `queue`, and `mediaItem` so
/// Previous, Play/Pause, Next, and Stop always match the actual queue and live
/// playback state (never derived from `just_audio`'s single-item playlist).
class BoycottMediaAudioHandler extends BaseAudioHandler
    with SeekHandler
    implements PlaybackMediaBridge {
  BoycottMediaAudioHandler({Future<Uri?> Function()? fallbackArtworkResolver})
    : _fallbackArtworkResolver = fallbackArtworkResolver;

  static const String _fallbackAssetPath = 'assets/icon/app logo.jpg';
  static const String _fallbackCacheFilename = 'boycott_sub_logo_art.jpg';

  final Future<Uri?> Function()? _fallbackArtworkResolver;

  PlaybackMediaCallbacks? _callbacks;
  Uri? _cachedFallbackArtUri;
  Future<Uri?>? _fallbackArtLoad;
  List<String> _lastQueueSignature = const <String>[];
  String? _lastMediaItemKey;
  int _artResolveEpoch = 0;

  @override
  void bindCallbacks(PlaybackMediaCallbacks callbacks) {
    _callbacks = callbacks;
  }

  @override
  void unbindCallbacks() {
    _callbacks = null;
  }

  @override
  void syncState(PlayerState state) {
    final activeQueue = state.queue;
    final signature = activeQueue
        .map((item) => '${item.providerId}|${item.title}|${item.artworkUrl}')
        .toList(growable: false);

    if (!_listEquals(signature, _lastQueueSignature)) {
      _lastQueueSignature = signature;
      queue.add(
        activeQueue.map(_toMediaItemWithDefaults).toList(growable: false),
      );
    }

    final track = state.currentTrack;
    if (track == null) {
      _lastMediaItemKey = null;
      _artResolveEpoch++;
      mediaItem.add(null);
      playbackState.add(
        playbackState.value.copyWith(
          controls: const <MediaControl>[],
          systemActions: const <MediaAction>{},
          androidCompactActionIndices: const <int>[],
          processingState: AudioProcessingState.idle,
          playing: false,
          updatePosition: Duration.zero,
          bufferedPosition: Duration.zero,
          queueIndex: null,
        ),
      );
      return;
    }

    final baseItem = _toMediaItemWithDefaults(
      track,
      durationOverride: state.duration > Duration.zero ? state.duration : null,
    );
    final itemKey =
        '${baseItem.id}|${baseItem.title}|${baseItem.artist}|'
        '${baseItem.album}|${baseItem.artUri}|${baseItem.duration}';

    if (itemKey != _lastMediaItemKey) {
      _lastMediaItemKey = itemKey;
      final epoch = ++_artResolveEpoch;
      final resolvedItem =
          baseItem.artUri == null && _cachedFallbackArtUri != null
          ? baseItem.copyWith(artUri: _cachedFallbackArtUri)
          : baseItem;
      mediaItem.add(resolvedItem);

      if (resolvedItem.artUri == null) {
        unawaited(_attachFallbackArtwork(baseItem, epoch));
      }
    }

    final isBuffering =
        state.status == PlaybackStatus.loading ||
        state.status == PlaybackStatus.buffering ||
        state.isResolvingSource;

    final processingState = switch (state.status) {
      PlaybackStatus.idle => AudioProcessingState.idle,
      PlaybackStatus.loading => AudioProcessingState.loading,
      PlaybackStatus.buffering => AudioProcessingState.buffering,
      PlaybackStatus.playing => AudioProcessingState.ready,
      PlaybackStatus.paused => AudioProcessingState.ready,
      PlaybackStatus.completed => AudioProcessingState.completed,
      PlaybackStatus.error => AudioProcessingState.error,
    };

    final showPause =
        state.isPlaying ||
        (state.isResolvingSource && state.status != PlaybackStatus.paused);

    final controls = <MediaControl>[
      MediaControl.skipToPrevious,
      showPause ? MediaControl.pause : MediaControl.play,
      MediaControl.skipToNext,
      MediaControl.stop,
    ];

    final systemActions = <MediaAction>{
      MediaAction.seek,
      MediaAction.seekForward,
      MediaAction.seekBackward,
      MediaAction.play,
      MediaAction.pause,
      MediaAction.playPause,
      MediaAction.stop,
      if (activeQueue.isNotEmpty) MediaAction.skipToNext,
      if (activeQueue.isNotEmpty) MediaAction.skipToPrevious,
    };

    playbackState.add(
      playbackState.value.copyWith(
        controls: controls,
        systemActions: systemActions,
        androidCompactActionIndices: const <int>[0, 1, 2],
        processingState:
            isBuffering && processingState == AudioProcessingState.ready
            ? AudioProcessingState.buffering
            : processingState,
        playing: state.isPlaying,
        updatePosition: state.clampedPosition,
        bufferedPosition: state.bufferedPosition,
        speed: state.isPlaying ? 1.0 : 0.0,
        queueIndex: state.currentIndex,
      ),
    );
  }

  MediaItem _toMediaItemWithDefaults(
    QueueItem item, {
    Duration? durationOverride,
  }) {
    final sanitized = BoycottAudioHandler.buildMediaItem(item);
    final artist = (sanitized.artist?.trim().isNotEmpty ?? false)
        ? sanitized.artist!.trim()
        : 'Unknown Artist';
    final album = (sanitized.album?.trim().isNotEmpty ?? false)
        ? sanitized.album!.trim()
        : 'Boycott Sub';
    return sanitized.copyWith(
      artist: artist,
      album: album,
      duration: durationOverride ?? sanitized.duration,
    );
  }

  Future<void> _attachFallbackArtwork(MediaItem baseItem, int epoch) async {
    final fallbackUri = await _ensureFallbackArtworkUri();
    if (fallbackUri == null || epoch != _artResolveEpoch) {
      return;
    }
    mediaItem.add(baseItem.copyWith(artUri: fallbackUri));
  }

  Future<Uri?> _ensureFallbackArtworkUri() async {
    if (_cachedFallbackArtUri != null) {
      return _cachedFallbackArtUri;
    }
    if (_fallbackArtLoad != null) {
      return _fallbackArtLoad;
    }
    final loader = () async {
      try {
        final uri = _fallbackArtworkResolver != null
            ? await _fallbackArtworkResolver()
            : await _copyAssetLogoToCache();
        _cachedFallbackArtUri = uri;
        return uri;
      } catch (_) {
        return null;
      } finally {
        _fallbackArtLoad = null;
      }
    }();
    _fallbackArtLoad = loader;
    return loader;
  }

  static Future<Uri?> _copyAssetLogoToCache() async {
    final cacheDir = await getTemporaryDirectory();
    final target = File('${cacheDir.path}/$_fallbackCacheFilename');
    if (await target.exists() && await target.length() > 0) {
      return Uri.file(target.path);
    }
    final data = await rootBundle.load(_fallbackAssetPath);
    await target.writeAsBytes(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      flush: true,
    );
    return Uri.file(target.path);
  }

  static bool _listEquals(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  Future<void> play() async {
    _callbacks?.onPlay();
  }

  @override
  Future<void> pause() async {
    _callbacks?.onPause();
  }

  @override
  Future<void> stop() async {
    _callbacks?.onStop();
  }

  @override
  Future<void> seek(Duration position) async {
    _callbacks?.onSeek(position);
  }

  @override
  Future<void> skipToNext() async {
    _callbacks?.onSkipToNext();
  }

  @override
  Future<void> skipToPrevious() async {
    _callbacks?.onSkipToPrevious();
  }
}
