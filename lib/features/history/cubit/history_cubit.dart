import 'dart:async';

import 'package:boycott_subscription/core/constants/api_constants.dart';
import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/errors/app_failure_mapper.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/features/account/repositories/account_repository.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_cubit.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_state.dart';
import 'package:boycott_subscription/features/catalog/utils/catalog_item_helpers.dart';
import 'package:boycott_subscription/features/history/cubit/history_state.dart';
import 'package:boycott_subscription/features/history/models/history_models.dart';
import 'package:boycott_subscription/features/history/repositories/history_repository.dart';
import 'package:boycott_subscription/features/history/services/history_cache_storage.dart';
import 'package:boycott_subscription/features/playback/bloc/player_bloc.dart';
import 'package:boycott_subscription/features/playback/services/playback_telemetry_service.dart';
import 'package:dio/dio.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// State manager for qualified Listening History (`/api/history/recently-played/`
/// and `DELETE /api/history/`), privacy status awareness, and [PlayerBloc]
/// replay.
class HistoryCubit extends Cubit<HistoryState> {
  HistoryCubit({
    required HistoryRepository historyRepository,
    AccountRepository? accountRepository,
    HistoryCacheStorage? cacheStorage,
    AuthCubit? authCubit,
    PlayerBloc? playerBloc,
    PlaybackTelemetryService? telemetryService,
    DateTime Function()? clock,
  }) : _historyRepository = historyRepository,
       _accountRepository = accountRepository,
       _cacheStorage = cacheStorage,
       _authCubit = authCubit,
       _playerBloc = playerBloc,
       _telemetryService = telemetryService,
       _clock = clock ?? DateTime.now,
       _activeUserId = authCubit?.state.user?.id,
       super(const HistoryState.initial()) {
    _bindAuthLifecycle();
  }

