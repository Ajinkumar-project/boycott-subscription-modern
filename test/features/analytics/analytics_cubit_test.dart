import 'dart:async';

import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/network/models/auth_models.dart';
import 'package:boycott_subscription/features/analytics/cubit/analytics_cubit.dart';
import 'package:boycott_subscription/features/analytics/cubit/analytics_state.dart';
import 'package:boycott_subscription/features/analytics/models/analytics_models.dart';
import 'package:boycott_subscription/features/analytics/repositories/analytics_repository.dart';
import 'package:boycott_subscription/features/analytics/services/analytics_cache_storage.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_cubit.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_state.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

class _StubAnalyticsRepository implements AnalyticsRepository {
  int getSummaryCalls = 0;
  Future<AnalyticsSummary> Function()? onGetSummary;

  @override
  Future<AnalyticsSummary> getSummary({CancelToken? cancelToken}) {
    getSummaryCalls++;
    if (onGetSummary != null) {
      return onGetSummary!();
    }
    return Future<AnalyticsSummary>.value(
      const AnalyticsSummary(
        qualifiedPlays: 0,
        listeningMinutes: 0,
        favoritesCount: 0,
        savedAlbumsCount: 0,
        followedArtistsCount: 0,
      ),
    );
  }
}

class _MutableAuthCubit extends Fake implements AuthCubit {
  _MutableAuthCubit(this._state);

  final StreamController<AuthState> _controller =
      StreamController<AuthState>.broadcast();
  AuthState _state;

  @override
  AuthState get state => _state;

  @override
  Stream<AuthState> get stream => _controller.stream;

  void emitAuth(AuthState next) {
    _state = next;
    _controller.add(next);
  }

  @override
  Future<void> close() async => _controller.close();
}

void main() {
  late _StubAnalyticsRepository repo;
  late InMemoryAnalyticsCacheStorage cache;
  late _MutableAuthCubit authCubit;
  late AnalyticsCubit cubit;

  setUp(() {
    repo = _StubAnalyticsRepository();
    cache = InMemoryAnalyticsCacheStorage();
    authCubit = _MutableAuthCubit(
      const AuthAuthenticated(
        user: UserProfile(id: 1, email: 'user1@example.com'),
      ),
    );
    cubit = AnalyticsCubit(
      analyticsRepository: repo,
      cacheStorage: cache,
      authCubit: authCubit,
      clock: () => DateTime.utc(2026, 12, 13, 12, 0),
    );
  });

  tearDown(() async {
    await cubit.close();
    await authCubit.close();
  });

  group('AnalyticsCubit', () {
    test('loads analytics summary and persists user-scoped cache', () async {
      repo.onGetSummary = () async => const AnalyticsSummary(
        qualifiedPlays: 42,
        listeningMinutes: 135.5,
        favoritesCount: 12,
        savedAlbumsCount: 4,
        followedArtistsCount: 7,
        topLanguages: <LanguagePlayStat>[
          LanguagePlayStat(language: 'hindi', plays: 24),
          LanguagePlayStat(language: 'english', plays: 18),
        ],
        topArtists: <ArtistPlayStat>[
          ArtistPlayStat(name: 'Artist Alpha', plays: 15),
        ],
      );

      await cubit.loadSummary();

      expect(cubit.state.status, AnalyticsStatus.loaded);
      expect(cubit.state.summary?.qualifiedPlays, 42);
      expect(cubit.state.summary?.listeningMinutes, 135.5);
      expect(cubit.state.summary?.topLanguages.first.language, 'hindi');
      expect(cubit.state.summary?.topArtists.first.name, 'Artist Alpha');

      final cached = await cache.loadSnapshot(expectedUserId: 1);
      expect(cached?.summary.qualifiedPlays, 42);
    });

    test(
      'emits empty state when all metrics are zero and lists are empty without fabricating stats',
      () async {
        repo.onGetSummary = () async =>
            AnalyticsSummary.fromJson(const <String, dynamic>{});

        await cubit.loadSummary();

        expect(cubit.state.status, AnalyticsStatus.empty);
        expect(cubit.state.summary?.qualifiedPlays, 0);
        expect(cubit.state.summary?.topArtists, isEmpty);
      },
    );

    test('deduplicates concurrent loadSummary requests', () async {
      final gate = Completer<AnalyticsSummary>();
      repo.onGetSummary = () => gate.future;

      final f1 = cubit.loadSummary();
      final f2 = cubit.loadSummary();
      await Future<void>.delayed(Duration.zero);
      expect(repo.getSummaryCalls, 1);

      gate.complete(
        const AnalyticsSummary(
          qualifiedPlays: 5,
          listeningMinutes: 15,
          favoritesCount: 1,
          savedAlbumsCount: 0,
          followedArtistsCount: 0,
        ),
      );
      await Future.wait(<Future<void>>[f1, f2]);
      expect(cubit.state.status, AnalyticsStatus.loaded);
    });

    test(
      'uses offline cached stats when network fails and wipes cache on logout/switch',
      () async {
        await cache.saveSnapshot(
          AnalyticsCacheSnapshot(
            userId: 1,
            summary: const AnalyticsSummary(
              qualifiedPlays: 10,
              listeningMinutes: 30,
              favoritesCount: 2,
              savedAlbumsCount: 1,
              followedArtistsCount: 1,
            ),
            cachedAt: DateTime.utc(2026, 12, 13),
          ),
        );
        repo.onGetSummary = () async =>
            throw const NetworkFailure(message: 'Offline');

        await cubit.loadSummary();
        expect(cubit.state.status, AnalyticsStatus.offline);
        expect(cubit.state.isFromCache, isTrue);
        expect(cubit.state.summary?.qualifiedPlays, 10);

        authCubit.emitAuth(const AuthUnauthenticated());
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(cubit.state.status, AnalyticsStatus.unauthenticated);
        expect(await cache.loadSnapshot(expectedUserId: 1), isNull);

        repo.onGetSummary = () async => const AnalyticsSummary(
          qualifiedPlays: 99,
          listeningMinutes: 250,
          favoritesCount: 8,
          savedAlbumsCount: 3,
          followedArtistsCount: 2,
        );
        authCubit.emitAuth(
          const AuthAuthenticated(
            user: UserProfile(id: 2, email: 'user2@example.com'),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(cubit.state.status, AnalyticsStatus.loaded);
        expect(cubit.state.summary?.qualifiedPlays, 99);
      },
    );
  });
}
