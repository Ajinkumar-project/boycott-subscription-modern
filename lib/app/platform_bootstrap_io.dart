import 'package:boycott_subscription/core/platform/platform_capabilities.dart';
import 'package:flutter_taglib/flutter_taglib.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:media_store_plus/media_store_plus.dart';

/// App-owned Android media playback notification channel configuration.
const String kAndroidNotificationChannelId =
    'com.example.boycott_subscription.channel.audio';
const String kAndroidNotificationChannelName = 'Boycott Sub Playback';
const String kAndroidNotificationChannelDescription =
    'Media playback controls for Boycott Sub';

bool _mediaStoreInitialized = false;
bool _backgroundAudioInitialized = false;

Future<void> initializeNativePlatformServices(
  PlatformCapabilities capabilities,
) async {
  if (capabilities.supportsMetadataGodTagging) {
    // Probes availability of the bundled native TagLib library at startup.
    TagLibFile.isSupported;
  }

  if (capabilities.supportsMediaStoreExport && !_mediaStoreInitialized) {
    await MediaStore.ensureInitialized();
    MediaStore.appFolder = 'Boycott Music';
    _mediaStoreInitialized = true;
  }

  if (capabilities.supportsMobileBackgroundAudioPlugin &&
      !_backgroundAudioInitialized) {
    await JustAudioBackground.init(
      androidNotificationChannelId: kAndroidNotificationChannelId,
      androidNotificationChannelName: kAndroidNotificationChannelName,
      androidNotificationChannelDescription:
          kAndroidNotificationChannelDescription,
      androidNotificationIcon: 'mipmap/ic_launcher',
      androidNotificationOngoing: true,
      androidStopForegroundOnPause: true,
    );
    _backgroundAudioInitialized = true;
  }
}
