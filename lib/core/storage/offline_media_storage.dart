/// Supported sidecar lyrics file formats aligned with
/// `GET /api/songs/<id>/lyrics/download/` and `/api/downloads/<id>/lyrics/`.
enum OfflineLyricsFormat {
  lrc,
  txt,
}

/// Capability-neutral descriptor for locally persisted offline audio and lyrics.
class OfflineTrackRecord {
  const OfflineTrackRecord({
    required this.providerId,
    required this.title,
    required this.audioLocation,
    this.lyricsLocation,
    this.lyricsFormat,
    this.quality,
    this.fileSizeBytes = 0,
  });

  /// Canonical upstream provider ID (e.g. `dRAtNrGk`).
  final String providerId;
  final String title;

  /// Platform-specific playback URI or file path (filesystem path on native,
  /// Blob/object reference on Web).
  final String audioLocation;
  final String? lyricsLocation;
  final OfflineLyricsFormat? lyricsFormat;
  final String? quality;
  final int fileSizeBytes;
}

/// Boundary for storing and resolving local offline audio files and lyrics
/// sidecars across native filesystems and Web browser storage.
///
/// Concrete download pipelines and local indexing belong to later phases.
abstract interface class OfflineMediaStorage {
  bool get isSupported;

  Future<bool> hasAudio(String providerId);
  Future<String?> resolveAudioLocation(String providerId);
  Future<String?> readLyrics(String providerId);
  Future<List<OfflineTrackRecord>> listTracks();
  Future<void> deleteTrackMedia(String providerId);
  Future<int> computeTotalSizeBytes();
}
