import 'dart:async';

import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/network/models/auth_models.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_cubit.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_state.dart';
import 'package:boycott_subscription/features/playback/bloc/player_bloc.dart';
import 'package:boycott_subscription/features/playback/services/audio_playback_driver.dart';
import 'package:boycott_subscription/features/playback/services/boycott_audio_handler.dart';
import 'package:boycott_subscription/features/playback/services/playback_source_resolver.dart';
import 'package:boycott_subscription/features/playback/services/playback_telemetry_service.dart';
import 'package:boycott_subscription/features/recommendations/cubit/recommendations_cubit.dart';
import 'package:boycott_subscription/features/recommendations/cubit/recommendations_state.dart';
import 'package:boycott_subscription/features/recommendations/models/recommendation_models.dart';
import 'package:boycott_subscription/features/recommendations/repositories/recommendations_repository.dart';
import 'package:boycott_subscription/features/recommendations/services/recommendations_cache_storage.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

class _StubRecommendationsRepository implements RecommendationsRepository {
  int getRecommendationsCalls = 0;
  int getMixesCalls = 0;
  int getFeedbackCalls = 0;
  int getSimilarCalls = 0;
  int submitFeedbackCalls = 0;
  int deleteFeedbackCalls = 0;

  String? lastRecommendationsLanguage;
  String? lastSimilarSongId;
  SimilarTracksQuery? lastSimilarQuery;
  RecommendationFeedbackRequest? lastFeedbackRequest;
  String? lastDeletedProviderId;

  Future<RecommendationsResponse> Function(String? language)?
  onGetRecommendations;
  Future<RecommendationMixesResponse> Function()? onGetMixes;
  Future<RecommendationFeedbackSummary> Function()? onGetFeedback;
  Future<RecommendationFeedbackSummary> Function(RecommendationFeedbackRequest)?
  onSubmitFeedback;
  Future<RecommendationFeedbackSummary> Function(String providerId)?
  onDeleteFeedback;
  Future<SimilarTracksResponse> Function(String id, SimilarTracksQuery query)?
  onGetSimilarTracks;

  @override
  Future<RecommendationsResponse> getRecommendations({
    String? language,
    CancelToken? cancelToken,
  }) {
    getRecommendationsCalls++;
    lastRecommendationsLanguage = language;
    if (onGetRecommendations != null) {
      return onGetRecommendations!(language);
    }
    return Future<RecommendationsResponse>.value(
      const RecommendationsResponse(),
    );
  }

  @override
  Future<RecommendationMixesResponse> getMixes({CancelToken? cancelToken}) {
    getMixesCalls++;
    if (onGetMixes != null) {
      return onGetMixes!();
    }
    return Future<RecommendationMixesResponse>.value(
      const RecommendationMixesResponse(),
    );
  }

  @override
  Future<RecommendationFeedbackSummary> getFeedback({
    CancelToken? cancelToken,
  }) {
    getFeedbackCalls++;
    if (onGetFeedback != null) {
      return onGetFeedback!();
    }
    return Future<RecommendationFeedbackSummary>.value(
      const RecommendationFeedbackSummary(),
    );
  }

  @override
  Future<RecommendationFeedbackSummary> submitFeedback(
    RecommendationFeedbackRequest request, {
    CancelToken? cancelToken,
  }) {
    submitFeedbackCalls++;
    lastFeedbackRequest = request;
    if (onSubmitFeedback != null) {
      return onSubmitFeedback!(request);
    }
    return Future<RecommendationFeedbackSummary>.value(
      const RecommendationFeedbackSummary(),
    );
  }

  @override
  Future<RecommendationFeedbackSummary> deleteFeedback(
    String providerId, {
    CancelToken? cancelToken,
  }) {
    deleteFeedbackCalls++;
    lastDeletedProviderId = providerId;
    if (onDeleteFeedback != null) {
      return onDeleteFeedback!(providerId);
    }
    return Future<RecommendationFeedbackSummary>.value(
      const RecommendationFeedbackSummary(),
    );
  }

