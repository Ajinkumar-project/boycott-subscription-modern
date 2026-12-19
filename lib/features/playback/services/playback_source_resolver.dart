import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/core/storage/offline_media_storage.dart';
import 'package:boycott_subscription/features/account/models/user_preferences.dart';
import 'package:boycott_subscription/features/playback/models/playback_models.dart';
import 'package:boycott_subscription/features/playback/models/queue_item.dart';
import 'package:boycott_subscription/features/playback/repositories/playback_repository.dart';
import 'package:boycott_subscription/features/playback/services/local_media_validator.dart';
import 'package:dio/dio.dart';

/// Resolved playback source ready for [BoycottAudioHandler.loadTrack].
class ResolvedPlaybackSource {
  const ResolvedPlaybackSource({
    required this.sourceUri,
    required this.sourceType,
    this.localAudioLocation,
    this.remoteResolution,
    this.effectiveQuality,
    this.resolvedAt,
    this.fellBackFromUnreadableOffline = false,
  });

  final Uri sourceUri;
  final PlaybackSourceType sourceType;
  final String? localAudioLocation;
  final PlaybackResolution? remoteResolution;
  final String? effectiveQuality;
  final DateTime? resolvedAt;

  /// `true` when an offline copy was found in storage metadata or legacy
  /// lookup, failed readability validation, and gracefully fell back to remote
  /// resolution without deleting user files.
  final bool fellBackFromUnreadableOffline;

  bool get isOffline => sourceType == PlaybackSourceType.offline;
}

/// Resolves playback sources local-first via [OfflineMediaStorage], falling back
/// non-destructively to [PlaybackRepository.resolveStream] for signed `?st=`
/// streams.
class PlaybackSourceResolver {
  PlaybackSourceResolver({
    required OfflineMediaStorage offlineStorage,
    required PlaybackRepository playbackRepository,
    DateTime Function()? clock,
  }) : _offlineStorage = offlineStorage,
       _playbackRepository = playbackRepository,
       _clock = clock ?? DateTime.now;

  final OfflineMediaStorage _offlineStorage;
  final PlaybackRepository _playbackRepository;
  final DateTime Function() _clock;

  /// Resolves [item] for playback.
  ///
  /// When [forceRemoteRefresh] is `false` (default), checks offline media first
  /// (by `providerId`, then by title), verifies readability without deleting
  /// unreadable/corrupt local copies, and returns local playback with zero
  /// network calls. Otherwise resolves remotely via Django
  /// `POST /api/playback/resolve/`, preserving `stream_url` and `?st=`
  /// parameters verbatim.
  Future<ResolvedPlaybackSource> resolve(
    QueueItem item, {
    PlaybackQuality? quality,
    bool forceRemoteRefresh = false,
    PlaybackResolveMode mode = PlaybackResolveMode.play,
    CancelToken? cancelToken,
  }) async {
    var fellBackFromCorruptOffline = false;

    if (!forceRemoteRefresh) {
      final offlineCandidate = await _tryResolveReadableOffline(item);
      if (offlineCandidate != null) {
        return offlineCandidate;
      }
      fellBackFromCorruptOffline = await _hadUnreadableOfflineCandidate(item);
    }

    final providerId = item.providerId.trim().isNotEmpty
        ? item.providerId.trim()
        : item.song.effectiveProviderId;
    if (providerId.isEmpty) {
      throw const ValidationFailure(
        message: 'Track provider_id is missing for stream resolution.',
        code: 'VALIDATION_ERROR',
        statusCode: 400,
      );
    }

    final resolution = await _playbackRepository.resolveStream(
      PlaybackResolveRequest(
        providerId: providerId,
        quality: quality ?? item.selectedQuality,
        mode: mode,
      ),
      cancelToken: cancelToken,
    );

    final streamUri =
        resolution.resolvedStreamUri ??
        _playbackRepository.resolveStreamUri(resolution.streamUrl);

    return ResolvedPlaybackSource(
      sourceUri: streamUri,
      sourceType: PlaybackSourceType.remote,
      remoteResolution: resolution,
      effectiveQuality: resolution.selectedQuality ?? quality?.wireValue,
      resolvedAt: _clock().toUtc(),
      fellBackFromUnreadableOffline: fellBackFromCorruptOffline,
    );
  }

