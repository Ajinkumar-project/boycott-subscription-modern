import 'dart:async';

import 'package:boycott_subscription/core/constants/api_constants.dart';
import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/errors/app_failure_mapper.dart';
import 'package:boycott_subscription/features/account/models/user_preferences.dart';
import 'package:boycott_subscription/features/account/repositories/account_repository.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_cubit.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_state.dart';
import 'package:boycott_subscription/features/playback/bloc/player_bloc.dart';
import 'package:boycott_subscription/features/playback/bloc/player_event.dart';
import 'package:boycott_subscription/features/playback/bloc/player_state.dart';
import 'package:boycott_subscription/features/playback/cubit/smart_queue_state.dart';
import 'package:boycott_subscription/features/playback/models/queue_item.dart';
import 'package:boycott_subscription/features/recommendations/cubit/recommendations_cubit.dart';
import 'package:boycott_subscription/features/recommendations/cubit/recommendations_state.dart';
import 'package:boycott_subscription/features/recommendations/models/recommendation_models.dart';
import 'package:boycott_subscription/features/recommendations/repositories/recommendations_repository.dart';
import 'package:dio/dio.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Coordinates Smart Queue 2.0 generation via
/// `GET /api/recommendations/similar/<provider_song_id>/` on top of the single
/// centralized [PlayerBloc] queue, preserving manually queued tracks intact,
/// preventing duplicate entries/requests, and respecting `SettingsData` and
/// recommendation feedback signals.
class SmartQueueCubit extends Cubit<SmartQueueState> {
  SmartQueueCubit({
    required RecommendationsRepository recommendationsRepository,
    required PlayerBloc playerBloc,
    AccountRepository? accountRepository,
    RecommendationsCubit? recommendationsCubit,
    AuthCubit? authCubit,
    this.autoTriggerOnQueueTail = true,
  }) : _recommendationsRepository = recommendationsRepository,
       _playerBloc = playerBloc,
       _accountRepository = accountRepository,
       _recommendationsCubit = recommendationsCubit,
       _authCubit = authCubit,
       _activeUserId = authCubit?.state.user?.id,
       super(const SmartQueueState.initial()) {
    _previousTrack = playerBloc.state.currentTrack;
    _previousStatus = playerBloc.state.status;
    _previousPosition = playerBloc.state.position;
    _previousDuration = playerBloc.state.duration;
    _bindListeners();
  }

  static const int _maxSkippedIds = 25;

  final RecommendationsRepository _recommendationsRepository;
  final PlayerBloc _playerBloc;
  final AccountRepository? _accountRepository;
  final RecommendationsCubit? _recommendationsCubit;
  final AuthCubit? _authCubit;
  final bool autoTriggerOnQueueTail;

  StreamSubscription<AuthState>? _authSubscription;
  StreamSubscription<PlayerState>? _playerSubscription;

  int? _activeUserId;
  int _epoch = 0;
  CancelToken? _generateCancelToken;
  Future<int>? _inFlightGenerate;
  Future<void>? _inFlightPrefsSync;
  UserPreferences? _lastSyncedPreferences;

  QueueItem? _previousTrack;
  PlaybackStatus _previousStatus = PlaybackStatus.idle;
  Duration _previousPosition = Duration.zero;
  Duration _previousDuration = Duration.zero;
  String? _lastAutoSeededTrackId;

  void _bindListeners() {
    final auth = _authCubit;
    if (auth != null) {
      _authSubscription = auth.stream.listen((authState) {
        if (isClosed) {
          return;
        }
        if (authState is AuthUnauthenticated) {
          _resetOnAuthChange(authenticated: false);
          return;
        }
        if (authState is AuthAuthenticated) {
          final nextUserId = authState.user.id;
          final changed = _activeUserId != null && _activeUserId != nextUserId;
          _activeUserId = nextUserId;
          if (changed) {
            _resetOnAuthChange(authenticated: true);
          } else {
            unawaited(syncPreferences());
          }
        }
      });
    }

    _playerSubscription = _playerBloc.stream.listen(_onPlayerStateChanged);
  }

  void _resetOnAuthChange({required bool authenticated}) {
    _epoch++;
    _cancelGenerate();
    _inFlightGenerate = null;
    _inFlightPrefsSync = null;
    _lastSyncedPreferences = null;
    _lastAutoSeededTrackId = null;
    if (!authenticated) {
      _activeUserId = null;
    }
    if (!isClosed) {
      emit(const SmartQueueState.initial());
      if (authenticated) {
        unawaited(syncPreferences());
      }
    }
  }

