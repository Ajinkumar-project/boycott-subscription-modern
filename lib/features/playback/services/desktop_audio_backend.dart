import 'package:boycott_subscription/core/platform/platform_capabilities.dart';
import 'package:flutter/foundation.dart';

/// Callback that registers the native desktop audio backend (`just_audio_media_kit`).
typedef DesktopAudioBackendRegistrar =
    void Function({required bool linux, required bool windows});

/// Optional hook invoked if desktop audio backend initialization fails.
typedef DesktopAudioBackendErrorHandler =
    void Function(Object error, StackTrace stackTrace);

/// Coordinates safe, one-time initialization of the native desktop audio backend
/// (`just_audio_media_kit` / `libmpv`) on Windows and Linux.
///
/// Android, iOS, macOS, and Web are intentionally skipped so existing mobile,
/// macOS, and browser playback paths and Stage 4B audio-session handling remain
/// unchanged.
class DesktopAudioBackendCoordinator {
  DesktopAudioBackendCoordinator({
    required DesktopAudioBackendRegistrar registerBackend,
    DesktopAudioBackendErrorHandler? onError,
  }) : _registerBackend = registerBackend,
       _onError = onError;

  final DesktopAudioBackendRegistrar _registerBackend;
  final DesktopAudioBackendErrorHandler? _onError;

  bool _initialized = false;
  bool _isAvailable = false;
  AppTargetPlatform? _activePlatform;
  Object? _lastError;

  /// Whether [ensureInitialized] has already attempted initialization.
  bool get isInitialized => _initialized;

  /// Whether the desktop audio backend registered successfully.
  bool get isAvailable => _isAvailable;

  /// The desktop platform initialized by this coordinator, if successful.
  AppTargetPlatform? get activePlatform => _activePlatform;

  /// The most recent initialization error, if registration failed.
  Object? get lastError => _lastError;

  /// Initializes the desktop audio backend at most once when [capabilities]
  /// requires it (Windows or Linux only).
  ///
  /// Returns `true` when the desktop backend is initialized and available, and
  /// `false` on unsupported platforms or when initialization fails safely.
  bool ensureInitialized(PlatformCapabilities capabilities) {
    if (!capabilities.requiresDesktopAudioBackend) {
      return false;
    }
    if (_initialized) {
      return _isAvailable;
    }

    _initialized = true;
    final isLinux = capabilities.targetPlatform == AppTargetPlatform.linux;
    final isWindows = capabilities.targetPlatform == AppTargetPlatform.windows;

    try {
      _registerBackend(linux: isLinux, windows: isWindows);
      _isAvailable = true;
      _activePlatform = capabilities.targetPlatform;
      _lastError = null;
      return true;
    } catch (error, stackTrace) {
      _isAvailable = false;
      _activePlatform = null;
      _lastError = error;
      if (_onError != null) {
        _onError(error, stackTrace);
      } else {
        debugPrint(
          'DesktopAudioBackendCoordinator: failed to initialize desktop audio '
          'backend for ${capabilities.targetPlatform.name}: '
          '${error.runtimeType}',
        );
      }
      return false;
    }
  }
}
