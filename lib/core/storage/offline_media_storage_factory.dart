import 'package:boycott_subscription/core/platform/platform_capabilities.dart';
import 'package:boycott_subscription/core/storage/offline_media_storage.dart';

import 'offline_media_storage_web.dart'
    if (dart.library.io) 'offline_media_storage_io.dart'
    as impl;
import 'offline_media_storage_web.dart' show WebOfflineMediaStorage;

/// Creates the platform-appropriate [OfflineMediaStorage] strategy for
/// [capabilities].
OfflineMediaStorage createOfflineMediaStorage(
  PlatformCapabilities capabilities, {
  String? nativeBaseDirectoryPath,
  List<String> legacyDirectories = const <String>[
    '/storage/emulated/0/Download/Boycott Music',
  ],
}) {
  if (capabilities.isWeb) {
    return WebOfflineMediaStorage();
  }
  return impl.createPlatformOfflineMediaStorage(
    nativeBaseDirectoryPath: nativeBaseDirectoryPath,
    legacyDirectories: legacyDirectories,
  );
}