  void _onPlayerStateChanged(PlayerState nextState) {
    if (isClosed) {
      return;
    }

    final prevTrack = _previousTrack;
    final nextTrack = nextState.currentTrack;

    if (prevTrack != null &&
        nextTrack != null &&
        prevTrack.providerId != nextTrack.providerId) {
      final wasEarlySkip =
          _previousStatus != PlaybackStatus.completed &&
          (_previousDuration > Duration.zero
              ? _previousPosition.inMilliseconds <
                    (_previousDuration.inMilliseconds * 0.75)
              : _previousPosition < const Duration(seconds: 30));
      if (wasEarlySkip) {
        _recordSkippedTrack(prevTrack.providerId);
      }
    }

    _previousTrack = nextTrack;
    _previousStatus = nextState.status;
    _previousPosition = nextState.position;
    _previousDuration = nextState.duration;

    if (!autoTriggerOnQueueTail) {
      return;
    }
    if (!state.smartQueueEnabled || !state.autoplaySimilar) {
      return;
    }
    if (_authCubit != null && _authCubit.state is! AuthAuthenticated) {
      return;
    }
    if (nextTrack == null ||
        nextState.isResolvingSource ||
        nextState.repeatMode != RepeatMode.off) {
      return;
    }
    final currentIdx = nextState.currentIndex;
    if (currentIdx == null || currentIdx < nextState.queue.length - 1) {
      return;
    }
    if (_lastAutoSeededTrackId == nextTrack.providerId ||
        _inFlightGenerate != null) {
      return;
    }

    _lastAutoSeededTrackId = nextTrack.providerId;
    unawaited(generateForCurrentTrack());
  }

  void _recordSkippedTrack(String providerId) {
    final trimmed = providerId.trim();
    if (trimmed.isEmpty) {
      return;
    }
    final nextSkipped = List<String>.from(state.skippedIds)
      ..remove(trimmed)
      ..insert(0, trimmed);
    if (nextSkipped.length > _maxSkippedIds) {
      nextSkipped.removeRange(_maxSkippedIds, nextSkipped.length);
    }
    _emitSafe(state.copyWith(skippedIds: nextSkipped));
  }

  /// Syncs Smart Queue settings (`SettingsData`), preferred languages, explicit
  /// filter, and `recommendationNotes` from `/api/auth/preferences/`.
  Future<void> syncPreferences({bool forceRefresh = false}) {
    final accountRepo = _accountRepository;
    if (accountRepo == null || _authCubit?.state is AuthUnauthenticated) {
      return Future<void>.value();
    }
    if (_inFlightPrefsSync != null && !forceRefresh) {
      return _inFlightPrefsSync!;
    }

    final epoch = _epoch;
    late final Future<void> future;
    future = () async {
      _emitSafe(state.copyWith(isSyncingPreferences: true));
      try {
        final prefs = await accountRepo.getPreferences();
        if (isClosed || epoch != _epoch) {
          return;
        }
        _lastSyncedPreferences = prefs;
        final settings = prefs.settingsData;
        _emitSafe(
          state.copyWith(
            isSyncingPreferences: false,
            smartQueueEnabled:
                settings?.smartQueueEnabled ?? state.smartQueueEnabled,
            autoplaySimilar: settings?.autoplaySimilar ?? state.autoplaySimilar,
            discoveryBalance:
                settings?.discoveryBalance ?? state.discoveryBalance,
            excludeRecent:
                settings?.excludeRecentInSmartQueue ?? state.excludeRecent,
            preferredLanguages: prefs.preferredLanguages,
            explicitEnabled:
                prefs.explicitContentEnabled ?? state.explicitEnabled,
          ),
        );
      } catch (_) {
        if (isClosed || epoch != _epoch) {
          return;
        }
        _emitSafe(state.copyWith(isSyncingPreferences: false));
      } finally {
        if (identical(_inFlightPrefsSync, future)) {
          _inFlightPrefsSync = null;
        }
      }
    }();

    _inFlightPrefsSync = future;
    return future;
  }

  /// Updates `smart_queue_enabled` and persists to backend preferences when
  /// authenticated.
  Future<void> setSmartQueueEnabled(bool enabled) async {
    if (state.smartQueueEnabled == enabled) {
      return;
    }
    _emitSafe(state.copyWith(smartQueueEnabled: enabled));
    await _persistSettingsPatch(smartQueueEnabled: enabled);
  }

  /// Updates `autoplay_similar` and persists to backend preferences when
  /// authenticated.
  Future<void> setAutoplaySimilar(bool enabled) async {
    if (state.autoplaySimilar == enabled) {
      return;
    }
    _emitSafe(state.copyWith(autoplaySimilar: enabled));
    await _persistSettingsPatch(autoplaySimilar: enabled);
  }

  /// Updates `discovery_balance` (0..100) and persists to backend preferences.
  Future<void> setDiscoveryBalance(int balance) async {
    final clamped = balance.clamp(0, 100);
    if (state.discoveryBalance == clamped) {
      return;
    }
    _emitSafe(state.copyWith(discoveryBalance: clamped));
    await _persistSettingsPatch(discoveryBalance: clamped);
  }

