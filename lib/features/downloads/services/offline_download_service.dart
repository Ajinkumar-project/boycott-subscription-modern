import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/core/storage/offline_media_storage.dart';
import 'package:boycott_subscription/features/account/models/user_preferences.dart';
import 'package:boycott_subscription/features/downloads/models/download_models.dart';
import 'package:boycott_subscription/features/downloads/repositories/downloads_repository.dart';
import 'package:boycott_subscription/features/lyrics/repositories/lyrics_repository.dart';
import 'package:dio/dio.dart';

/// Coordinates backend-backed device offline downloads using
/// [DownloadsRepository], [LyricsRepository], and [OfflineMediaStorage].
///
/// Handles permission checks, duplicate avoidance, progress reporting,
/// cancellation, atomic staging/cleanup, non-fatal missing-lyrics sidecars,
/// renaming, deletion, and offline playback location resolution.
class OfflineDownloadCoordinator {
  OfflineDownloadCoordinator({
    required DownloadsRepository downloadsRepository,
    required LyricsRepository lyricsRepository,
    required OfflineMediaStorage offlineStorage,
  }) : _downloadsRepository = downloadsRepository,
       _lyricsRepository = lyricsRepository,
       _offlineStorage = offlineStorage;

  final DownloadsRepository _downloadsRepository;
  final LyricsRepository _lyricsRepository;
  final OfflineMediaStorage _offlineStorage;
  final Map<String, Future<OfflineTrackRecord>> _inFlight =
      <String, Future<OfflineTrackRecord>>{};

  /// Downloads [providerId] (plus `.lrc`/`.txt` lyrics sidecar if available)
  /// into app-managed offline storage, preventing duplicates and cleaning up
  /// partial `.part` artifacts on cancellation or failure.
  Future<OfflineTrackRecord> downloadTrack({
    required String providerId,
    PlaybackQuality? quality,
    NormalizedSong? fallbackSong,
    void Function(double? progress)? onProgress,
    CancelToken? cancelToken,
  }) async {
    final normalizedId = JsonParsers.validateNonEmptyId(
      providerId,
      name: 'provider_id',
    );

    final existing = await _offlineStorage.getTrack(normalizedId);
    if (existing != null) {
      return existing;
    }

    final existingInFlight = _inFlight[normalizedId];
    if (existingInFlight != null) {
      return existingInFlight;
    }

    final future = _executeDownload(
      providerId: normalizedId,
      quality: quality,
      fallbackSong: fallbackSong,
      onProgress: onProgress,
      cancelToken: cancelToken,
    );
    _inFlight[normalizedId] = future;
    try {
      return await future;
    } finally {
      _inFlight.remove(normalizedId);
    }
  }

  Future<OfflineTrackRecord> _executeDownload({
    required String providerId,
    PlaybackQuality? quality,
    NormalizedSong? fallbackSong,
    void Function(double? progress)? onProgress,
    CancelToken? cancelToken,
  }) async {
    final resolution = await _downloadsRepository.resolveDownload(
      DownloadResolveRequest(providerId: providerId, quality: quality),
      cancelToken: cancelToken,
    );

    if (!resolution.permitted) {
      throw const AuthorizationFailure(
        message: 'Downloading is not permitted for this account or track.',
        code: 'DOWNLOAD_NOT_PERMITTED',
        statusCode: 403,
      );
    }

    final resolvedQuality =
        PlaybackQuality.tryFromWire(resolution.selectedQuality) ?? quality;
    final container = resolution.container ?? 'm4a';
    final song = resolution.song ?? fallbackSong;
    final stageHandle = await _offlineStorage.beginStagedAudio(
      providerId,
      extension: container,
    );

    try {
      final audioFile = await _downloadsRepository.downloadDirectAudio(
        providerId,
        quality: resolvedQuality,
        cancelToken: cancelToken,
        onReceiveProgress: (received, total) {
          if (onProgress != null) {
            onProgress(total > 0 ? received / total : null);
          }
        },
      );

      await _offlineStorage.writeStagedAudioBytes(stageHandle, audioFile.bytes);

      OfflineLyricsPayload? lyricsPayload;
      try {
        final downloadedLyrics = await _lyricsRepository.downloadSongLyrics(
          providerId,
          cancelToken: cancelToken,
        );
        if (downloadedLyrics.content.isNotEmpty) {
          final format =
              OfflineLyricsFormat.tryParse(downloadedLyrics.format) ??
              OfflineLyricsFormat.txt;
          lyricsPayload = OfflineLyricsPayload(
            content: downloadedLyrics.content,
            format: format,
            filename: downloadedLyrics.filename,
          );
        }
      } on NotFoundFailure {
        // 404 LYRICS_NOT_FOUND skips the sidecar gracefully; audio download continues.
      }

      final title = song?.title.isNotEmpty == true
          ? song!.title
          : (audioFile.filename?.replaceAll(RegExp(r'\.[^.]+$'), '') ??
                providerId);
      final artistText = song != null && song.artists.isNotEmpty
          ? song.artists.map((a) => a.name).join(', ')
          : null;

      return await _offlineStorage.commitStagedAudio(
        stageHandle,
        metadata: OfflineTrackMetadata(
          providerId: providerId,
          title: title,
          artist: artistText,
          album: song?.album?.title,
          quality: resolution.selectedQuality ?? resolvedQuality?.wireValue,
          container: container,
          codec: resolution.codec,
          baseFilename: title,
          createdAt: DateTime.now().toUtc(),
        ),
        lyrics: lyricsPayload,
      );
    } catch (_) {
      await _offlineStorage.abortStagedAudio(stageHandle);
      rethrow;
    }
  }

  Future<String?> resolvePlaybackLocation(
    String providerId, {
    String? fallbackTitle,
  }) async {
    final byId = await _offlineStorage.resolveAudioLocation(providerId);
    if (byId != null) {
      return byId;
    }
    if (fallbackTitle != null && fallbackTitle.trim().isNotEmpty) {
      return _offlineStorage.resolveAudioLocationByTitle(fallbackTitle);
    }
    return null;
  }

  Future<String?> readLyrics(String providerId) =>
      _offlineStorage.readLyrics(providerId);

  Future<List<OfflineTrackRecord>> listOfflineTracks() =>
      _offlineStorage.listTracks();

  Future<OfflineTrackRecord> renameOfflineTrack(
    String providerId,
    String newTitle, {
    int? serverDownloadId,
  }) async {
    if (serverDownloadId != null) {
      await _downloadsRepository.renameServerDownload(
        serverDownloadId,
        name: newTitle,
      );
    }
    return _offlineStorage.renameTrack(providerId, newTitle);
  }

  Future<void> deleteOfflineTrack(
    String providerId, {
    int? serverDownloadId,
  }) async {
    if (serverDownloadId != null) {
      await _downloadsRepository.deleteServerDownload(serverDownloadId);
    }
    await _offlineStorage.deleteTrackMedia(providerId);
  }

  Future<int> computeTotalSizeBytes() =>
      _offlineStorage.computeTotalSizeBytes();
}
