import 'package:boycott_subscription/core/constants/api_constants.dart';
import 'package:boycott_subscription/core/errors/app_failure.dart';

/// Authentication lifecycle operations orchestrated by `AuthCubit`.
enum AuthOperationType {
  restoreSession,
  login,
  register,
  logout,
  refreshProfile,
  changePassword,
  updateProfile,
  deleteAccount,
}

/// Client-side preflight validation for authentication forms before issuing
/// network calls to the Django REST backend.
///
/// Server-side field validation rules (such as email uniqueness and Django
/// password complexity) remain authoritative on the backend and are preserved
/// intact when returned.
abstract final class AuthInputValidator {
  static final RegExp _emailPattern = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');

  static bool isValidEmail(String rawEmail) {
    final trimmed = rawEmail.trim();
    return trimmed.isNotEmpty && _emailPattern.hasMatch(trimmed);
  }

  static ValidationFailure? validateLogin({
    required String email,
    required String password,
  }) {
    final details = <String, List<String>>{};
    final trimmedEmail = email.trim();

    if (trimmedEmail.isEmpty) {
      details['email'] = const <String>['Email is required.'];
    } else if (!isValidEmail(trimmedEmail)) {
      details['email'] = const <String>['Enter a valid email address.'];
    }

    if (password.isEmpty) {
      details['password'] = const <String>['Password is required.'];
    }

    if (details.isEmpty) {
      return null;
    }

    return ValidationFailure(
      message: _firstDetailMessage(details),
      code: ApiErrorCodes.validationError,
      statusCode: 400,
      details: details,
    );
  }

  static ValidationFailure? validateRegister({
    required String email,
    required String password,
    required String confirmPassword,
  }) {
    final details = <String, List<String>>{};
    final trimmedEmail = email.trim();

    if (trimmedEmail.isEmpty) {
      details['email'] = const <String>['Email is required.'];
    } else if (!isValidEmail(trimmedEmail)) {
      details['email'] = const <String>['Enter a valid email address.'];
    }

    if (password.isEmpty) {
      details['password'] = const <String>['Password is required.'];
    }

    if (confirmPassword.isEmpty) {
      details['confirm_password'] = const <String>[
        'Password confirmation is required.',
      ];
    } else if (password.isNotEmpty && password != confirmPassword) {
      details['confirm_password'] = const <String>['Passwords do not match.'];
    }

    if (details.isEmpty) {
      return null;
    }

    return ValidationFailure(
      message: _firstDetailMessage(details),
      code: ApiErrorCodes.validationError,
      statusCode: 400,
      details: details,
    );
  }

  static ValidationFailure? validateChangePassword({
    required String currentPassword,
    required String newPassword,
  }) {
    final details = <String, List<String>>{};

    if (currentPassword.isEmpty) {
      details['current_password'] = const <String>[
        'Current password is required.',
      ];
    }

    if (newPassword.isEmpty) {
      details['new_password'] = const <String>['New password is required.'];
    }

    if (details.isEmpty) {
      return null;
    }

    return ValidationFailure(
      message: _firstDetailMessage(details),
      code: ApiErrorCodes.validationError,
      statusCode: 400,
      details: details,
    );
  }

  static String _firstDetailMessage(Map<String, List<String>> details) {
    for (final messages in details.values) {
      if (messages.isNotEmpty) {
        return messages.first;
      }
    }
    return 'Please check the required fields.';
  }
}
