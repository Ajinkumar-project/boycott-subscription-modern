import 'package:boycott_subscription/core/platform/platform_capabilities.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('PlatformCapabilities', () {
    test('models Web capabilities without native secret/filesystem claims', () {
      final web = PlatformCapabilities.forPlatform(AppTargetPlatform.web);

      expect(web.isWeb, isTrue);
      expect(web.isNative, isFalse);
      expect(web.usesHttpOnlyBrowserRefreshCookie, isTrue);
      expect(web.supportsNativeSecureStorage, isFalse);
      expect(web.supportsLocalFilesystemStorage, isFalse);
      expect(web.supportsMediaStoreExport, isFalse);
      expect(web.supportsMetadataGodTagging, isFalse);
      expect(web.supportsMobileBackgroundAudioPlugin, isFalse);
      expect(web.requiresDesktopAudioBackend, isFalse);
      expect(web.supportsEqualizer, isFalse);
      expect(web.supportsSkipSilence, isFalse);
      expect(web.supportsCrossfade, isFalse);
    });

    test('models Android and iOS mobile capabilities accurately', () {
      final android = PlatformCapabilities.forPlatform(
        AppTargetPlatform.android,
      );
      final ios = PlatformCapabilities.forPlatform(AppTargetPlatform.ios);

      expect(android.isMobile, isTrue);
      expect(android.supportsMediaStoreExport, isTrue);
      expect(android.supportsHardwareEqualizer, isTrue);
      expect(android.supportsEqualizer, isTrue);
      expect(android.supportsSkipSilence, isTrue);
      expect(android.supportsCrossfade, isFalse);
      expect(android.supportsMobileBackgroundAudioPlugin, isTrue);
      expect(android.supportsNativeSecureStorage, isTrue);

      expect(ios.isMobile, isTrue);
      expect(ios.supportsMediaStoreExport, isFalse);
      expect(ios.supportsHardwareEqualizer, isFalse);
      expect(ios.supportsEqualizer, isFalse);
      expect(ios.supportsSkipSilence, isFalse);
      expect(ios.supportsCrossfade, isFalse);
      expect(ios.supportsMobileBackgroundAudioPlugin, isTrue);
      expect(ios.supportsNativeSecureStorage, isTrue);
    });

    test('models Windows, macOS, and Linux desktop audio capabilities', () {
      final windows = PlatformCapabilities.forPlatform(
        AppTargetPlatform.windows,
      );
      final macos = PlatformCapabilities.forPlatform(AppTargetPlatform.macos);
      final linux = PlatformCapabilities.forPlatform(AppTargetPlatform.linux);

      expect(windows.isDesktop, isTrue);
      expect(windows.requiresDesktopAudioBackend, isTrue);
      expect(linux.isDesktop, isTrue);
      expect(linux.requiresDesktopAudioBackend, isTrue);

      expect(macos.isDesktop, isTrue);
      expect(macos.requiresDesktopAudioBackend, isFalse);
      expect(macos.supportsLocalFilesystemStorage, isTrue);
      expect(macos.supportsNativeSecureStorage, isTrue);
    });
  });
}
