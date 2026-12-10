import 'package:boycott_subscription/core/storage/auth_session_storage.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Native OS-backed secure storage implementation for refresh credentials
/// (Android Keystore, iOS/macOS Keychain, Windows DPAPI, Linux libsecret).
class SecureNativeAuthCredentialStorage implements AuthCredentialStorage {
  SecureNativeAuthCredentialStorage({
    FlutterSecureStorage? secureStorage,
    this.storageKey = defaultRefreshCredentialKey,
  }) : _secureStorage =
           secureStorage ??
           const FlutterSecureStorage(
             aOptions: AndroidOptions(),
             iOptions: IOSOptions(
               accessibility: KeychainAccessibility.first_unlock_this_device,
             ),
             mOptions: MacOsOptions(
               accessibility: KeychainAccessibility.first_unlock_this_device,
             ),
           );

  static const String defaultRefreshCredentialKey =
      'boycott_sub_refresh_credential';

  final FlutterSecureStorage _secureStorage;
  final String storageKey;

  @override
  AuthSessionMechanism get mechanism =>
      AuthSessionMechanism.nativeSecureAndCookieStore;

  @override
  bool get persistsClientRefreshCredentials => true;

  @override
  Future<void> writeRefreshCredential(String? value) async {
    final normalized = value?.trim();
    if (normalized == null || normalized.isEmpty) {
      await _secureStorage.delete(key: storageKey);
      return;
    }
    await _secureStorage.write(key: storageKey, value: normalized);
  }

  @override
  Future<String?> readRefreshCredential() async {
    final value = await _secureStorage.read(key: storageKey);
    final normalized = value?.trim();
    return (normalized == null || normalized.isEmpty) ? null : normalized;
  }

  @override
  Future<void> clearSession() async {
    await _secureStorage.delete(key: storageKey);
  }
}

AuthCredentialStorage createNativeAuthCredentialStorage() =>
    SecureNativeAuthCredentialStorage();