  /// Updates `exclude_recent_in_smart_queue` and persists to backend preferences.
  Future<void> setExcludeRecent(bool excludeRecent) async {
    if (state.excludeRecent == excludeRecent) {
      return;
    }
    _emitSafe(state.copyWith(excludeRecent: excludeRecent));
    await _persistSettingsPatch(excludeRecentInSmartQueue: excludeRecent);
  }

  /// Generates similar tracks for `_playerBloc.state.currentTrack`, avoids
  /// duplicates with the active queue and dismissed items, preserves manually
  /// queued tracks intact, and appends the additions via
  /// [AppendSmartQueueTracksRequested]. Returns the count of appended tracks.
  Future<int> generateForCurrentTrack({int limit = 8}) {
    if (_inFlightGenerate != null) {
      return _inFlightGenerate!;
    }

    final currentTrack = _playerBloc.state.currentTrack;
    if (currentTrack == null || currentTrack.providerId.trim().isEmpty) {
      _emitSafe(
        state.copyWith(
          status: SmartQueueStatus.empty,
          lastAddedCount: 0,
          clearError: true,
        ),
      );
      return Future<int>.value(0);
    }

    if (_authCubit?.state is AuthUnauthenticated) {
      _emitSafe(
        state.copyWith(
          status: SmartQueueStatus.error,
          isGenerating: false,
          error: const AuthenticationFailure(
            message: 'Sign in to generate Smart Queue recommendations.',
            code: ApiErrorCodes.unauthorized,
            statusCode: 401,
          ),
        ),
      );
      return Future<int>.value(0);
    }

    final seedId = currentTrack.providerId.trim();
    _cancelGenerate();
    final epoch = _epoch;
    final cancelToken = CancelToken();
    _generateCancelToken = cancelToken;

    late final Future<int> future;
    future = () async {
      _emitSafe(
        state.copyWith(
          status: SmartQueueStatus.loading,
          isGenerating: true,
          lastSeedSongId: seedId,
          clearError: true,
        ),
      );

      try {
        if (_lastSyncedPreferences == null &&
            _accountRepository != null &&
            _authCubit?.state is! AuthUnauthenticated) {
          await syncPreferences();
          if (isClosed || epoch != _epoch || cancelToken.isCancelled) {
            return 0;
          }
        }

        final activeQueueIds = _playerBloc.state.queue
            .map((item) => item.providerId.trim())
            .where((id) => id.isNotEmpty)
            .toList(growable: false);
        final feedback =
            _recommendationsCubit?.state.feedbackSummary ??
            const RecommendationFeedbackSummary();
        final notes = _lastSyncedPreferences?.recommendationNotes;

        final query = SimilarTracksQuery(
          limit: limit,
          exclude: activeQueueIds,
          languages: state.preferredLanguages,
          searches: notes?.recentSearches ?? const <String>[],
          genres: notes?.preferredGenres ?? const <String>[],
          moods: notes?.preferredMoods ?? const <String>[],
          dismissedIds: feedback.dismissedIds,
          moreLikeIds: feedback.moreLikeIds,
          lessLikeIds: feedback.lessLikeIds,
          skippedIds: state.skippedIds,
          discoveryBalance: state.discoveryBalance,
          excludeRecent: state.excludeRecent,
          explicit: state.explicitEnabled,
        );

        final response = await _recommendationsRepository.getSimilarTracks(
          seedId,
          query: query,
          cancelToken: cancelToken,
        );
        if (isClosed || epoch != _epoch || cancelToken.isCancelled) {
          return 0;
        }

        final resolved = resolveSimilarRecommendedTracks(response);
        final currentQueueSet = _playerBloc.state.queue
            .map((item) => item.providerId.trim())
            .where((id) => id.isNotEmpty)
            .toSet();
        final dismissedSet =
            (_recommendationsCubit?.state.dismissedIds ??
            feedback.dismissedIds.toSet());

        final itemsToAdd = <QueueItem>[];
        final nextReasonMap = Map<String, String>.from(state.reasonMap);
        for (final rec in resolved) {
          final id = rec.song.effectiveProviderId.trim();
          if (id.isEmpty ||
              currentQueueSet.contains(id) ||
              dismissedSet.contains(id)) {
            continue;
          }
          currentQueueSet.add(id);
          itemsToAdd.add(
            QueueItem.fromNormalizedSong(
              rec.song,
              sourceContext: 'smart_queue',
            ),
          );
          final trimmedReason = rec.reason?.trim();
          if (trimmedReason != null && trimmedReason.isNotEmpty) {
            nextReasonMap[id] = trimmedReason;
          }
        }

        if (itemsToAdd.isNotEmpty) {
          _playerBloc.add(AppendSmartQueueTracksRequested(itemsToAdd));
        }

        _emitSafe(
          state.copyWith(
            status: itemsToAdd.isEmpty
                ? SmartQueueStatus.empty
                : SmartQueueStatus.ready,
            isGenerating: false,
            lastSeedSongId: seedId,
            lastAddedCount: itemsToAdd.length,
            reasonMap: nextReasonMap,
            clearError: true,
          ),
        );
        return itemsToAdd.length;
      } catch (error, stackTrace) {
        if (isClosed || epoch != _epoch || cancelToken.isCancelled) {
          return 0;
        }
        final failure = AppFailureMapper.mapError(error, stackTrace);
        if (failure.code == 'REQUEST_CANCELLED') {
          return 0;
        }
        _emitSafe(
          state.copyWith(
            status: SmartQueueStatus.error,
            isGenerating: false,
            lastAddedCount: 0,
            error: failure,
          ),
        );
        return 0;
      } finally {
        if (identical(_generateCancelToken, cancelToken)) {
          _generateCancelToken = null;
        }
        if (identical(_inFlightGenerate, future)) {
          _inFlightGenerate = null;
        }
      }
    }();

    _inFlightGenerate = future;
    return future;
  }

