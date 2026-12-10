import 'package:boycott_subscription/core/platform/platform_capabilities.dart';
import 'package:boycott_subscription/core/storage/auth_session_storage.dart';

import 'auth_credential_storage_web.dart'
    if (dart.library.io) 'auth_credential_storage_io.dart'
    as impl;

/// Creates the platform-appropriate [AuthCredentialStorage] instance based on
/// [capabilities].
///
/// Web always uses [WebAuthCredentialStorage] (`HttpOnly` cookie delegation).
/// Native targets use OS-backed secure storage (`FlutterSecureStorage`).
AuthCredentialStorage createAuthCredentialStorage(
  PlatformCapabilities capabilities,
) {
  if (capabilities.isWeb || capabilities.usesHttpOnlyBrowserRefreshCookie) {
    return const WebAuthCredentialStorage();
  }
  return impl.createNativeAuthCredentialStorage();
}
