import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/network/auth_api_service.dart';
import 'package:boycott_subscription/core/network/models/auth_models.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/features/account/models/user_preferences.dart';
import 'package:boycott_subscription/features/account/repositories/account_repository.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_cubit.dart';
import 'package:boycott_subscription/features/history/cubit/history_cubit.dart';
import 'package:boycott_subscription/features/history/cubit/history_state.dart';
import 'package:boycott_subscription/features/history/models/history_models.dart';
import 'package:boycott_subscription/features/history/repositories/history_repository.dart';
import 'package:boycott_subscription/features/history/services/history_cache_storage.dart';
import 'package:boycott_subscription/features/playback/bloc/player_bloc.dart';
import 'package:boycott_subscription/features/playback/bloc/player_event.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

class _StubAuthApiService implements AuthApiService {
  _StubAuthApiService(this._user);
  final UserProfile _user;

  @override
  Future<AuthSessionResponse> login({
    required String email,
    required String password,
    CancelToken? cancelToken,
  }) async {
    return AuthSessionResponse(
      tokens: const AuthTokens(accessToken: 'acc', refreshToken: 'ref'),
      user: _user,
    );
  }

  @override
  Future<void> logout({CancelToken? cancelToken}) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SpyPlayerBloc implements PlayerBloc {
  final List<PlayerEvent> addedEvents = <PlayerEvent>[];

  @override
  void add(PlayerEvent event) {
    addedEvents.add(event);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeHistoryRepository implements HistoryRepository {
  Future<RecentlyPlayedResponse> Function()? onGetRecentlyPlayed;
  Future<ClearHistoryResponse> Function()? onClearHistory;

  @override
  Future<RecentlyPlayedResponse> getRecentlyPlayed({
    CancelToken? cancelToken,
  }) async {
    if (onGetRecentlyPlayed != null) return onGetRecentlyPlayed!();
    return const RecentlyPlayedResponse();
  }

  @override
  Future<ClearHistoryResponse> clearHistory({CancelToken? cancelToken}) async {
    if (onClearHistory != null) return onClearHistory!();
    return const ClearHistoryResponse(cleared: true, deletedCount: 0);
  }
}

class _FakeAccountRepository implements AccountRepository {
  UserPreferences preferences = const UserPreferences();

  @override
  Future<UserPreferences> getPreferences({CancelToken? cancelToken}) async =>
      preferences;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  const song1 = NormalizedSong(
    id: 'jiosaavn:song:h1',
    provider: 'jiosaavn',
    providerId: 'h1',
    title: 'History Track 1',
  );
  const song2 = NormalizedSong(
    id: 'jiosaavn:song:h2',
    provider: 'jiosaavn',
    providerId: 'h2',
    title: 'History Track 2',
  );

  group('HistoryCubit', () {
    test(
      'loads recently played entries and privacy settings without fabricating tracks',
      () async {
        final historyRepo = _FakeHistoryRepository()
          ..onGetRecentlyPlayed = () async => RecentlyPlayedResponse(
            results: <HistoryTrackEntry>[
              HistoryTrackEntry(id: 1, song: song1, playedSeconds: 140),
              HistoryTrackEntry(id: 2, song: song2, playedSeconds: 95),
            ],
          );
        final accountRepo = _FakeAccountRepository()
          ..preferences = const UserPreferences(
            settingsData: SettingsData(
              privateListeningMode: true,
              recordListeningHistory: false,
            ),
          );
        final cubit = HistoryCubit(
          historyRepository: historyRepo,
          accountRepository: accountRepo,
          cacheStorage: InMemoryHistoryCacheStorage(),
        );

        await cubit.loadHistory();
        expect(cubit.state.status, HistoryStatus.loaded);
        expect(cubit.state.entries, hasLength(2));
        expect(cubit.state.privateListeningMode, isTrue);
        expect(cubit.state.recordListeningHistory, isFalse);
        expect(cubit.state.isRecordingPaused, isTrue);
        await cubit.close();
      },
    );

    test(
      'clears history on backend, purges cache, and handles failures safely',
      () async {
        final cache = InMemoryHistoryCacheStorage();
        final historyRepo = _FakeHistoryRepository();
        historyRepo.onGetRecentlyPlayed = () async => RecentlyPlayedResponse(
          results: <HistoryTrackEntry>[HistoryTrackEntry(id: 1, song: song1)],
        );
        historyRepo.onClearHistory = () async =>
            throw const ServerFailure(message: 'Clear failed');

        final cubit = HistoryCubit(
          historyRepository: historyRepo,
          cacheStorage: cache,
        );

        await cubit.loadHistory();
        expect(cubit.state.entries, hasLength(1));

        final failedRes = await cubit.clearHistory();
        expect(failedRes, isNull);
        expect(cubit.state.entries, hasLength(1));
        expect(cubit.state.mutationError, isA<ServerFailure>());

        historyRepo.onClearHistory = () async =>
            const ClearHistoryResponse(cleared: true, deletedCount: 1);
        final clearedRes = await cubit.clearHistory();
        expect(clearedRes?.cleared, isTrue);
        expect(clearedRes?.deletedCount, 1);
        expect(cubit.state.status, HistoryStatus.empty);
        expect(cubit.state.entries, isEmpty);
        expect(await cache.loadSnapshot(), isNull);
        await cubit.close();
      },
    );

    test('replays entries and enqueues tracks via PlayerBloc', () async {
      final playerBloc = _SpyPlayerBloc();
      final historyRepo = _FakeHistoryRepository()
        ..onGetRecentlyPlayed = () async => RecentlyPlayedResponse(
          results: <HistoryTrackEntry>[
            HistoryTrackEntry(id: 1, song: song1),
            HistoryTrackEntry(id: 2, song: song2),
          ],
        );
      final cubit = HistoryCubit(
        historyRepository: historyRepo,
        playerBloc: playerBloc,
      );

      await cubit.loadHistory();
      cubit.playEntry(cubit.state.entries[1]);
      cubit.addToQueue(song1, playNext: true);

      final setQueue = playerBloc.addedEvents
          .whereType<SetQueueRequested>()
          .single;
      expect(setQueue.initialIndex, 1);
      expect(setQueue.queue, hasLength(2));
      expect(
        playerBloc.addedEvents.whereType<AddToQueueRequested>(),
        hasLength(1),
      );
      await cubit.close();
    });

    test(
      'handles telemetry privacy suppression and clears on auth sign-out',
      () async {
        final authApi = _StubAuthApiService(
          const UserProfile(id: 1, email: 'hist@example.com'),
        );
        final authCubit = AuthCubit(
          authApiService: authApi,
          clearLocalSession: () async {},
        );
        final cache = InMemoryHistoryCacheStorage();
        final historyRepo = _FakeHistoryRepository()
          ..onGetRecentlyPlayed = () async => RecentlyPlayedResponse(
            results: <HistoryTrackEntry>[HistoryTrackEntry(id: 1, song: song1)],
          );

        final cubit = HistoryCubit(
          historyRepository: historyRepo,
          cacheStorage: cache,
          authCubit: authCubit,
        );

        await authCubit.login(email: 'hist@example.com', password: 'secret');
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(cubit.state.entries, hasLength(1));

        cubit.applyTelemetryPrivacyStatus(true);
        expect(cubit.state.isRecordingPaused, isTrue);

        cubit.applyLocalPrivacyPreferences(
          privateListeningMode: false,
          recordListeningHistory: false,
        );
        expect(cubit.state.privateListeningMode, isFalse);
        expect(cubit.state.recordListeningHistory, isFalse);
        expect(cubit.state.isRecordingPaused, isTrue);

        await authCubit.logout();
        await Future<void>.delayed(Duration.zero);
        expect(cubit.state.status, HistoryStatus.unauthenticated);
        expect(cubit.state.entries, isEmpty);
        expect(await cache.loadSnapshot(), isNull);

        await cubit.close();
        await authCubit.close();
      },
    );
  });
}