  /// Removes an item at [index] from the active [PlayerBloc] queue.
  void removeQueueItem(int index) {
    _playerBloc.add(RemoveFromQueueRequested(index));
  }

  /// Reorders an item in the active [PlayerBloc] queue.
  void reorderQueueItem(int oldIndex, int newIndex) {
    _playerBloc.add(ReorderQueueRequested(oldIndex, newIndex));
  }

  /// Plays the item at [index] in the active [PlayerBloc] queue.
  void playQueueIndex(int index) {
    _playerBloc.add(PlayItemAtIndexRequested(index));
  }

  /// Clears the active [PlayerBloc] queue.
  void clearQueue() {
    _playerBloc.add(const ClearQueueRequested());
  }

  Future<void> _persistSettingsPatch({
    bool? smartQueueEnabled,
    bool? autoplaySimilar,
    int? discoveryBalance,
    bool? excludeRecentInSmartQueue,
  }) async {
    final accountRepo = _accountRepository;
    if (accountRepo == null || _authCubit?.state is AuthUnauthenticated) {
      return;
    }
    try {
      final base = _lastSyncedPreferences?.settingsData;
      final patch = SettingsData(
        smartQueueEnabled: smartQueueEnabled ?? base?.smartQueueEnabled,
        autoplaySimilar: autoplaySimilar ?? base?.autoplaySimilar,
        discoveryBalance: discoveryBalance ?? base?.discoveryBalance,
        excludeRecentInSmartQueue:
            excludeRecentInSmartQueue ?? base?.excludeRecentInSmartQueue,
        preloadNextTrack: base?.preloadNextTrack,
        crossfadeSeconds: base?.crossfadeSeconds,
        skipSilence: base?.skipSilence,
        silenceThresholdDb: base?.silenceThresholdDb,
        silenceSafetyMarginMs: base?.silenceSafetyMarginMs,
        eqPreset: base?.eqPreset,
        eqBands: base?.eqBands,
        defaultVolume: base?.defaultVolume,
        accentColor: base?.accentColor,
        layoutDensity: base?.layoutDensity,
        showLyrics: base?.showLyrics,
        showVisualizers: base?.showVisualizers,
        downloadQuality: base?.downloadQuality,
        downloadQualityRaw: base?.downloadQualityRaw,
        privateListeningMode: base?.privateListeningMode,
        recordListeningHistory: base?.recordListeningHistory,
        personalizeRecommendations: base?.personalizeRecommendations,
        extra: base?.extra ?? const <String, dynamic>{},
      );
      final updated = await accountRepo.updatePreferences(
        UpdatePreferencesRequest(settingsData: patch),
      );
      if (!isClosed) {
        _lastSyncedPreferences = updated;
      }
    } catch (_) {
      // Non-blocking preference persistence; keep local toggle responsive.
    }
  }

  void _cancelGenerate() {
    if (_generateCancelToken != null && !_generateCancelToken!.isCancelled) {
      _generateCancelToken!.cancel('Superseded by newer Smart Queue request.');
    }
    _generateCancelToken = null;
  }

  void _emitSafe(SmartQueueState nextState) {
    if (!isClosed) {
      emit(nextState);
    }
  }

  @override
  Future<void> close() async {
    _epoch++;
    _cancelGenerate();
    await _authSubscription?.cancel();
    _authSubscription = null;
    await _playerSubscription?.cancel();
    _playerSubscription = null;
    return super.close();
  }
}
