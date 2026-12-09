import 'package:boycott_subscription/core/platform/platform_capabilities.dart';
import 'package:flutter_taglib/flutter_taglib.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:media_store_plus/media_store_plus.dart';

Future<void> initializeNativePlatformServices(
  PlatformCapabilities capabilities,
) async {
  if (capabilities.supportsMetadataGodTagging) {
    // Probes availability of the bundled native TagLib library at startup.
    TagLibFile.isSupported;
  }

  if (capabilities.supportsMediaStoreExport) {
    await MediaStore.ensureInitialized();
    MediaStore.appFolder = 'Boycott Music';
  }

  if (capabilities.supportsMobileBackgroundAudioPlugin) {
    await JustAudioBackground.init(
      androidNotificationChannelId: 'com.ryanheise.bg_demo.channel.audio',
      androidNotificationChannelName: 'Audio playback',
      androidNotificationOngoing: true,
    );
  }
}
