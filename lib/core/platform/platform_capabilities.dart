import 'package:flutter/foundation.dart';

/// Supported target runtime platforms for Boycott Sub.
enum AppTargetPlatform { android, ios, web, windows, macos, linux, fuchsia }

/// Capability-based platform abstraction across Android, iOS, Web, Windows,
/// macOS, and Linux without relying on `dart:io`.
class PlatformCapabilities {
  const PlatformCapabilities._(this.targetPlatform);

  final AppTargetPlatform targetPlatform;

  /// Resolves capabilities for the active Flutter runtime target.
  factory PlatformCapabilities.current() {
    if (kIsWeb) {
      return const PlatformCapabilities._(AppTargetPlatform.web);
    }

    return PlatformCapabilities.forPlatform(switch (defaultTargetPlatform) {
      TargetPlatform.android => AppTargetPlatform.android,
      TargetPlatform.iOS => AppTargetPlatform.ios,
      TargetPlatform.windows => AppTargetPlatform.windows,
      TargetPlatform.macOS => AppTargetPlatform.macos,
      TargetPlatform.linux => AppTargetPlatform.linux,
      TargetPlatform.fuchsia => AppTargetPlatform.fuchsia,
    });
  }

  /// Creates capabilities for an explicit [platform] (useful in unit tests).
  factory PlatformCapabilities.forPlatform(AppTargetPlatform platform) {
    return PlatformCapabilities._(platform);
  }

  bool get isWeb => targetPlatform == AppTargetPlatform.web;
  bool get isNative => !isWeb;
  bool get isMobile =>
      targetPlatform == AppTargetPlatform.android ||
      targetPlatform == AppTargetPlatform.ios;
  bool get isDesktop =>
      targetPlatform == AppTargetPlatform.windows ||
      targetPlatform == AppTargetPlatform.macos ||
      targetPlatform == AppTargetPlatform.linux;

  /// On Web, the browser manages the `HttpOnly` `boycott_refresh` cookie
  /// automatically (`withCredentials: true`). Native platforms must persist
  /// cookies/credentials via dedicated secure native storage instead.
  bool get usesHttpOnlyBrowserRefreshCookie => isWeb;

  /// Native platforms can store auth secrets/cookie encryption keys in OS
  /// keychains/keystores; Web must never persist refresh tokens in
  /// `localStorage` or shared preferences.
  bool get supportsNativeSecureStorage => isNative;

  /// Direct `dart:io` filesystem storage is available on mobile and desktop,
  /// whereas Web must use browser-managed IndexedDB/OPFS storage with quota limits.
  bool get supportsLocalFilesystemStorage => isNative;

  /// Android-specific public MediaStore export (`media_store_plus`).
  bool get supportsMediaStoreExport =>
      targetPlatform == AppTargetPlatform.android;

  /// Native FFI audio metadata tagging (`flutter_taglib`) is unsupported on Web.
  bool get supportsMetadataGodTagging => isNative;

  /// Mobile background notification service (`just_audio_background`).
  bool get supportsMobileBackgroundAudioPlugin =>
      targetPlatform == AppTargetPlatform.android ||
      targetPlatform == AppTargetPlatform.ios;

  /// Hardware Android equalizer (`AndroidEqualizer`).
  bool get supportsHardwareEqualizer =>
      targetPlatform == AppTargetPlatform.android;

  /// Hardware equalizer capability (Android only).
  bool get supportsEqualizer => supportsHardwareEqualizer;

  /// Silence skipping capability (Android only in `just_audio` 0.10.5).
  bool get supportsSkipSilence => targetPlatform == AppTargetPlatform.android;

  /// Crossfade capability (unavailable in single-player `just_audio` 0.10.5).
  bool get supportsCrossfade => false;

  /// OS audio-session focus/interruption coordination (`audio_session`) is
  /// supported on Android, iOS, and macOS.
  bool get supportsAudioSession =>
      isMobile || targetPlatform == AppTargetPlatform.macos;

  /// Windows and Linux require a desktop media backend (`just_audio_media_kit`)
  /// for `just_audio` playback in later phases.
  bool get requiresDesktopAudioBackend =>
      targetPlatform == AppTargetPlatform.windows ||
      targetPlatform == AppTargetPlatform.linux;
}
