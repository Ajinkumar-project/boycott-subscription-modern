import 'dart:async';

import 'package:boycott_subscription/core/constants/api_constants.dart';
import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/errors/app_failure_mapper.dart';
import 'package:boycott_subscription/core/network/auth_api_service.dart';
import 'package:boycott_subscription/core/network/models/auth_models.dart';
import 'package:boycott_subscription/features/account/models/user_preferences.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_state.dart';
import 'package:boycott_subscription/features/auth/models/auth_operation.dart';
import 'package:dio/dio.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Centralized authentication and session lifecycle controller.
///
/// Coordinates startup session restoration, registration, login, logout,
/// profile retrieval, and password updates on top of [AuthApiService] while
/// keeping credentials and tokens strictly out of application state.
class AuthCubit extends Cubit<AuthState> {
  AuthCubit({
    required AuthApiService authApiService,
    Future<void> Function()? clearLocalSession,
    Future<DeleteAccountResponse> Function({
      required String password,
      CancelToken? cancelToken,
    })?
    deleteAccountHandler,
  }) : _authApiService = authApiService,
       _clearLocalSession = clearLocalSession,
       _deleteAccountHandler = deleteAccountHandler,
       super(const AuthInitial());

  final AuthApiService _authApiService;
  final Future<void> Function()? _clearLocalSession;
  final Future<DeleteAccountResponse> Function({
    required String password,
    CancelToken? cancelToken,
  })?
  _deleteAccountHandler;

  int _authEpoch = 0;
  bool _startupRestoreStarted = false;

  Future<void>? _inFlightRestore;
  Future<void>? _inFlightMutation;
  AuthOperationType? _activeMutationType;
  Future<void>? _inFlightProfileRefresh;

  CancelToken? _restoreCancelToken;
  CancelToken? _mutationCancelToken;
  CancelToken? _profileCancelToken;

  /// Triggers startup session restoration at most once unless retried
  /// explicitly via [restoreSession].
  Future<void> restoreSessionOnStartup() {
    if (_startupRestoreStarted) {
      return _inFlightRestore ?? Future<void>.value();
    }
    _startupRestoreStarted = true;
    return restoreSession();
  }

  /// Restores an authenticated session using native secure refresh storage or
  /// the browser-managed `HttpOnly` `boycott_refresh` cookie, then loads the
  /// user profile from `GET /api/auth/me/`.
  ///
  /// Network, timeout, and server failures transition to
  /// [AuthSessionUnavailable] without clearing native refresh credentials so
  /// restoration can be retried once connectivity recovers.
  Future<void> restoreSession({bool force = false}) {
    final existingRestore = _inFlightRestore;
    if (existingRestore != null) {
      return existingRestore;
    }

    if (!force && state is AuthAuthenticated && state.user != null) {
      return Future<void>.value();
    }

    // Do not clobber an explicit login, registration, or logout already running.
    if (_inFlightMutation != null) {
      return Future<void>.value();
    }

    _startupRestoreStarted = true;
    late final Future<void> future;
    future = () async {
      final epoch = _authEpoch;
      final cancelToken = CancelToken();
      _restoreCancelToken = cancelToken;

      _safeEmit(
        const AuthOperationInProgress(
          operation: AuthOperationType.restoreSession,
        ),
      );

      try {
        final restored = await _authApiService.hydrateSession(
          cancelToken: cancelToken,
        );
        if (_isStaleOrClosed(epoch, cancelToken)) {
          return;
        }

        if (!restored) {
          _safeEmit(const AuthUnauthenticated());
          return;
        }

        final profile = await _authApiService.getMe(cancelToken: cancelToken);
        if (_isStaleOrClosed(epoch, cancelToken)) {
          return;
        }

        _safeEmit(
          AuthAuthenticated(
            user: profile,
            lastCompletedOperation: AuthOperationType.restoreSession,
          ),
        );
      } catch (error, stackTrace) {
        if (_isStaleOrClosed(epoch, cancelToken)) {
          return;
        }

        final failure = AppFailureMapper.mapError(error, stackTrace);
        if (failure.code == 'REQUEST_CANCELLED') {
          return;
        }

        if (failure is AuthenticationFailure) {
          await _safelyClearLocalSession();
          if (_isStaleOrClosed(epoch, cancelToken)) {
            return;
          }
          _safeEmit(AuthUnauthenticated(failure: failure));
        } else {
          _safeEmit(AuthSessionUnavailable(failure: failure));
        }
      } finally {
        if (identical(_restoreCancelToken, cancelToken)) {
          _restoreCancelToken = null;
        }
        if (identical(_inFlightRestore, future)) {
          _inFlightRestore = null;
        }
      }
    }();

    _inFlightRestore = future;
    return future;
  }

