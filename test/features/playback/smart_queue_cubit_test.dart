import 'dart:async';

import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/network/models/auth_models.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/core/storage/offline_media_storage.dart';
import 'package:boycott_subscription/features/account/models/user_preferences.dart';
import 'package:boycott_subscription/features/account/repositories/account_repository.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_cubit.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_state.dart';
import 'package:boycott_subscription/features/playback/bloc/player_bloc.dart';
import 'package:boycott_subscription/features/playback/bloc/player_event.dart';
import 'package:boycott_subscription/features/playback/cubit/smart_queue_cubit.dart';
import 'package:boycott_subscription/features/playback/cubit/smart_queue_state.dart';
import 'package:boycott_subscription/features/playback/models/playback_models.dart';
import 'package:boycott_subscription/features/playback/models/queue_item.dart';
import 'package:boycott_subscription/features/playback/repositories/playback_repository.dart';
import 'package:boycott_subscription/features/playback/services/audio_playback_driver.dart';
import 'package:boycott_subscription/features/playback/services/boycott_audio_handler.dart';
import 'package:boycott_subscription/features/playback/services/playback_queue_storage.dart';
import 'package:boycott_subscription/features/playback/services/playback_source_resolver.dart';
import 'package:boycott_subscription/features/playback/services/playback_telemetry_service.dart';
import 'package:boycott_subscription/features/recommendations/cubit/recommendations_cubit.dart';
import 'package:boycott_subscription/features/recommendations/models/recommendation_models.dart';
import 'package:boycott_subscription/features/recommendations/repositories/recommendations_repository.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio_background/just_audio_background.dart';

class _StubDriver implements AudioPlaybackDriver {
  final StreamController<DriverPlaybackSnapshot> _snap =
      StreamController<DriverPlaybackSnapshot>.broadcast();
  final StreamController<Duration> _pos =
      StreamController<Duration>.broadcast();
  final StreamController<Duration?> _dur =
      StreamController<Duration?>.broadcast();
  final StreamController<Duration> _buf =
      StreamController<Duration>.broadcast();
  final StreamController<double> _vol = StreamController<double>.broadcast();
  final StreamController<DriverPlaybackError> _err =
      StreamController<DriverPlaybackError>.broadcast();

  @override
  Stream<DriverPlaybackSnapshot> get playbackSnapshotStream => _snap.stream;

  @override
  Stream<Duration> get positionStream => _pos.stream;

  @override
  Stream<Duration?> get durationStream => _dur.stream;

  @override
  Stream<Duration> get bufferedPositionStream => _buf.stream;

  @override
  Stream<double> get volumeStream => _vol.stream;

  @override
  Stream<DriverPlaybackError> get errorStream => _err.stream;

  @override
  bool get playing => false;

  @override
  Duration get position => Duration.zero;

  @override
  Duration? get duration => const Duration(seconds: 180);

  @override
  Future<void> setVolume(double volume) async {}

  @override
  Future<void> setSkipSilence(bool enabled) async {}

  @override
  Future<void> setEqualizerPreset(String preset, {List<num>? bands}) async {}

  @override
  Future<void> setAudioSource({
    required Uri uri,
    required MediaItem mediaItem,
    Duration initialPosition = Duration.zero,
    bool preload = true,
  }) async {}

  @override
  Future<void> play() async {}

  @override
  Future<void> pause() async {}

  @override
  Future<void> seek(Duration position) async {}

  @override
  Future<void> stop() async {}

  @override
  Future<void> dispose() async {
    await _snap.close();
    await _pos.close();
    await _dur.close();
    await _buf.close();
    await _vol.close();
    await _err.close();
  }
}

class _StubPlaybackRepo extends Fake implements PlaybackRepository {
  @override
  Future<PlaybackResolution> resolveStream(
    PlaybackResolveRequest request, {
    CancelToken? cancelToken,
  }) async => PlaybackResolution(
    providerId: request.providerId,
    streamUrl: 'https://stream.example.com/${request.providerId}.mp3?st=abc',
    resolvedStreamUri: Uri.parse(
      'https://stream.example.com/${request.providerId}.mp3?st=abc',
    ),
    selectedQuality: '160',
    durationSeconds: 180,
  );