  /// Explicitly re-resolves a remote signed `?st=` stream URL (for example on
  /// HTTP 401 ticket expiration or after >900s pause).
  Future<ResolvedPlaybackSource> refreshRemoteTicket(
    QueueItem item, {
    PlaybackQuality? quality,
    CancelToken? cancelToken,
  }) {
    return resolve(
      item,
      quality: quality,
      forceRemoteRefresh: true,
      cancelToken: cancelToken,
    );
  }

  /// Best-effort next-track pre-resolution using `PlaybackResolveMode.preload`.
  ///
  /// Checks offline storage first so offline tracks trigger zero network
  /// requests, and returns `null` rather than throwing on transient errors.
  Future<ResolvedPlaybackSource?> preload(
    QueueItem item, {
    PlaybackQuality? quality,
    CancelToken? cancelToken,
  }) async {
    try {
      final offlineCandidate = await _tryResolveReadableOffline(item);
      if (offlineCandidate != null) {
        return offlineCandidate;
      }

      final providerId = item.providerId.trim().isNotEmpty
          ? item.providerId.trim()
          : item.song.effectiveProviderId;
      if (providerId.isEmpty) {
        return null;
      }

      final resolution = await _playbackRepository.resolveStream(
        PlaybackResolveRequest(
          providerId: providerId,
          quality: quality ?? item.selectedQuality,
          mode: PlaybackResolveMode.preload,
        ),
        cancelToken: cancelToken,
      );

      final streamUri =
          resolution.resolvedStreamUri ??
          _playbackRepository.resolveStreamUri(resolution.streamUrl);

      return ResolvedPlaybackSource(
        sourceUri: streamUri,
        sourceType: PlaybackSourceType.remote,
        remoteResolution: resolution,
        effectiveQuality: resolution.selectedQuality ?? quality?.wireValue,
        resolvedAt: _clock().toUtc(),
      );
    } catch (_) {
      return null;
    }
  }

  Future<ResolvedPlaybackSource?> _tryResolveReadableOffline(
    QueueItem item,
  ) async {
    final providerId = item.providerId.trim();
    OfflineTrackRecord? record;
    String? candidateLocation;

    if (providerId.isNotEmpty) {
      record = await _offlineStorage.getTrack(providerId);
      candidateLocation =
          record?.audioLocation ??
          await _offlineStorage.resolveAudioLocation(providerId);
    }

    if ((candidateLocation == null || candidateLocation.isEmpty) &&
        item.title.trim().isNotEmpty) {
      candidateLocation = await _offlineStorage.resolveAudioLocationByTitle(
        item.title,
      );
    }

    if (candidateLocation == null || candidateLocation.trim().isEmpty) {
      return null;
    }

    // On Web, `resolveAudioLocation` returns a `data:` URI while `record` holds
    // `indexeddb://...`. Prefer resolved playable URI when reading IndexedDB!
    if (candidateLocation.startsWith('indexeddb://') && providerId.isNotEmpty) {
      final resolvedWebUri = await _offlineStorage.resolveAudioLocation(
        providerId,
      );
      if (resolvedWebUri != null && resolvedWebUri.isNotEmpty) {
        candidateLocation = resolvedWebUri;
      }
    }

    final readable = await isLocalAudioReadable(candidateLocation);
    if (!readable) {
      // Do NOT auto-delete unreadable or corrupt offline files.
      return null;
    }

    return ResolvedPlaybackSource(
      sourceUri: toPlayableLocalUri(candidateLocation),
      sourceType: PlaybackSourceType.offline,
      localAudioLocation: candidateLocation,
      effectiveQuality: record?.quality ?? item.selectedQuality?.wireValue,
      resolvedAt: _clock().toUtc(),
    );
  }

  Future<bool> _hadUnreadableOfflineCandidate(QueueItem item) async {
    final providerId = item.providerId.trim();
    if (providerId.isNotEmpty) {
      final existing = await _offlineStorage.getTrack(providerId);
      if (existing != null) {
        return true;
      }
    }
    if (item.title.trim().isNotEmpty) {
      final byTitle = await _offlineStorage.resolveAudioLocationByTitle(
        item.title,
      );
      if (byTitle != null) {
        return true;
      }
    }
    return false;
  }
}

/// Helper to build a hydrated [NormalizedSong] merged with fresh resolution
/// metadata without losing existing fields.
NormalizedSong mergeSongFromResolution(
  NormalizedSong original,
  PlaybackResolution? resolution,
) {
  final resolved = resolution?.song;
  if (resolved == null) {
    return original;
  }
  return resolved;
}
