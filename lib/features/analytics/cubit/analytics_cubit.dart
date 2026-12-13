import 'dart:async';

import 'package:boycott_subscription/core/constants/api_constants.dart';
import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/errors/app_failure_mapper.dart';
import 'package:boycott_subscription/features/analytics/cubit/analytics_state.dart';
import 'package:boycott_subscription/features/analytics/repositories/analytics_repository.dart';
import 'package:boycott_subscription/features/analytics/services/analytics_cache_storage.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_cubit.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_state.dart';
import 'package:dio/dio.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// State manager for user Listening Analytics (`/api/analytics/summary/`),
/// supporting offline user-scoped caching, request deduplication, and strict
/// session isolation on sign-out or account switching.
class AnalyticsCubit extends Cubit<AnalyticsState> {
  AnalyticsCubit({
    required AnalyticsRepository analyticsRepository,
    AnalyticsCacheStorage? cacheStorage,
    AuthCubit? authCubit,
    DateTime Function()? clock,
  }) : _analyticsRepository = analyticsRepository,
       _cacheStorage = cacheStorage,
       _authCubit = authCubit,
       _clock = clock ?? DateTime.now,
       _activeUserId = authCubit?.state.user?.id,
       super(const AnalyticsState.initial()) {
    _bindAuthLifecycle();
  }

  final AnalyticsRepository _analyticsRepository;
  final AnalyticsCacheStorage? _cacheStorage;
  final AuthCubit? _authCubit;
  final DateTime Function() _clock;

  StreamSubscription<AuthState>? _authSubscription;
  int? _activeUserId;
  int _epoch = 0;
  CancelToken? _cancelToken;
  Future<void>? _inFlightLoad;

  void _bindAuthLifecycle() {
    final auth = _authCubit;
    if (auth == null) {
      return;
    }
    _authSubscription = auth.stream.listen((authState) {
      if (isClosed) {
        return;
      }
      if (authState is AuthUnauthenticated) {
        unawaited(_handleSignedOut());
        return;
      }
      if (authState is AuthAuthenticated) {
        final nextUserId = authState.user.id;
        final userChanged =
            _activeUserId != null && _activeUserId != nextUserId;
        _activeUserId = nextUserId;
        if (userChanged) {
          unawaited(_resetForAccountChange());
        } else if (state.status == AnalyticsStatus.initial ||
            state.status == AnalyticsStatus.unauthenticated) {
          unawaited(loadSummary());
        }
      }
    });
  }

  Future<void> _handleSignedOut() async {
    _activeUserId = null;
    _epoch++;
    _cancelActiveRequest();
    await _cacheStorage?.clear();
    if (!isClosed) {
      emit(
        const AnalyticsState(
          status: AnalyticsStatus.unauthenticated,
          error: AuthenticationFailure(
            message: 'Sign in to view your listening statistics.',
            code: ApiErrorCodes.unauthorized,
            statusCode: 401,
          ),
        ),
      );
    }
  }

  Future<void> _resetForAccountChange() async {
    _epoch++;
    _cancelActiveRequest();
    await _cacheStorage?.clear();
    if (!isClosed) {
      emit(const AnalyticsState.initial());
      await loadSummary(forceRefresh: true);
    }
  }