  @override
  Future<PlaybackTelemetryResponse> recordEvent(
    PlaybackTelemetryRequest request, {
    CancelToken? cancelToken,
  }) async => const PlaybackTelemetryResponse(recorded: true);

  @override
  Future<PlaybackTelemetryResponse> recordProgress(
    PlaybackTelemetryRequest request, {
    CancelToken? cancelToken,
  }) async => const PlaybackTelemetryResponse(recorded: true);
}

class _NoopOfflineStorage extends Fake implements OfflineMediaStorage {
  @override
  bool get isSupported => false;

  @override
  Future<bool> hasAudio(String providerId) async => false;

  @override
  Future<OfflineTrackRecord?> getTrack(String providerId) async => null;

  @override
  Future<String?> resolveAudioLocation(String providerId) async => null;

  @override
  Future<String?> resolveAudioLocationByTitle(String title) async => null;
}

class _NoopQueueStorage implements PlaybackQueueStorage {
  @override
  Future<PlaybackQueueSnapshot?> loadSnapshot() async => null;

  @override
  Future<void> saveSnapshot(PlaybackQueueSnapshot snapshot) async {}

  @override
  Future<void> clear() async {}
}

class _StubRecommendationsRepo implements RecommendationsRepository {
  int getSimilarCalls = 0;
  String? lastSeedId;
  SimilarTracksQuery? lastQuery;
  Future<SimilarTracksResponse> Function(String id, SimilarTracksQuery query)?
  onGetSimilarTracks;

  @override
  Future<SimilarTracksResponse> getSimilarTracks(
    String providerSongId, {
    SimilarTracksQuery query = const SimilarTracksQuery(),
    CancelToken? cancelToken,
  }) {
    getSimilarCalls++;
    lastSeedId = providerSongId;
    lastQuery = query;
    if (onGetSimilarTracks != null) {
      return onGetSimilarTracks!(providerSongId, query);
    }
    return Future<SimilarTracksResponse>.value(const SimilarTracksResponse());
  }

