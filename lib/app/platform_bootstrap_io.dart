import 'package:audio_service/audio_service.dart';
import 'package:boycott_subscription/core/platform/platform_capabilities.dart';
import 'package:boycott_subscription/features/playback/services/boycott_media_audio_handler.dart';
import 'package:boycott_subscription/features/playback/services/playback_media_bridge.dart';
import 'package:flutter_taglib/flutter_taglib.dart';
import 'package:media_store_plus/media_store_plus.dart';

/// App-owned Android media playback notification channel configuration.
const String kAndroidNotificationChannelId =
    'com.example.boycott_subscription.channel.audio';
const String kAndroidNotificationChannelName = 'Boycott Sub Playback';
const String kAndroidNotificationChannelDescription =
    'Media playback controls for Boycott Sub';

bool _mediaStoreInitialized = false;
bool _backgroundAudioInitialized = false;
BoycottMediaAudioHandler? _mediaAudioHandler;

/// Returns the active native media session bridge once initialized, or a no-op
/// bridge before initialization / on unsupported desktop targets.
PlaybackMediaBridge get activeMediaBridge =>
    _mediaAudioHandler ?? const NoOpPlaybackMediaBridge();

Future<void> initializeNativePlatformServices(
  PlatformCapabilities capabilities,
) async {
  if (capabilities.supportsMetadataGodTagging) {
    // Probes availability of the bundled native TagLib library at startup.
    TagLibFile.isSupported;
  }

  if (capabilities.supportsMediaStoreExport && !_mediaStoreInitialized) {
    await MediaStore.ensureInitialized();
    MediaStore.appFolder = 'Boycott Sub';
    _mediaStoreInitialized = true;
  }

  if (capabilities.supportsMobileBackgroundAudioPlugin &&
      !_backgroundAudioInitialized) {
    _mediaAudioHandler = await AudioService.init<BoycottMediaAudioHandler>(
      builder: BoycottMediaAudioHandler.new,
      config: const AudioServiceConfig(
        androidNotificationChannelId: kAndroidNotificationChannelId,
        androidNotificationChannelName: kAndroidNotificationChannelName,
        androidNotificationChannelDescription:
            kAndroidNotificationChannelDescription,
        androidNotificationIcon: 'mipmap/ic_launcher',
        androidNotificationOngoing: true,
        androidStopForegroundOnPause: true,
      ),
    );
    _backgroundAudioInitialized = true;
  }
}
