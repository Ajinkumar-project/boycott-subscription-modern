import 'package:boycott_subscription/core/platform/platform_capabilities.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:media_store_plus/media_store_plus.dart';
import 'package:metadata_god/metadata_god.dart';

Future<void> initializeNativePlatformServices(
  PlatformCapabilities capabilities,
) async {
  if (capabilities.supportsMetadataGodTagging) {
    await MetadataGod.initialize();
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