  final HistoryRepository _historyRepository;
  final AccountRepository? _accountRepository;
  final HistoryCacheStorage? _cacheStorage;
  final AuthCubit? _authCubit;
  final PlayerBloc? _playerBloc;
  final PlaybackTelemetryService? _telemetryService;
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
        } else if (state.status == HistoryStatus.initial ||
            state.status == HistoryStatus.unauthenticated) {
          unawaited(loadHistory());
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
        const HistoryState(
          status: HistoryStatus.unauthenticated,
          error: AuthenticationFailure(
            message: 'Sign in to view your listening history.',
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
      emit(const HistoryState.initial());
      await loadHistory(forceRefresh: true);
    }
  }

  /// Loads `GET /api/history/recently-played/` and syncs privacy settings from
  /// `AccountRepository` when available.
  Future<void> loadHistory({bool forceRefresh = false}) {
    if (_inFlightLoad != null) {
      return _inFlightLoad!;
    }
    if (!forceRefresh &&
        !state.isFromCache &&
        (state.status == HistoryStatus.loaded ||
            state.status == HistoryStatus.empty)) {
      return Future<void>.value();
    }
    if (_authCubit?.state is AuthUnauthenticated) {
      _emitSafe(
        const HistoryState(
          status: HistoryStatus.unauthenticated,
          error: AuthenticationFailure(
            message: 'Sign in to view your listening history.',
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
        if (!forceRefresh && !working.hasEntries) {
          final cached = await _cacheStorage?.loadSnapshot(
            expectedUserId: expectedUserId,
          );
          if (_isStale(epoch, cancelToken)) {
            return;
          }
          if (cached != null && cached.entries.isNotEmpty) {
            working = working.copyWith(
              status: HistoryStatus.loaded,
              entries: cached.entries,
              privateListeningMode: cached.privateListeningMode,
              recordListeningHistory: cached.recordListeningHistory,
              isFromCache: true,
              lastUpdatedAt: cached.cachedAt,
            );
          }
        }

        final keepExisting = working.hasEntries;
        _emitSafe(
          working.copyWith(
            status: keepExisting ? working.status : HistoryStatus.loading,
            isRefreshing: keepExisting,
            isTelemetryPrivacySuppressed:
                _telemetryService?.isPrivacySuppressedForSession ??
                working.isTelemetryPrivacySuppressed,
            clearError: true,
            clearMutationError: true,
          ),
        );

        final response = await _historyRepository.getRecentlyPlayed(
          cancelToken: cancelToken,
        );
        if (_isStale(epoch, cancelToken)) {
          return;
        }

        var privateMode = working.privateListeningMode;
        var recordHistory = working.recordListeningHistory;
        final accountRepo = _accountRepository;
        if (accountRepo != null) {
          try {
            final prefs = await accountRepo.getPreferences(
              cancelToken: cancelToken,
            );
            if (!_isStale(epoch, cancelToken)) {
              privateMode =
                  prefs.settingsData?.privateListeningMode ?? privateMode;
              recordHistory =
                  prefs.settingsData?.recordListeningHistory ?? recordHistory;
            }
          } catch (_) {
            // Privacy preferences fetch is non-blocking for history loading.
          }
        }
        if (_isStale(epoch, cancelToken)) {
          return;
        }

        final nextState = working.copyWith(
          status: response.results.isEmpty
              ? HistoryStatus.empty
              : HistoryStatus.loaded,
          entries: response.results,
          isRefreshing: false,
          isFromCache: false,
          privateListeningMode: privateMode,
          recordListeningHistory: recordHistory,
          isTelemetryPrivacySuppressed:
              _telemetryService?.isPrivacySuppressedForSession ??
              working.isTelemetryPrivacySuppressed,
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
            HistoryState(status: HistoryStatus.unauthenticated, error: failure),
          );
          return;
        }

        final nextStatus = failure is NetworkFailure
            ? HistoryStatus.offline
            : (state.hasEntries ? state.status : HistoryStatus.error);
        _emitSafe(
          state.copyWith(
            status: state.hasEntries && failure is! NetworkFailure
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

  /// Refreshes recently played entries from the backend.
  Future<void> refresh() => loadHistory(forceRefresh: true);

  /// Clears backend listening history (`DELETE /api/history/`) and purges any
  /// cached history snapshot cleanly.
  Future<ClearHistoryResponse?> clearHistory() async {
    if (_authCubit?.state is AuthUnauthenticated) {
      _emitSafe(
        state.copyWith(
          mutationError: const AuthenticationFailure(
            message: 'Sign in to clear listening history.',
            code: ApiErrorCodes.unauthorized,
            statusCode: 401,
          ),
        ),
      );
      return null;
    }
    if (state.isClearing) {
      return null;
    }

    _emitSafe(state.copyWith(isClearing: true, clearMutationError: true));
    final epoch = _epoch;
    try {
      final result = await _historyRepository.clearHistory();
      if (isClosed || epoch != _epoch) {
        return null;
      }
      if (!result.cleared) {
        _emitSafe(
          state.copyWith(
            isClearing: false,
            mutationError: const UnexpectedFailure(
              message: 'History could not be cleared on the server.',
              code: 'HISTORY_NOT_CLEARED',
            ),
          ),
        );
        return result;
      }

      await _cacheStorage?.clear();
      if (isClosed || epoch != _epoch) {
        return null;
      }
      _emitSafe(
        state.copyWith(
          status: HistoryStatus.empty,
          entries: const <HistoryTrackEntry>[],
          isClearing: false,
          isFromCache: false,
          lastClearedCount: result.deletedCount,
          lastUpdatedAt: _clock().toUtc(),
          clearError: true,
          clearMutationError: true,
        ),
      );
      return result;
    } catch (error, stackTrace) {
      if (isClosed || epoch != _epoch) {
        return null;
      }
      _emitSafe(
        state.copyWith(
          isClearing: false,
          mutationError: AppFailureMapper.mapError(error, stackTrace),
        ),
      );
      return null;
    }
  }

  /// Refreshes privacy suppression flags from [AccountRepository] and active
  /// telemetry state.
  Future<void> syncPrivacyPreferences() async {
    final accountRepo = _accountRepository;
    bool? privateMode = state.privateListeningMode;
    bool? recordHistory = state.recordListeningHistory;
    if (accountRepo != null && _authCubit?.state is! AuthUnauthenticated) {
      try {
        final prefs = await accountRepo.getPreferences();
        privateMode = prefs.settingsData?.privateListeningMode ?? privateMode;
        recordHistory =
            prefs.settingsData?.recordListeningHistory ?? recordHistory;
      } catch (_) {}
    }
    _emitSafe(
      state.copyWith(
        privateListeningMode: privateMode,
        recordListeningHistory: recordHistory,
        isTelemetryPrivacySuppressed:
            _telemetryService?.isPrivacySuppressedForSession ??
            state.isTelemetryPrivacySuppressed,
      ),
    );
  }

  /// Updates telemetry privacy notice state when `PlaybackTelemetryService`
  /// observes `{"recorded": false, "reason": "privacy_setting"}`.
  void applyTelemetryPrivacyStatus(bool suppressed) {
    if (state.isTelemetryPrivacySuppressed != suppressed) {
      _emitSafe(state.copyWith(isTelemetryPrivacySuppressed: suppressed));
    }
  }

  /// Immediately synchronizes local privacy settings (`privateListeningMode`,
  /// `recordListeningHistory`, and telemetry suppression) from `SettingsCubit`.
  void applyLocalPrivacyPreferences({
    bool? privateListeningMode,
    bool? recordListeningHistory,
    bool? isTelemetryPrivacySuppressed,
  }) {
    final nextPrivate = privateListeningMode ?? state.privateListeningMode;
    final nextRecord = recordListeningHistory ?? state.recordListeningHistory;
    final nextSuppressed =
        isTelemetryPrivacySuppressed ??
        (_telemetryService?.isPrivacySuppressedForSession ??
            state.isTelemetryPrivacySuppressed);
    if (nextPrivate == state.privateListeningMode &&
        nextRecord == state.recordListeningHistory &&
        nextSuppressed == state.isTelemetryPrivacySuppressed) {
      return;
    }
    _emitSafe(
      state.copyWith(
        privateListeningMode: nextPrivate,
        recordListeningHistory: nextRecord,
        isTelemetryPrivacySuppressed: nextSuppressed,
      ),
    );
  }

  /// Replays a history entry within the history list queue via [PlayerBloc].
  void playEntry(HistoryTrackEntry entry) {
    final index = state.entries.indexWhere(
      (candidate) =>
          (entry.id != null && candidate.id == entry.id) ||
          candidate.song.effectiveProviderId == entry.song.effectiveProviderId,
    );
    playAllFrom(index >= 0 ? index : 0);
  }

  /// Replays the recently played list starting at [startIndex] via [PlayerBloc].
  void playAllFrom(int startIndex) {
    final songs = state.entries
        .map((entry) => entry.song)
        .toList(growable: false);
    if (songs.isEmpty) {
      return;
    }
    CatalogItemHelpers.playSongs(
      _playerBloc,
      songs,
      initialIndex: startIndex,
      sourceContext: 'history_recently_played',
    );
  }

  /// Adds a track from listening history to the active [PlayerBloc] queue.
  void addToQueue(NormalizedSong song, {bool playNext = false}) {
    CatalogItemHelpers.enqueueSong(
      _playerBloc,
      song,
      playNext: playNext,
      sourceContext: 'history_recently_played',
    );
  }

  void clearMutationError() {
    if (state.mutationError != null) {
      _emitSafe(state.copyWith(clearMutationError: true));
    }
  }

  Future<void> _persistCache(HistoryState target) async {
    final storage = _cacheStorage;
    if (storage == null) {
      return;
    }
    try {
      await storage.saveSnapshot(
        HistoryCacheSnapshot(
          userId: _authCubit?.state.user?.id ?? _activeUserId,
          entries: target.entries,
          privateListeningMode: target.privateListeningMode,
          recordListeningHistory: target.recordListeningHistory,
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
      _cancelToken!.cancel('Superseded by newer history request.');
    }
    _cancelToken = null;
  }

  void _emitSafe(HistoryState nextState) {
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
