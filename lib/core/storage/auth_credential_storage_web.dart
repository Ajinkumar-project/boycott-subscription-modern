import 'package:boycott_subscription/core/storage/auth_session_storage.dart';

AuthCredentialStorage createNativeAuthCredentialStorage() =>
    const WebAuthCredentialStorage();
