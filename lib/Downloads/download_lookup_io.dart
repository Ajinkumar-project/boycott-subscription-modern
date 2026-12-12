import 'package:boycott_subscription/app/di/injection.dart';
import 'package:boycott_subscription/core/storage/offline_media_storage.dart';
import 'package:boycott_subscription/core/storage/offline_media_storage_io.dart';

Future<bool?> isTrackDownloadedLocally(
  String title, {
  String? providerId,
  OfflineMediaStorage? storage,
}) async {
  final resolved =
      storage ??
      (sl.isRegistered<OfflineMediaStorage>()
          ? sl<OfflineMediaStorage>()
          : NativeOfflineMediaStorage());

  if (providerId != null && providerId.trim().isNotEmpty) {
    if (await resolved.hasAudio(providerId.trim())) {
      return true;
    }
  }
  return resolved.hasTrackByTitle(title);
}
