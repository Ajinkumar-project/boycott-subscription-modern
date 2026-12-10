import 'package:boycott_subscription/core/errors/app_failure.dart';

/// Parsed SimpleJWT token payload from `/api/auth/login/`,
/// `/api/auth/register/`, or `/api/auth/token/refresh/`.
class AuthTokens {
  const AuthTokens({required this.accessToken, this.refreshToken});

  final String accessToken;
  final String? refreshToken;

  factory AuthTokens.fromJson(Map<String, dynamic> json) {
    final nestedTokens = json['tokens'];
    final source = nestedTokens is Map
        ? Map<String, dynamic>.from(nestedTokens)
        : json;

    final rawAccess = source['access']?.toString().trim();
    if (rawAccess == null || rawAccess.isEmpty) {
      throw const UnexpectedFailure(
        message: 'Authentication response did not contain an access token.',
        code: 'INVALID_RESPONSE_FORMAT',
      );
    }

    final rawRefresh = (source['refresh'] ?? json['refresh'])
        ?.toString()
        .trim();

    return AuthTokens(
      accessToken: rawAccess,
      refreshToken: (rawRefresh == null || rawRefresh.isEmpty)
          ? null
          : rawRefresh,
    );
  }
}

/// Authenticated user profile returned by `/api/auth/register/`,
/// `/api/auth/login/`, and `/api/auth/me/`.
class UserProfile {
  const UserProfile({
    required this.id,
    required this.email,
    this.username,
    this.displayName,
    this.avatarUrl,
    this.preferences = const <String, dynamic>{},
    this.dateJoined,
    this.raw = const <String, dynamic>{},
  });

  final int id;
  final String email;
  final String? username;
  final String? displayName;
  final String? avatarUrl;
  final Map<String, dynamic> preferences;
  final DateTime? dateJoined;
  final Map<String, dynamic> raw;

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    final nestedUser = json['user'];
    final userMap = nestedUser is Map
        ? Map<String, dynamic>.from(nestedUser)
        : Map<String, dynamic>.from(json);

    final rawId = userMap['id'];
    final parsedId = rawId is int
        ? rawId
        : (rawId is num
              ? rawId.toInt()
              : int.tryParse(rawId?.toString() ?? ''));
    final email = userMap['email']?.toString().trim();

    if (parsedId == null || email == null || email.isEmpty) {
      throw const UnexpectedFailure(
        message: 'User profile response is missing required id or email.',
        code: 'INVALID_RESPONSE_FORMAT',
      );
    }

    final rawPrefs = userMap['preferences'];
    final preferences = rawPrefs is Map
        ? Map<String, dynamic>.unmodifiable(Map<String, dynamic>.from(rawPrefs))
        : const <String, dynamic>{};

    final rawDateJoined = userMap['date_joined']?.toString().trim();
    final dateJoined = (rawDateJoined == null || rawDateJoined.isEmpty)
        ? null
        : DateTime.tryParse(rawDateJoined);

    return UserProfile(
      id: parsedId,
      email: email,
      username: _nonEmpty(userMap['username']?.toString()),
      displayName: _nonEmpty(userMap['display_name']?.toString()),
      avatarUrl: _nonEmpty(userMap['avatar_url']?.toString()),
      preferences: preferences,
      dateJoined: dateJoined,
      raw: Map<String, dynamic>.unmodifiable(userMap),
    );
  }

  static String? _nonEmpty(String? value) {
    if (value == null) return null;
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }
}

/// Combined login/register payload returning access token + user profile.
class AuthSessionResponse {
  const AuthSessionResponse({
    required this.tokens,
    required this.user,
    this.raw = const <String, dynamic>{},
  });

  final AuthTokens tokens;
  final UserProfile user;
  final Map<String, dynamic> raw;

  factory AuthSessionResponse.fromJson(Map<String, dynamic> json) {
    return AuthSessionResponse(
      tokens: AuthTokens.fromJson(json),
      user: UserProfile.fromJson(json),
      raw: Map<String, dynamic>.unmodifiable(json),
    );
  }
}