  /// Registers a new account (`POST /api/auth/register/`).
  Future<void> register({
    required String email,
    required String password,
    required String confirmPassword,
    String? displayName,
  }) {
    if (_inFlightMutation != null) {
      if (_activeMutationType == AuthOperationType.register) {
        return _inFlightMutation!;
      }
      return Future<void>.value();
    }

    final validationFailure = AuthInputValidator.validateRegister(
      email: email,
      password: password,
      confirmPassword: confirmPassword,
    );
    if (validationFailure != null) {
      _safeEmit(AuthUnauthenticated(failure: validationFailure));
      return Future<void>.value();
    }

    final trimmedDisplayName = displayName?.trim();
    return _runAuthMutation(
      operation: AuthOperationType.register,
      action: (cancelToken) => _authApiService.register(
        email: email.trim(),
        password: password,
        confirmPassword: confirmPassword,
        displayName: (trimmedDisplayName == null || trimmedDisplayName.isEmpty)
            ? null
            : trimmedDisplayName,
        cancelToken: cancelToken,
      ),
    );
  }

  /// Authenticates an existing user (`POST /api/auth/login/`).
  Future<void> login({required String email, required String password}) {
    if (_inFlightMutation != null) {
      if (_activeMutationType == AuthOperationType.login) {
        return _inFlightMutation!;
      }
      return Future<void>.value();
    }

    final validationFailure = AuthInputValidator.validateLogin(
      email: email,
      password: password,
    );
    if (validationFailure != null) {
      _safeEmit(AuthUnauthenticated(failure: validationFailure));
      return Future<void>.value();
    }

    return _runAuthMutation(
      operation: AuthOperationType.login,
      action: (cancelToken) => _authApiService.login(
        email: email.trim(),
        password: password,
        cancelToken: cancelToken,
      ),
    );
  }

  /// Signs out remotely (`POST /api/auth/logout/`) and always clears the local
  /// session and authenticated user state even if the backend is unreachable.
  Future<void> logout() {
    if (_inFlightMutation != null) {
      if (_activeMutationType == AuthOperationType.logout) {
        return _inFlightMutation!;
      }
      _cancelActiveNonLogoutOperations();
    } else {
      _cancelActiveNonLogoutOperations();
    }

    late final Future<void> future;
    future = () async {
      final epoch = ++_authEpoch;
      final previousUser = state.user;
      final cancelToken = CancelToken();
      _mutationCancelToken = cancelToken;

      _safeEmit(
        AuthOperationInProgress(
          operation: AuthOperationType.logout,
          user: previousUser,
        ),
      );

      AppFailure? logoutFailure;
      try {
        await _authApiService.logout(cancelToken: cancelToken);
      } catch (error, stackTrace) {
        final mapped = AppFailureMapper.mapError(error, stackTrace);
        if (mapped.code != 'REQUEST_CANCELLED') {
          logoutFailure = mapped;
        }
        await _safelyClearLocalSession();
      } finally {
        if (identical(_mutationCancelToken, cancelToken)) {
          _mutationCancelToken = null;
        }
        if (identical(_inFlightMutation, future)) {
          _inFlightMutation = null;
          _activeMutationType = null;
        }
      }

      if (_isStaleOrClosed(epoch)) {
        return;
      }

      _safeEmit(
        AuthUnauthenticated(
          failure: logoutFailure,
          lastCompletedOperation: AuthOperationType.logout,
        ),
      );
    }();

    _activeMutationType = AuthOperationType.logout;
    _inFlightMutation = future;
    return future;
  }

