import 'package:boycott_subscription/core/storage/download_destination.dart';
import 'package:boycott_subscription/core/storage/offline_media_storage.dart';

/// Scoped-storage folder name inside the device's public Music directory.
const String kPublicMusicExportFolder = kDefaultDownloadMusicFolder;

/// Relative public MediaStore export directory for exported audio files.
const String kPublicMusicExportRelativePath = kDefaultDownloadRelativePath;

/// Outcome of exporting an offline-saved track and optional `.lrc` sidecar to
/// Android public shared storage (`Music/Boycott Sub/` or a user-picked SAF
/// folder) without modifying or deleting the app-private offline copy.
class PublicMediaExportResult {
  const PublicMediaExportResult({
    required this.providerId,
    required this.audioFilename,
    required this.audioRelativePath,
    required this.audioUri,
    this.alreadyExported = false,
    this.cancelled = false,
    this.lyricsExported = false,
    this.lyricsFilename,
    this.lyricsRelativePath,
    this.lyricsUri,
    this.lyricsWarning,
  });

  final String providerId;
  final String audioFilename;
  final String audioRelativePath;
  final String audioUri;
  final bool alreadyExported;
  final bool cancelled;
  final bool lyricsExported;
  final String? lyricsFilename;
  final String? lyricsRelativePath;
  final String? lyricsUri;
  final String? lyricsWarning;
}

/// Platform boundary for exporting app-private offline audio and matching `.lrc`
/// sidecars into public shared music storage (`Music/Boycott Sub/` on Android)
/// or a user-selected Storage Access Framework directory.
abstract interface class PublicMediaExporter {
  bool get isSupported;
  bool get supportsCustomDestinationPicker;
  String get targetRelativePath;

  Future<DownloadDestination?> pickDownloadFolder();

  Future<bool> hasPersistedFolderAccess(String treeUri);

  Future<PublicMediaExportResult> exportTrackToDestination(
    OfflineTrackRecord record, {
    required DownloadDestination destination,
  });

  Future<PublicMediaExportResult> exportTrack(OfflineTrackRecord record);

  Future<PublicMediaExportResult> exportTrackToUserFolder(
    OfflineTrackRecord record,
  );

  Future<PublicMediaExportResult> exportLyricsToUserFolder(
    OfflineTrackRecord record,
  );
}