  @override
  Future<RecommendationFeedbackSummary> getFeedback({
    CancelToken? cancelToken,
  }) async => const RecommendationFeedbackSummary();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubAccountRepo implements AccountRepository {
  UserPreferences preferences = const UserPreferences(
    preferredLanguages: <String>['hindi', 'malayalam'],
    explicitContentEnabled: false,
    settingsData: SettingsData(
      smartQueueEnabled: true,
      autoplaySimilar: true,
      discoveryBalance: 70,
      excludeRecentInSmartQueue: true,
    ),
    recommendationNotes: RecommendationNotes(
      recentSearches: <String>['arijit'],
      preferredGenres: <String>['indie'],
      preferredMoods: <String>['chill'],
    ),
  );
  UpdatePreferencesRequest? lastPatch;

  @override
  Future<UserPreferences> getPreferences({CancelToken? cancelToken}) async =>
      preferences;

  @override
  Future<UserPreferences> updatePreferences(
    UpdatePreferencesRequest request, {
    CancelToken? cancelToken,
  }) async {
    lastPatch = request;
    preferences = UserPreferences(
      preferredLanguages:
          request.preferredLanguages ?? preferences.preferredLanguages,
      explicitContentEnabled:
          request.explicitContentEnabled ?? preferences.explicitContentEnabled,
      settingsData: request.settingsData ?? preferences.settingsData,
      recommendationNotes:
          request.recommendationNotes ?? preferences.recommendationNotes,
    );
    return preferences;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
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

NormalizedSong _song(String id, String title) => NormalizedSong(
  id: 'jiosaavn:song:$id',
  provider: 'jiosaavn',
  providerId: id,
  title: title,
  durationSeconds: 180,
);

void main() {
  late _StubDriver driver;
  late PlayerBloc playerBloc;
  late _StubRecommendationsRepo recRepo;
  late _StubAccountRepo accountRepo;
  late RecommendationsCubit recCubit;
  late _MutableAuthCubit authCubit;
  late SmartQueueCubit smartQueueCubit;

  setUp(() async {
    driver = _StubDriver();
    final audioHandler = BoycottAudioHandler(driver: driver);
    playerBloc = PlayerBloc(
      audioHandler: audioHandler,
      sourceResolver: PlaybackSourceResolver(
        offlineStorage: _NoopOfflineStorage(),
        playbackRepository: _StubPlaybackRepo(),
      ),
      telemetryService: PlaybackTelemetryService(
        playbackRepository: _StubPlaybackRepo(),
        queueStorage: InMemoryPlaybackTelemetryQueueStorage(),
      ),
      queueStorage: _NoopQueueStorage(),
    );
    recRepo = _StubRecommendationsRepo();
    accountRepo = _StubAccountRepo();
    authCubit = _MutableAuthCubit(
      const AuthAuthenticated(
        user: UserProfile(id: 5, email: 'listener@example.com'),
      ),
    );
    recCubit = RecommendationsCubit(
      recommendationsRepository: recRepo,
      authCubit: authCubit,
      playerBloc: playerBloc,
    );
    smartQueueCubit = SmartQueueCubit(
      recommendationsRepository: recRepo,
      playerBloc: playerBloc,
      accountRepository: accountRepo,
      recommendationsCubit: recCubit,
      authCubit: authCubit,
      autoTriggerOnQueueTail: false,
    );
  });

  tearDown(() async {
    await smartQueueCubit.close();
    await recCubit.close();
    await playerBloc.close();
    await authCubit.close();
    await driver.dispose();
  });

  group('SmartQueueCubit', () {
    test(
      'generates smart queue from current track, uses preferences, avoids duplicates, and preserves manual tracks',
      () async {
        // Seed queue with current track s1 and manually queued track manual1.
        playerBloc.add(
          SetQueueRequested(
            queue: <QueueItem>[
              QueueItem.fromNormalizedSong(_song('s1', 'Current')),
              QueueItem.fromNormalizedSong(
                _song('manual1', 'Manually Queued'),
                sourceContext: 'manual',
              ),
            ],
            initialIndex: 0,
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 30));

        recRepo.onGetSimilarTracks = (id, query) async {
          return SimilarTracksResponse(
            results: <NormalizedSong>[
              _song('s1', 'Current Duplicate'),
              _song('manual1', 'Manual Duplicate'),
              _song('sq1', 'Smart Track 1'),
              _song('sq2', 'Smart Track 2'),
            ],
            reasons: const <String, String>{
              'sq1': 'Matches chill mood',
              'sq2': 'Same artist vibe',
            },
          );
        };

        final added = await smartQueueCubit.generateForCurrentTrack();

        expect(added, 2);
        expect(recRepo.lastSeedId, 's1');
        expect(recRepo.lastQuery?.discoveryBalance, 70);
        expect(recRepo.lastQuery?.excludeRecent, isTrue);
        expect(recRepo.lastQuery?.explicit, isFalse);
        expect(recRepo.lastQuery?.languages, ['hindi', 'malayalam']);
        expect(recRepo.lastQuery?.genres, ['indie']);
        expect(recRepo.lastQuery?.moods, ['chill']);
        expect(recRepo.lastQuery?.searches, ['arijit']);
        expect(recRepo.lastQuery?.exclude, containsAll(['s1', 'manual1']));

        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(playerBloc.state.queue.map((q) => q.providerId).toList(), [
          's1',
          'manual1',
          'sq1',
          'sq2',
        ]);
        expect(playerBloc.state.queue[1].sourceContext, 'manual');
        expect(playerBloc.state.queue[2].sourceContext, 'smart_queue');
        expect(smartQueueCubit.state.reasonFor('sq1'), 'Matches chill mood');
      },
    );

    test(
      'prevents duplicate concurrent Smart Queue generation requests',
      () async {
        playerBloc.add(
          PlayTrackRequested(
            track: QueueItem.fromNormalizedSong(_song('s1', 'Seed')),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 30));

        final gate = Completer<SimilarTracksResponse>();
        recRepo.onGetSimilarTracks = (_, _) => gate.future;

        final f1 = smartQueueCubit.generateForCurrentTrack();
        final f2 = smartQueueCubit.generateForCurrentTrack();
        await Future<void>.delayed(Duration.zero);

        expect(recRepo.getSimilarCalls, 1);
        gate.complete(
          SimilarTracksResponse(
            results: <NormalizedSong>[_song('sq1', 'Next')],
          ),
        );
        final counts = await Future.wait(<Future<int>>[f1, f2]);
        expect(counts, [1, 1]);
      },
    );

    test(
      'records early skipped tracks and passes skippedIds in subsequent query',
      () async {
        playerBloc.add(
          SetQueueRequested(
            queue: <QueueItem>[
              QueueItem.fromNormalizedSong(_song('s1', 'Skip Me')),
              QueueItem.fromNormalizedSong(_song('s2', 'Next Track')),
            ],
            initialIndex: 0,
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 30));

        playerBloc.add(const NextTrackRequested());
        await Future<void>.delayed(const Duration(milliseconds: 30));

        expect(smartQueueCubit.state.skippedIds, contains('s1'));

        await smartQueueCubit.generateForCurrentTrack();
        expect(recRepo.lastQuery?.skippedIds, contains('s1'));
      },
    );

    test(
      'handles empty responses and backend errors gracefully without disturbing queue',
      () async {
        playerBloc.add(
          PlayTrackRequested(
            track: QueueItem.fromNormalizedSong(_song('s1', 'Playing')),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 30));

        recRepo.onGetSimilarTracks = (_, _) async =>
            const SimilarTracksResponse();
        expect(await smartQueueCubit.generateForCurrentTrack(), 0);
        expect(smartQueueCubit.state.status, SmartQueueStatus.empty);

        recRepo.onGetSimilarTracks = (_, _) async =>
            throw const ServerFailure(message: 'Similar endpoint unavailable');
        expect(await smartQueueCubit.generateForCurrentTrack(), 0);
        expect(smartQueueCubit.state.status, SmartQueueStatus.error);
        expect(
          smartQueueCubit.state.error?.message,
          'Similar endpoint unavailable',
        );
        expect(playerBloc.state.currentTrack?.providerId, 's1');
      },
    );

    test(
      'persists Smart Queue settings updates through AccountRepository',
      () async {
        await smartQueueCubit.syncPreferences();
        await smartQueueCubit.setSmartQueueEnabled(false);
        await smartQueueCubit.setDiscoveryBalance(85);

        expect(smartQueueCubit.state.smartQueueEnabled, isFalse);
        expect(smartQueueCubit.state.discoveryBalance, 85);
        expect(accountRepo.lastPatch?.settingsData?.smartQueueEnabled, isFalse);
        expect(accountRepo.lastPatch?.settingsData?.discoveryBalance, 85);
      },
    );

    test(
      'auto-triggers once when reaching the tail of queue with smartQueueEnabled',
      () async {
        final autoCubit = SmartQueueCubit(
          recommendationsRepository: recRepo,
          playerBloc: playerBloc,
          accountRepository: accountRepo,
          recommendationsCubit: recCubit,
          authCubit: authCubit,
          autoTriggerOnQueueTail: true,
        );

        recRepo.onGetSimilarTracks = (_, _) async => SimilarTracksResponse(
          results: <NormalizedSong>[_song('auto1', 'Auto Queued')],
        );

        playerBloc.add(
          PlayTrackRequested(
            track: QueueItem.fromNormalizedSong(_song('tail1', 'Tail Track')),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));

        expect(recRepo.getSimilarCalls, 1);
        expect(playerBloc.state.queue.map((q) => q.providerId).toList(), [
          'tail1',
          'auto1',
        ]);

        await autoCubit.close();
      },
    );
  });
}