  @override
  Future<SimilarTracksResponse> getSimilarTracks(
    String providerSongId, {
    SimilarTracksQuery query = const SimilarTracksQuery(),
    CancelToken? cancelToken,
  }) {
    getSimilarCalls++;
    lastSimilarSongId = providerSongId;
    lastSimilarQuery = query;
    if (onGetSimilarTracks != null) {
      return onGetSimilarTracks!(providerSongId, query);
    }
    return Future<SimilarTracksResponse>.value(const SimilarTracksResponse());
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
  Future<void> close() async {
    await _controller.close();
  }
}

class _FakePlayerBloc extends Fake implements PlayerBloc {
  final List<dynamic> events = <dynamic>[];

  @override
  void add(dynamic event) {
    events.add(event);
  }
}

NormalizedSong _song(String id, String title, {String? artist}) {
  return NormalizedSong(
    id: 'jiosaavn:song:$id',
    provider: 'jiosaavn',
    providerId: id,
    title: title,
    artists: artist != null
        ? <SongArtistRef>[SongArtistRef(id: 'art-$id', name: artist)]
        : const <SongArtistRef>[],
  );
}

void main() {
  late _StubRecommendationsRepository repo;
  late InMemoryRecommendationsCacheStorage cache;
  late _MutableAuthCubit authCubit;
  late _FakePlayerBloc playerBloc;
  late RecommendationsCubit cubit;

  setUp(() {
    repo = _StubRecommendationsRepository();
    cache = InMemoryRecommendationsCacheStorage();
    authCubit = _MutableAuthCubit(
      const AuthAuthenticated(
        user: UserProfile(id: 1, email: 'user1@example.com'),
      ),
    );
    playerBloc = _FakePlayerBloc();
    cubit = RecommendationsCubit(
      recommendationsRepository: repo,
      cacheStorage: cache,
      authCubit: authCubit,
      playerBloc: playerBloc,
      clock: () => DateTime.utc(2026, 12, 13, 12, 0),
    );
  });

  tearDown(() async {
    await cubit.close();
    await authCubit.close();
  });

  group('RecommendationsCubit', () {
    test(
      'loads personalized feed, mixes, and feedback and caches snapshot',
      () async {
        repo.onGetRecommendations = (lang) async => RecommendationsResponse(
          coldStart: false,
          label: 'Tailored For You',
          results: <RecommendedTrack>[
            RecommendedTrack(
              song: _song('s1', 'Track One', artist: 'Artist A'),
              reason: 'Because you played Artist A',
              score: 0.94,
            ),
          ],
        );
        repo.onGetMixes = () async => RecommendationMixesResponse(
          mixes: <CuratedMix>[
            CuratedMix(
              id: 'daily_discovery',
              title: 'Daily Discovery Mix',
              subtitle: 'Fresh picks for today',
              songs: <NormalizedSong>[_song('m1', 'Mix Song')],
            ),
          ],
        );
        repo.onGetFeedback = () async => const RecommendationFeedbackSummary(
          moreLikeIds: <String>['s1'],
          items: <RecommendationFeedbackItem>[
            RecommendationFeedbackItem(
              providerId: 's1',
              feedbackType: RecommendationFeedbackType.moreLike,
              title: 'Track One',
            ),
          ],
        );

        await cubit.loadFeed(language: 'hindi');

        expect(cubit.state.status, RecommendationsStatus.loaded);
        expect(cubit.state.selectedLanguage, 'hindi');
        expect(cubit.state.label, 'Tailored For You');
        expect(cubit.state.coldStart, isFalse);
        expect(cubit.state.visibleTracks, hasLength(1));
        expect(cubit.state.mixes, hasLength(1));
        expect(
          cubit.state.feedbackFor('s1'),
          RecommendationFeedbackType.moreLike,
        );
        expect(repo.lastRecommendationsLanguage, 'hindi');

        final cached = await cache.loadSnapshot(expectedUserId: 1);
        expect(cached, isNotNull);
        expect(cached!.tracks, hasLength(1));
        expect(cached.mixes, hasLength(1));
      },
    );

    test(
      'deduplicates concurrent loadRecommendations calls for same language',
      () async {
        final gate = Completer<RecommendationsResponse>();
        repo.onGetRecommendations = (_) => gate.future;

        final f1 = cubit.loadRecommendations(language: 'tamil');
        final f2 = cubit.loadRecommendations(language: 'tamil');
        await Future<void>.delayed(Duration.zero);

        expect(repo.getRecommendationsCalls, 1);
        gate.complete(const RecommendationsResponse());
        await Future.wait(<Future<void>>[f1, f2]);
        expect(cubit.state.status, RecommendationsStatus.empty);
      },
    );

    test('falls back cleanly to user-scoped cache when offline', () async {
      await cache.saveSnapshot(
        RecommendationsCacheSnapshot(
          userId: 1,
          label: 'Cached Picks',
          tracks: <RecommendedTrack>[
            RecommendedTrack(
              song: _song('c1', 'Cached Track'),
              reason: 'Saved offline',
            ),
          ],
          mixes: <CuratedMix>[
            CuratedMix(id: 'deep_cuts', title: 'Deep Cuts & Fresh Finds'),
          ],
          cachedAt: DateTime.utc(2026, 12, 13),
        ),
      );
      repo.onGetRecommendations = (_) async =>
          throw const NetworkFailure(message: 'No internet connection');

      await cubit.loadRecommendations();

      expect(cubit.state.status, RecommendationsStatus.offline);
      expect(cubit.state.isFromCache, isTrue);
      expect(cubit.state.visibleTracks.single.song.title, 'Cached Track');
      expect(cubit.state.mixes.single.title, 'Deep Cuts & Fresh Finds');
    });

    test(
      'submitFeedback performs optimistic update, locks duplicates, and rolls back on failure',
      () async {
        repo.onGetRecommendations = (_) async => RecommendationsResponse(
          results: <RecommendedTrack>[
            RecommendedTrack(song: _song('s1', 'Track One')),
            RecommendedTrack(song: _song('s2', 'Track Two')),
          ],
        );
        await cubit.loadRecommendations();

        final gate = Completer<RecommendationFeedbackSummary>();
        repo.onSubmitFeedback = (_) => gate.future;

        final firstCall = cubit.submitFeedback(
          type: RecommendationFeedbackType.dismiss,
          song: _song('s1', 'Track One'),
        );
        // Duplicate concurrent lock ignores second call for same providerId.
        final duplicateCall = cubit.submitFeedback(
          type: RecommendationFeedbackType.dismiss,
          song: _song('s1', 'Track One'),
        );

        expect(repo.submitFeedbackCalls, 1);
        expect(cubit.state.isFeedbackPending('s1'), isTrue);
        expect(
          cubit.state.visibleTracks.map((t) => t.song.effectiveProviderId),
          ['s2'],
        );

        gate.completeError(const ServerFailure(message: 'Feedback failed'));
        expect(await firstCall, isNull);
        expect(await duplicateCall, isNull);

        // Rolled back cleanly.
        expect(cubit.state.isFeedbackPending('s1'), isFalse);
        expect(
          cubit.state.visibleTracks.map((t) => t.song.effectiveProviderId),
          ['s1', 's2'],
        );
        expect(cubit.state.mutationError?.message, 'Feedback failed');
      },
    );

    test(
      'removeFeedback calls DELETE and adopts refreshed backend summary',
      () async {
        repo.onGetRecommendations = (_) async => RecommendationsResponse(
          results: <RecommendedTrack>[
            RecommendedTrack(song: _song('s1', 'Track One')),
          ],
        );
        repo.onGetFeedback = () async => const RecommendationFeedbackSummary(
          dismissedIds: <String>['s1'],
          items: <RecommendationFeedbackItem>[
            RecommendationFeedbackItem(
              providerId: 's1',
              feedbackType: RecommendationFeedbackType.dismiss,
            ),
          ],
        );
        await cubit.loadFeed();
        expect(cubit.state.visibleTracks, isEmpty);

        repo.onDeleteFeedback = (id) async {
          expect(id, 's1');
          return const RecommendationFeedbackSummary(
            deleted: true,
            dismissedIds: <String>[],
            items: <RecommendationFeedbackItem>[],
          );
        };

        final result = await cubit.removeFeedback('s1');
        expect(result?.deleted, isTrue);
        expect(repo.deleteFeedbackCalls, 1);
        expect(cubit.state.visibleTracks, hasLength(1));
        expect(cubit.state.status, RecommendationsStatus.loaded);
      },
    );

    test(
      'loadSimilarTracks resolves both items and results+reasons and passes feedback IDs',
      () async {
        repo.onGetFeedback = () async => const RecommendationFeedbackSummary(
          dismissedIds: <String>['d1'],
          moreLikeIds: <String>['m1'],
          lessLikeIds: <String>['l1'],
        );
        await cubit.loadFeedback();

        repo.onGetSimilarTracks = (id, query) async {
          return SimilarTracksResponse(
            seedSong: _song(id, 'Seed'),
            label: 'Because you liked Seed',
            results: <NormalizedSong>[
              _song('sim1', 'Similar 1'),
              _song('sim1', 'Similar 1 Duplicate'),
              _song('d1', 'Dismissed Song'),
            ],
            reasons: const <String, String>{'sim1': 'Similar tempo & artist'},
          );
        };

        await cubit.loadSimilarTracks('seed-1');

        expect(repo.lastSimilarSongId, 'seed-1');
        expect(repo.lastSimilarQuery?.dismissedIds, ['d1']);
        expect(repo.lastSimilarQuery?.moreLikeIds, ['m1']);
        expect(repo.lastSimilarQuery?.lessLikeIds, ['l1']);
        expect(cubit.state.similarStatus, RecommendationsStatus.loaded);
        expect(cubit.state.similarTracks, hasLength(2));
        expect(cubit.state.visibleSimilarTracks, hasLength(1));
        expect(
          cubit.state.visibleSimilarTracks.single.reason,
          'Similar tempo & artist',
        );
      },
    );

    test(
      'clears cache and resets state on sign-out and account change',
      () async {
        repo.onGetRecommendations = (_) async => RecommendationsResponse(
          results: <RecommendedTrack>[
            RecommendedTrack(song: _song('u1', 'User1 Track')),
          ],
        );
        await cubit.loadRecommendations();
        expect(await cache.loadSnapshot(expectedUserId: 1), isNotNull);

        authCubit.emitAuth(const AuthUnauthenticated());
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(cubit.state.status, RecommendationsStatus.unauthenticated);
        expect(await cache.loadSnapshot(expectedUserId: 1), isNull);

        repo.onGetRecommendations = (_) async => RecommendationsResponse(
          results: <RecommendedTrack>[
            RecommendedTrack(song: _song('u2', 'User2 Track')),
          ],
        );
        authCubit.emitAuth(
          const AuthAuthenticated(
            user: UserProfile(id: 2, email: 'user2@example.com'),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(cubit.state.visibleTracks.single.song.title, 'User2 Track');
      },
    );

    test('playMix and addToQueue dispatch events to PlayerBloc', () {
      final mix = CuratedMix(
        id: 'daily_mix',
        title: 'Daily Discovery Mix',
        songs: <NormalizedSong>[_song('x1', 'Song X1'), _song('x2', 'Song X2')],
      );

      cubit.playMix(mix, initialIndex: 1);
      cubit.addToQueue(_song('x3', 'Song X3'));

      expect(playerBloc.events, hasLength(2));
    });
  });
}

// Keep unused playback imports resolved cleanly if referenced by type helpers.
// ignore: unused_element
typedef _PlaybackTouch = (
  BoycottAudioHandler,
  PlaybackSourceResolver,
  PlaybackTelemetryService,
  AudioPlaybackDriver,
);
