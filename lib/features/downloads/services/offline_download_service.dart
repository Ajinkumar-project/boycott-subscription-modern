import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/core/storage/offline_media_storage.dart';
import 'package:boycott_subscription/features/account/models/user_preferences.dart';
import 'package:boycott_subscription/features/downloads/models/download_models.dart';
import 'package:boycott_subscription/features/downloads/repositories/downloads_repository.dart';
import 'package:boycott_subscription/features/lyrics/repositories/lyrics_repository.dart';
import 'package:boycott_subscription/features/playback/services/local_media_validator.dart';
import 'package:dio/dio.dart';

/// Coordinates backend-backed device offline downloads using
/// [DownloadsRepository], [LyricsRepository], and [OfflineMediaStorage].
///
/// Validates server download permission, prevents concurrent duplicate
/// downloads, reports only real transport progress (`null` when unknown),
/// supports cancellation, atomically stages `.part` audio files, verifies
/// saved audio readability before completing, cleans up staging files on
/// error/cancel, and saves `.lrc`/`.txt` lyrics sidecars while treating
/// `404 LYRICS_NOT_FOUND` as non-fatal.
class OfflineDownloadCoordinator {
  OfflineDownloadCoordinator({
    required DownloadsRepository downloadsRepository,
    required LyricsRepository lyricsRepository,
    required OfflineMediaStorage offlineStorage,
    Future<bool> Function(String location)? audioReadabilityVerifier,
  }) : _downloadsRepository = downloadsRepository,
       _lyricsRepository = lyricsRepository,
       _offlineStorage = offlineStorage,
       _verifyReadable = audioReadabilityVerifier ?? isLocalAudioReadable;

  final DownloadsRepository _downloadsRepository;
  final LyricsRepository _lyricsRepository;
  final OfflineMediaStorage _offlineStorage;
  final Future<bool> Function(String location) _verifyReadable;
  final Map<String, Future<OfflineTrackRecord>> _inFlight =
      <String, Future<OfflineTrackRecord>>{};

  bool get isSupported => _offlineStorage.isSupported;

  bool get hasNativeFilesystemGuarantees =>
      _offlineStorage.hasNativeFilesystemGuarantees;

  Future<int> cleanupOrphanedStagingFiles() =>
      _offlineStorage.cleanupOrphanedStagingFiles();

  /// Queries `POST /api/downloads/resolve/` to validate download permission
  /// and retrieve backend-recommended/available qualities and normalized song
  /// metadata without starting an audio transfer.
  Future<DownloadResolveResponse> resolveDownloadOptions(
    String providerId, {
    PlaybackQuality? quality,
    CancelToken? cancelToken,
  }) {
    final normalizedId = JsonParsers.validateNonEmptyId(
      providerId,
      name: 'provider_id',
    );
    if (!_offlineStorage.isSupported) {
      throw const ConfigurationFailure(
        message: 'Offline downloads are not supported on this platform.',
        code: 'OFFLINE_STORAGE_UNSUPPORTED',
      );
    }
    return _downloadsRepository.resolveDownload(
      DownloadResolveRequest(providerId: normalizedId, quality: quality),
      cancelToken: cancelToken,
    );
  }

  /// Downloads [providerId] (plus `.lrc`/`.txt` lyrics sidecar if available)
  /// into app-managed offline storage, preventing duplicates and cleaning up
  /// partial `.part` artifacts on cancellation or failure.
  Future<OfflineTrackRecord> downloadTrack({
    required String providerId,
    PlaybackQuality? quality,
    NormalizedSong? fallbackSong,
    String? ownerUserId,
    void Function(double? progress)? onProgress,
    CancelToken? cancelToken,
  }) async {
    final normalizedId = JsonParsers.validateNonEmptyId(
      providerId,
      name: 'provider_id',
    );
    if (!_offlineStorage.isSupported) {
      throw const ConfigurationFailure(
        message: 'Offline downloads are not supported on this platform.',
        code: 'OFFLINE_STORAGE_UNSUPPORTED',
      );
    }

    if (cancelToken?.isCancelled == true) {
      throw const UnexpectedFailure(
        message: 'The download request was cancelled.',
        code: 'REQUEST_CANCELLED',
      );
    }

    final existing = await _offlineStorage.getTrack(normalizedId);
    if (existing != null) {
      final resolvedLocation =
          await _offlineStorage.resolveAudioLocation(normalizedId) ??
          existing.audioLocation;
      if (await _verifyReadable(resolvedLocation)) {
        return existing;
      }
    }

    final existingInFlight = _inFlight[normalizedId];
    if (existingInFlight != null) {
      return existingInFlight;
    }

    final future = _executeDownload(
      providerId: normalizedId,
      quality: quality,
      fallbackSong: fallbackSong,
      ownerUserId: ownerUserId,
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
    String? ownerUserId,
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
        PlaybackQuality.tryFromWire(resolution.selectedQuality) ??
        quality ??
        PlaybackQuality.tryFromWire(resolution.recommendedQuality);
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
          if (onProgress != null && cancelToken?.isCancelled != true) {
            onProgress(total > 0 ? (received / total).clamp(0.0, 1.0) : null);
          }
        },
      );

      if (cancelToken?.isCancelled == true) {
        throw const UnexpectedFailure(
          message: 'The download request was cancelled.',
          code: 'REQUEST_CANCELLED',
        );
      }

      if (audioFile.bytes.isEmpty) {
        throw const StorageFailure(
          message: 'Downloaded audio payload is empty.',
          code: 'EMPTY_DOWNLOAD_PAYLOAD',
        );
      }

      await _offlineStorage.writeStagedAudioBytes(stageHandle, audioFile.bytes);

      OfflineLyricsPayload? lyricsPayload;
      try {
        final downloadedLyrics = await _lyricsRepository.downloadSongLyrics(
          providerId,
          cancelToken: cancelToken,
        );
        if (downloadedLyrics.content.trim().isNotEmpty) {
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

      final record = await _offlineStorage.commitStagedAudio(
        stageHandle,
        metadata: OfflineTrackMetadata(
          providerId: providerId,
          title: title,
          artist: artistText,
          album: song?.album?.title,
          artworkUrl: song?.artworkUrl,
          durationSeconds: song?.durationSeconds,
          ownerUserId: ownerUserId,
          quality: resolution.selectedQuality ?? resolvedQuality?.wireValue,
          container: container,
          codec: resolution.codec,
          baseFilename: title,
          createdAt: DateTime.now().toUtc(),
        ),
        lyrics: lyricsPayload,
      );

      final verifiedLocation =
          await _offlineStorage.resolveAudioLocation(providerId) ??
          record.audioLocation;
      if (!await _verifyReadable(verifiedLocation)) {
        await _offlineStorage.deleteTrackMedia(providerId);
        throw const StorageFailure(
          message: 'Saved offline audio file failed readability verification.',
          code: 'OFFLINE_VERIFICATION_FAILED',
        );
      }

      return record;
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