  /// Fetches the latest authenticated profile (`GET /api/auth/me/`).
  Future<void> refreshCurrentUser() {
    final existing = _inFlightProfileRefresh;
    if (existing != null) {
      return existing;
    }

    if (_inFlightMutation != null) {
      return Future<void>.value();
    }

    late final Future<void> future;
    future = () async {
      final epoch = _authEpoch;
      final previousUser = state.user;
      final cancelToken = CancelToken();
      _profileCancelToken = cancelToken;

      _safeEmit(
        AuthOperationInProgress(
          operation: AuthOperationType.refreshProfile,
          user: previousUser,
        ),
      );

      try {
        final profile = await _authApiService.getMe(cancelToken: cancelToken);
        if (_isStaleOrClosed(epoch, cancelToken)) {
          return;
        }

        _safeEmit(
          AuthAuthenticated(
            user: profile,
            lastCompletedOperation: AuthOperationType.refreshProfile,
          ),
        );
      } catch (error, stackTrace) {
        if (_isStaleOrClosed(epoch, cancelToken)) {
          return;
        }

        final failure = AppFailureMapper.mapError(error, stackTrace);
        if (failure.code == 'REQUEST_CANCELLED') {
          return;
        }

        if (failure is AuthenticationFailure) {
          await _safelyClearLocalSession();
          if (_isStaleOrClosed(epoch, cancelToken)) {
            return;
          }
          _safeEmit(AuthUnauthenticated(failure: failure));
        } else if (previousUser != null) {
          _safeEmit(AuthAuthenticated(user: previousUser, failure: failure));
        } else {
          _safeEmit(AuthSessionUnavailable(failure: failure));
        }
      } finally {
        if (identical(_profileCancelToken, cancelToken)) {
          _profileCancelToken = null;
        }
        if (identical(_inFlightProfileRefresh, future)) {
          _inFlightProfileRefresh = null;
        }
      }
    }();

    _inFlightProfileRefresh = future;
    return future;
  }

