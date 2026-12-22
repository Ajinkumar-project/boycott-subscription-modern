import 'package:boycott_subscription/core/platform/platform_capabilities.dart';
import 'package:boycott_subscription/features/playback/services/playback_media_bridge.dart';

/// Web/unsupported stub returning a no-op media bridge without `dart:io`.
PlaybackMediaBridge get activeMediaBridge => const NoOpPlaybackMediaBridge();

Future<void> initializeNativePlatformServices(
  PlatformCapabilities capabilities,
) async {}
