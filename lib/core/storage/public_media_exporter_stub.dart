import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/platform/platform_capabilities.dart';
import 'package:boycott_subscription/core/storage/download_destination.dart';
import 'package:boycott_subscription/core/storage/offline_media_storage.dart';
import 'package:boycott_subscription/core/storage/public_media_exporter.dart';

/// Web/unsupported stub implementation with zero `dart:io` imports.
class UnsupportedPublicMediaExporter implements PublicMediaExporter {
  const UnsupportedPublicMediaExporter();

  @override
  bool get isSupported => false;

  @override
  bool get supportsCustomDestinationPicker => false;

  @override
  String get targetRelativePath => kPublicMusicExportRelativePath;

  @override
  Future<DownloadDestination?> pickDownloadFolder() async {
    throw const ConfigurationFailure(
      message: 'Choosing a download folder is only supported on Android.',
      code: 'PUBLIC_EXPORT_UNSUPPORTED',
    );
  }

  @override
  Future<bool> hasPersistedFolderAccess(String treeUri) async => false;

  @override
  Future<PublicMediaExportResult> exportTrackToDestination(
    OfflineTrackRecord record, {
    required DownloadDestination destination,
  }) async {
    throw const ConfigurationFailure(
      message: 'Public Music export is only supported on Android.',
      code: 'PUBLIC_EXPORT_UNSUPPORTED',
    );
  }

  @override
  Future<PublicMediaExportResult> exportTrack(OfflineTrackRecord record) async {
    throw const ConfigurationFailure(
      message: 'Public Music export is only supported on Android.',
      code: 'PUBLIC_EXPORT_UNSUPPORTED',
    );
  }

  @override
  Future<PublicMediaExportResult> exportTrackToUserFolder(
    OfflineTrackRecord record,
  ) async {
    throw const ConfigurationFailure(
      message: 'Choosing an export folder is only supported on Android.',
      code: 'PUBLIC_EXPORT_UNSUPPORTED',
    );
  }

  @override
  Future<PublicMediaExportResult> exportLyricsToUserFolder(
    OfflineTrackRecord record,
  ) async {
    throw const ConfigurationFailure(
      message: 'Exporting lyrics to a folder is only supported on Android.',
      code: 'PUBLIC_EXPORT_UNSUPPORTED',
    );
  }
}

PublicMediaExporter createPlatformPublicMediaExporter({
  required OfflineMediaStorage offlineStorage,
  required PlatformCapabilities capabilities,
}) {
  return const UnsupportedPublicMediaExporter();
}