  /// Changes the authenticated user's password (`POST /api/auth/change-password/`).
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) {
    if (_inFlightMutation != null) {
      if (_activeMutationType == AuthOperationType.changePassword) {
        return _inFlightMutation!;
      }
      return Future<void>.value();
    }

    final currentUser = state.user;
    if (state is! AuthAuthenticated || currentUser == null) {
      if (state is AuthSessionUnavailable) {
        return Future<void>.value();
      }
      const authFailure = AuthenticationFailure(
        message: 'Authentication is required to change your password.',
        code: ApiErrorCodes.unauthorized,
        statusCode: 401,
      );
      _safeEmit(const AuthUnauthenticated(failure: authFailure));
      return Future<void>.value();
    }

    final validationFailure = AuthInputValidator.validateChangePassword(
      currentPassword: currentPassword,
      newPassword: newPassword,
    );
    if (validationFailure != null) {
      _safeEmit(
        AuthAuthenticated(user: currentUser, failure: validationFailure),
      );
      return Future<void>.value();
    }

    late final Future<void> future;
    future = () async {
      final epoch = _authEpoch;
      final cancelToken = CancelToken();
      _mutationCancelToken = cancelToken;

      _safeEmit(
        AuthOperationInProgress(
          operation: AuthOperationType.changePassword,
          user: currentUser,
        ),
      );

      try {
        await _authApiService.changePassword(
          currentPassword: currentPassword,
          newPassword: newPassword,
          cancelToken: cancelToken,
        );
        if (_isStaleOrClosed(epoch, cancelToken)) {
          return;
        }

        _safeEmit(
          AuthAuthenticated(
            user: currentUser,
            lastCompletedOperation: AuthOperationType.changePassword,
          ),
        );
      } catch (error, stackTrace) {
        if (_isStaleOrClosed(epoch, cancelToken)) {
          return;
        }

        final failure = AppFailureMapper.mapError(error, stackTrace);
        if (failure.code == 'REQUEST_CANCELLED') {
          return;
        }

        if (failure is AuthenticationFailure) {
          await _safelyClearLocalSession();
          if (_isStaleOrClosed(epoch, cancelToken)) {
            return;
          }
          _safeEmit(AuthUnauthenticated(failure: failure));
        } else {
          _safeEmit(AuthAuthenticated(user: currentUser, failure: failure));
        }
      } finally {
        if (identical(_mutationCancelToken, cancelToken)) {
          _mutationCancelToken = null;
        }
        if (identical(_inFlightMutation, future)) {
          _inFlightMutation = null;
          _activeMutationType = null;
        }
      }
    }();

    _activeMutationType = AuthOperationType.changePassword;
    _inFlightMutation = future;
    return future;
  }

  /// Updates the authenticated user's profile (`PATCH /api/auth/me/`).
  Future<void> updateProfile({
    String? email,
    String? displayName,
    String? avatarUrl,
  }) {
    if (_inFlightMutation != null) {
      if (_activeMutationType == AuthOperationType.updateProfile) {
        return _inFlightMutation!;
      }
      return Future<void>.value();
    }

    final currentUser = state.user;
    if (state is! AuthAuthenticated || currentUser == null) {
      if (state is AuthSessionUnavailable) {
        return Future<void>.value();
      }
      const authFailure = AuthenticationFailure(
        message: 'Authentication is required to update your profile.',
        code: ApiErrorCodes.unauthorized,
        statusCode: 401,
      );
      _safeEmit(const AuthUnauthenticated(failure: authFailure));
      return Future<void>.value();
    }

    if (email != null && !AuthInputValidator.isValidEmail(email)) {
      final validationFailure = ValidationFailure(
        message: 'Enter a valid email address.',
        code: ApiErrorCodes.validationError,
        statusCode: 400,
        details: const <String, List<String>>{
          'email': <String>['Enter a valid email address.'],
        },
      );
      _safeEmit(
        AuthAuthenticated(user: currentUser, failure: validationFailure),
      );
      return Future<void>.value();
    }

    late final Future<void> future;
    future = () async {
      final epoch = _authEpoch;
      final cancelToken = CancelToken();
      _mutationCancelToken = cancelToken;

      _safeEmit(
        AuthOperationInProgress(
          operation: AuthOperationType.updateProfile,
          user: currentUser,
        ),
      );

      try {
        final updatedUser = await _authApiService.updateMe(
          email: email,
          displayName: displayName,
          avatarUrl: avatarUrl,
          cancelToken: cancelToken,
        );
        if (_isStaleOrClosed(epoch, cancelToken)) {
          return;
        }

        _safeEmit(
          AuthAuthenticated(
            user: updatedUser,
            lastCompletedOperation: AuthOperationType.updateProfile,
          ),
        );
      } catch (error, stackTrace) {
        if (_isStaleOrClosed(epoch, cancelToken)) {
          return;
        }

        final failure = AppFailureMapper.mapError(error, stackTrace);
        if (failure.code == 'REQUEST_CANCELLED') {
          return;
        }

        if (failure is AuthenticationFailure) {
          await _safelyClearLocalSession();
          if (_isStaleOrClosed(epoch, cancelToken)) {
            return;
          }
          _safeEmit(AuthUnauthenticated(failure: failure));
        } else {
          _safeEmit(AuthAuthenticated(user: currentUser, failure: failure));
        }
      } finally {
        if (identical(_mutationCancelToken, cancelToken)) {
          _mutationCancelToken = null;
        }
        if (identical(_inFlightMutation, future)) {
          _inFlightMutation = null;
          _activeMutationType = null;
        }
      }
    }();

    _activeMutationType = AuthOperationType.updateProfile;
    _inFlightMutation = future;
    return future;
  }

  /// Deletes the authenticated user's account (`DELETE /api/auth/me/`).
  ///
  /// Requires password confirmation. If the password is rejected (e.g. 400
  /// `INVALID_PASSWORD`), the user remains authenticated with the failure
  /// surfaced. If deletion succeeds, the session is cleared and the user is
  /// emitted as unauthenticated.
  Future<void> deleteAccount({required String password}) {
    if (_inFlightMutation != null) {
      if (_activeMutationType == AuthOperationType.deleteAccount) {
        return _inFlightMutation!;
      }
      return Future<void>.value();
    }

    final currentUser = state.user;
    if (state is! AuthAuthenticated || currentUser == null) {
      if (state is AuthSessionUnavailable) {
        return Future<void>.value();
      }
      const authFailure = AuthenticationFailure(
        message: 'Authentication is required to delete your account.',
        code: ApiErrorCodes.unauthorized,
        statusCode: 401,
      );
      _safeEmit(const AuthUnauthenticated(failure: authFailure));
      return Future<void>.value();
    }

    if (password.trim().isEmpty) {
      final validationFailure = ValidationFailure(
        message: 'Password is required to delete your account.',
        code: ApiErrorCodes.validationError,
        statusCode: 400,
        details: const <String, List<String>>{
          'password': <String>['Password is required.'],
        },
      );
      _safeEmit(
        AuthAuthenticated(user: currentUser, failure: validationFailure),
      );
      return Future<void>.value();
    }

    late final Future<void> future;
    future = () async {
      final epoch = _authEpoch;
      final cancelToken = CancelToken();
      _mutationCancelToken = cancelToken;

      _safeEmit(
        AuthOperationInProgress(
          operation: AuthOperationType.deleteAccount,
          user: currentUser,
        ),
      );

      try {
        final handler = _deleteAccountHandler;
        if (handler == null) {
          throw const UnexpectedFailure(
            message: 'Account deletion service is not configured.',
            code: 'DELETE_ACCOUNT_UNAVAILABLE',
          );
        }
        final result = await handler(
          password: password,
          cancelToken: cancelToken,
        );
        if (!result.deleted) {
          throw const UnexpectedFailure(
            message: 'Account deletion was not confirmed by server.',
            code: 'DELETE_ACCOUNT_FAILED',
          );
        }
        if (_isStaleOrClosed(epoch, cancelToken)) {
          return;
        }

        await _safelyClearLocalSession();
        if (_isStaleOrClosed(epoch, cancelToken)) {
          return;
        }

        _safeEmit(
          const AuthUnauthenticated(
            lastCompletedOperation: AuthOperationType.deleteAccount,
          ),
        );
      } catch (error, stackTrace) {
        if (_isStaleOrClosed(epoch, cancelToken)) {
          return;
        }

        final failure = AppFailureMapper.mapError(error, stackTrace);
        if (failure.code == 'REQUEST_CANCELLED') {
          return;
        }

        if (failure is AuthenticationFailure) {
          await _safelyClearLocalSession();
          if (_isStaleOrClosed(epoch, cancelToken)) {
            return;
          }
          _safeEmit(AuthUnauthenticated(failure: failure));
        } else {
          // Password incorrect or server error: user remains authenticated
          _safeEmit(AuthAuthenticated(user: currentUser, failure: failure));
        }
      } finally {
        if (identical(_mutationCancelToken, cancelToken)) {
          _mutationCancelToken = null;
        }
        if (identical(_inFlightMutation, future)) {
          _inFlightMutation = null;
          _activeMutationType = null;
        }
      }
    }();

    _activeMutationType = AuthOperationType.deleteAccount;
    _inFlightMutation = future;
    return future;
  }

  Future<void> _runAuthMutation({
    required AuthOperationType operation,
    required Future<AuthSessionResponse> Function(CancelToken cancelToken)
    action,
  }) {
    _cancelRestoreIfActive();

    late final Future<void> future;
    future = () async {
      final epoch = ++_authEpoch;
      final cancelToken = CancelToken();
      _mutationCancelToken = cancelToken;

      _safeEmit(AuthOperationInProgress(operation: operation));

      try {
        final session = await action(cancelToken);
        if (_isStaleOrClosed(epoch, cancelToken)) {
          return;
        }

        _safeEmit(
          AuthAuthenticated(
            user: session.user,
            lastCompletedOperation: operation,
          ),
        );
      } catch (error, stackTrace) {
        if (_isStaleOrClosed(epoch, cancelToken)) {
          return;
        }

        final failure = AppFailureMapper.mapError(error, stackTrace);
        if (failure.code == 'REQUEST_CANCELLED') {
          return;
        }

        _safeEmit(AuthUnauthenticated(failure: failure));
      } finally {
        if (identical(_mutationCancelToken, cancelToken)) {
          _mutationCancelToken = null;
        }
        if (identical(_inFlightMutation, future)) {
          _inFlightMutation = null;
          _activeMutationType = null;
        }
      }
    }();

    _activeMutationType = operation;
    _inFlightMutation = future;
    return future;
  }

  void _cancelRestoreIfActive() {
    final token = _restoreCancelToken;
    if (token != null && !token.isCancelled) {
      token.cancel('Superseded by explicit authentication action.');
    }
    _restoreCancelToken = null;
    _inFlightRestore = null;
  }

  void _cancelActiveNonLogoutOperations() {
    _cancelRestoreIfActive();

    final profileToken = _profileCancelToken;
    if (profileToken != null && !profileToken.isCancelled) {
      profileToken.cancel('Superseded by logout.');
    }
    _profileCancelToken = null;
    _inFlightProfileRefresh = null;

    final mutationToken = _mutationCancelToken;
    if (mutationToken != null && !mutationToken.isCancelled) {
      mutationToken.cancel('Superseded by logout.');
    }
    _mutationCancelToken = null;
    _inFlightMutation = null;
    _activeMutationType = null;
  }

  Future<void> _safelyClearLocalSession() async {
    final clear = _clearLocalSession;
    if (clear == null) {
      return;
    }
    try {
      await clear();
    } catch (_) {
      // Best-effort local cleanup; state still transitions to unauthenticated.
    }
  }

  bool _isStaleOrClosed(int epoch, [CancelToken? token]) {
    if (isClosed || epoch != _authEpoch) {
      return true;
    }
    if (token != null && token.isCancelled) {
      return true;
    }
    return false;
  }

  void _safeEmit(AuthState newState) {
    if (!isClosed) {
      emit(newState);
    }
  }

  @override
  Future<void> close() async {
    _authEpoch++;
    _cancelActiveNonLogoutOperations();
    return super.close();
  }
}
