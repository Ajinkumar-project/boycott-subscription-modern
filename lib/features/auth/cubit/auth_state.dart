import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/network/models/auth_models.dart';
import 'package:boycott_subscription/features/auth/models/auth_operation.dart';

/// Immutable authentication state exposed by `AuthCubit`.
sealed class AuthState {
  const AuthState({this.user, this.failure});

  /// Active authenticated user profile when available.
  final UserProfile? user;

  /// Typed failure associated with the latest state transition, if any.
  final AppFailure? failure;

  bool get isAuthenticated => this is AuthAuthenticated;
  bool get isUnauthenticated => this is AuthUnauthenticated;
  bool get isBusy => this is AuthOperationInProgress;
  bool get isSessionUnavailable => this is AuthSessionUnavailable;

  bool get isCheckingSession =>
      this is AuthInitial ||
      (this is AuthOperationInProgress &&
          (this as AuthOperationInProgress).operation ==
              AuthOperationType.restoreSession);
}

/// Initial state prior to startup session restoration.
final class AuthInitial extends AuthState {
  const AuthInitial() : super(user: null, failure: null);

  @override
  bool operator ==(Object other) => other is AuthInitial;

  @override
  int get hashCode => (AuthInitial).hashCode;

  @override
  String toString() => 'AuthInitial()';
}

/// An authentication request or session restoration is actively running.
final class AuthOperationInProgress extends AuthState {
  const AuthOperationInProgress({required this.operation, super.user})
    : super(failure: null);

  final AuthOperationType operation;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is AuthOperationInProgress &&
            other.operation == operation &&
            _profilesEqual(other.user, user));
  }

  @override
  int get hashCode => Object.hash(operation, user?.id, user?.email);

  @override
  String toString() =>
      'AuthOperationInProgress(operation: ${operation.name}, hasUser: ${user != null})';
}

/// Active authenticated session carrying a verified [UserProfile].
final class AuthAuthenticated extends AuthState {
  const AuthAuthenticated({
    required UserProfile user,
    this.lastCompletedOperation,
    super.failure,
  }) : super(user: user);

  @override
  UserProfile get user => super.user!;

  final AuthOperationType? lastCompletedOperation;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is AuthAuthenticated &&
            _profilesEqual(other.user, user) &&
            other.lastCompletedOperation == lastCompletedOperation &&
            _failuresEqual(other.failure, failure));
  }

  @override
  int get hashCode => Object.hash(
    user.id,
    user.email,
    user.username,
    user.displayName,
    user.avatarUrl,
    lastCompletedOperation,
    failure?.runtimeType,
    failure?.code,
    failure?.message,
  );

  @override
  String toString() =>
      'AuthAuthenticated(userId: ${user.id}, lastOp: ${lastCompletedOperation?.name}, failureCode: ${failure?.code})';
}

/// Definitive signed-out state (either never signed in, signed out locally,
/// or refresh credentials were rejected/missing).
final class AuthUnauthenticated extends AuthState {
  const AuthUnauthenticated({super.failure, this.lastCompletedOperation})
    : super(user: null);

  final AuthOperationType? lastCompletedOperation;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is AuthUnauthenticated &&
            other.lastCompletedOperation == lastCompletedOperation &&
            _failuresEqual(other.failure, failure));
  }

  @override
  int get hashCode => Object.hash(
    lastCompletedOperation,
    failure?.runtimeType,
    failure?.code,
    failure?.message,
  );

  @override
  String toString() =>
      'AuthUnauthenticated(lastOp: ${lastCompletedOperation?.name}, failureCode: ${failure?.code})';
}

/// Session restoration could not complete due to a temporary network, timeout,
/// rate-limit, or server error.
///
/// Native refresh credentials are preserved so restoration can be retried once
/// connectivity returns.
final class AuthSessionUnavailable extends AuthState {
  const AuthSessionUnavailable({required AppFailure failure})
    : super(user: null, failure: failure);

  @override
  AppFailure get failure => super.failure!;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is AuthSessionUnavailable &&
            _failuresEqual(other.failure, failure));
  }

  @override
  int get hashCode =>
      Object.hash(failure.runtimeType, failure.code, failure.message);

  @override
  String toString() =>
      'AuthSessionUnavailable(failureCode: ${failure.code}, statusCode: ${failure.statusCode})';
}

bool _profilesEqual(UserProfile? a, UserProfile? b) {
  if (identical(a, b)) return true;
  if (a == null || b == null) return false;
  return a.id == b.id &&
      a.email == b.email &&
      a.username == b.username &&
      a.displayName == b.displayName &&
      a.avatarUrl == b.avatarUrl &&
      a.dateJoined == b.dateJoined &&
      _mapsEqual(a.preferences, b.preferences);
}

bool _mapsEqual(Map<String, dynamic> a, Map<String, dynamic> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (final key in a.keys) {
    if (!b.containsKey(key) || a[key] != b[key]) {
      return false;
    }
  }
  return true;
}

bool _failuresEqual(AppFailure? a, AppFailure? b) {
  if (identical(a, b)) return true;
  if (a == null || b == null) return false;
  return a.runtimeType == b.runtimeType &&
      a.code == b.code &&
      a.statusCode == b.statusCode &&
      a.message == b.message;
}