  /// Loads `GET /api/analytics/summary/`, deduplicating concurrent loads and
  /// falling back safely to user-scoped cached stats when offline.
  Future<void> loadSummary({bool forceRefresh = false}) {
    if (_inFlightLoad != null) {
      return _inFlightLoad!;
    }
    if (!forceRefresh &&
        !state.isFromCache &&
        (state.status == AnalyticsStatus.loaded ||
            state.status == AnalyticsStatus.empty)) {
      return Future<void>.value();
    }
    if (_authCubit?.state is AuthUnauthenticated) {
      _emitSafe(
        const AnalyticsState(
          status: AnalyticsStatus.unauthenticated,
          error: AuthenticationFailure(
            message: 'Sign in to view your listening statistics.',
            code: ApiErrorCodes.unauthorized,
            statusCode: 401,
          ),
        ),
      );
      return Future<void>.value();
    }

    _cancelActiveRequest();
    final epoch = ++_epoch;
    final cancelToken = CancelToken();
    _cancelToken = cancelToken;

    late final Future<void> future;
    future = () async {
      try {
        var working = state;
        final expectedUserId = _authCubit?.state.user?.id ?? _activeUserId;
        if (!forceRefresh && !working.hasSummary) {
          final cached = await _cacheStorage?.loadSnapshot(
            expectedUserId: expectedUserId,
          );
          if (_isStale(epoch, cancelToken)) {
            return;
          }
          if (cached != null) {
            working = working.copyWith(
              status: isAnalyticsSummaryEmpty(cached.summary)
                  ? AnalyticsStatus.empty
                  : AnalyticsStatus.loaded,
              summary: cached.summary,
              isFromCache: true,
              lastUpdatedAt: cached.cachedAt,
            );
          }
        }

        final keepExisting = working.hasSummary;
        _emitSafe(
          working.copyWith(
            status: keepExisting ? working.status : AnalyticsStatus.loading,
            isRefreshing: keepExisting,
            clearError: true,
          ),
        );

        final summary = await _analyticsRepository.getSummary(
          cancelToken: cancelToken,
        );
        if (_isStale(epoch, cancelToken)) {
          return;
        }

        final nextState = working.copyWith(
          status: isAnalyticsSummaryEmpty(summary)
              ? AnalyticsStatus.empty
              : AnalyticsStatus.loaded,
          summary: summary,
          isRefreshing: false,
          isFromCache: false,
          lastUpdatedAt: _clock().toUtc(),
          clearError: true,
        );
        _emitSafe(nextState);
        await _persistCache(nextState);
      } catch (error, stackTrace) {
        if (_isStale(epoch, cancelToken)) {
          return;
        }
        final failure = AppFailureMapper.mapError(error, stackTrace);
        if (failure.code == 'REQUEST_CANCELLED') {
          return;
        }
        if (failure is AuthenticationFailure) {
          await _cacheStorage?.clear();
          if (_isStale(epoch, cancelToken)) {
            return;
          }
          _emitSafe(
            AnalyticsState(
              status: AnalyticsStatus.unauthenticated,
              error: failure,
            ),
          );
          return;
        }

        final nextStatus = failure is NetworkFailure
            ? AnalyticsStatus.offline
            : (state.hasSummary ? state.status : AnalyticsStatus.error);
        _emitSafe(
          state.copyWith(
            status: state.hasSummary && failure is! NetworkFailure
                ? state.status
                : nextStatus,
            isRefreshing: false,
            error: failure,
          ),
        );
      } finally {
        if (identical(_cancelToken, cancelToken)) {
          _cancelToken = null;
        }
        if (identical(_inFlightLoad, future)) {
          _inFlightLoad = null;
        }
      }
    }();

    _inFlightLoad = future;
    return future;
  }

  /// Refreshes analytics summary from the backend.
  Future<void> refresh() => loadSummary(forceRefresh: true);

  Future<void> _persistCache(AnalyticsState target) async {
    final storage = _cacheStorage;
    final summary = target.summary;
    if (storage == null || summary == null) {
      return;
    }
    try {
      await storage.saveSnapshot(
        AnalyticsCacheSnapshot(
          userId: _authCubit?.state.user?.id ?? _activeUserId,
          summary: summary,
          cachedAt: target.lastUpdatedAt ?? _clock().toUtc(),
        ),
      );
    } catch (_) {
      // Cache persistence is best-effort.
    }
  }

  bool _isStale(int epoch, CancelToken token) =>
      isClosed || epoch != _epoch || token.isCancelled;

  void _cancelActiveRequest() {
    if (_cancelToken != null && !_cancelToken!.isCancelled) {
      _cancelToken!.cancel('Superseded by newer analytics request.');
    }
    _cancelToken = null;
  }

  void _emitSafe(AnalyticsState nextState) {
    if (!isClosed) {
      emit(nextState);
    }
  }

  @override
  Future<void> close() async {
    _epoch++;
    _cancelActiveRequest();
    await _authSubscription?.cancel();
    _authSubscription = null;
    return super.close();
  }
}
