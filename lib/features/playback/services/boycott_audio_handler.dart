import 'dart:async';

import 'package:boycott_subscription/features/playback/models/queue_item.dart';
import 'package:boycott_subscription/features/playback/services/audio_playback_driver.dart';
import 'package:just_audio_background/just_audio_background.dart';

/// Centralized cross-platform audio engine handler coordinating playback on
/// top of a single [AudioPlaybackDriver] and emitting OS media metadata via
/// `just_audio_background` [MediaItem] tags where supported.
class BoycottAudioHandler {
  BoycottAudioHandler({required AudioPlaybackDriver driver}) : _driver = driver;

  final AudioPlaybackDriver _driver;
  bool _disposed = false;
  int _loadGeneration = 0;

  Stream<DriverPlaybackSnapshot> get playbackSnapshotStream =>
      _driver.playbackSnapshotStream;
  Stream<Duration> get positionStream => _driver.positionStream;
  Stream<Duration?> get durationStream => _driver.durationStream;
  Stream<Duration> get bufferedPositionStream => _driver.bufferedPositionStream;
  Stream<double> get volumeStream => _driver.volumeStream;
  Stream<DriverPlaybackError> get errorStream => _driver.errorStream;

  bool get playing => _driver.playing;
  Duration get position => _driver.position;
  Duration? get duration => _driver.duration;
  bool get isDisposed => _disposed;

  /// Builds a sanitized [MediaItem] descriptor for notification / lock-screen /
  /// media controls without exposing signed stream URLs.
  static MediaItem buildMediaItem(QueueItem item) {
    Uri? artUri;
    final rawArt = item.artworkUrl?.trim();
    if (rawArt != null && rawArt.isNotEmpty) {
      final parsed = Uri.tryParse(rawArt);
      if (parsed != null &&
          (parsed.scheme == 'http' || parsed.scheme == 'https')) {
        artUri = parsed;
      }
    }

    return MediaItem(
      id: item.providerId.isNotEmpty ? item.providerId : item.id,
      title: item.title,
      artist: item.artistDisplay.isNotEmpty ? item.artistDisplay : null,
      album: item.albumTitle,
      duration: item.metadataDuration,
      artUri: artUri,
      extras: <String, dynamic>{
        'source_type': item.sourceType.name,
        if (item.sourceContext != null) 'source_context': item.sourceContext,
      },
    );
  }

  /// Immediately halts the active track and invalidates any in-flight load
  /// generation so superseded audio never keeps playing during resolution or
  /// buffering of a newly requested track.
  Future<void> haltForTrackChange() async {
    if (_disposed) return;
    _loadGeneration++;
    try {
      await _driver.stop();
    } on DriverPlaybackError catch (e) {
      if (!e.isInterrupted) {
        rethrow;
      }
    }
  }

  /// Loads [sourceUri] for [item] into the underlying single player.
  ///
  /// Uses a monotonically increasing generation counter so superseded loads
  /// can be detected cleanly without starting stale playback. Returns `true`
  /// if this load remained current upon completion, or `false` if superseded
  /// or interrupted.
  Future<bool> loadTrack(
    QueueItem item,
    Uri sourceUri, {
    Duration initialPosition = Duration.zero,
    bool autoPlay = true,
    bool Function()? shouldAutoPlay,
  }) async {
    if (_disposed) return false;
    final generation = ++_loadGeneration;
    final mediaItem = buildMediaItem(item);

    try {
      await _driver.stop();
    } on DriverPlaybackError catch (e) {
      if (!e.isInterrupted) rethrow;
    }
    if (_disposed || generation != _loadGeneration) {
      return false;
    }

    try {
      await _driver.setAudioSource(
        uri: sourceUri,
        mediaItem: mediaItem,
        initialPosition: initialPosition,
        preload: true,
      );
    } on DriverPlaybackError catch (e) {
      if (e.isInterrupted || generation != _loadGeneration) {
        return false;
      }
      rethrow;
    }

    if (_disposed || generation != _loadGeneration) {
      return false;
    }

    final allowAutoPlay = autoPlay && (shouldAutoPlay?.call() ?? true);
    if (allowAutoPlay) {
      await _driver.play();
    }

    return !_disposed && generation == _loadGeneration;
  }

  Future<void> play() async {
    if (_disposed) return;
    await _driver.play();
  }

  Future<void> pause() async {
    if (_disposed) return;
    await _driver.pause();
  }

  Future<void> stop() async {
    if (_disposed) return;
    _loadGeneration++;
    await _driver.stop();
  }

  Future<void> seek(Duration position) async {
    if (_disposed) return;
    final target = position < Duration.zero ? Duration.zero : position;
    await _driver.seek(target);
  }

  Future<void> setVolume(double volume) async {
    if (_disposed) return;
    await _driver.setVolume(volume.clamp(0.0, 1.0));
  }

  Future<void> setSkipSilence(bool enabled) async {
    if (_disposed) return;
    await _driver.setSkipSilence(enabled);
  }

  Future<void> setEqualizerPreset(String preset, {List<num>? bands}) async {
    if (_disposed) return;
    await _driver.setEqualizerPreset(preset, bands: bands);
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _loadGeneration++;
    await _driver.dispose();
  }
}
