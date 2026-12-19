import 'dart:io';

import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/features/playback/models/playback_models.dart';
import 'package:boycott_subscription/features/playback/models/queue_item.dart';
import 'package:boycott_subscription/features/playback/repositories/playback_repository.dart';
import 'package:boycott_subscription/features/playback/services/playback_telemetry_service.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

class _RecordingTelemetryPlaybackRepository implements PlaybackRepository {
  final List<(String endpoint, PlaybackTelemetryRequest request)> sent =
      <(String, PlaybackTelemetryRequest)>[];

  bool throwNetworkError = false;
  bool respondPrivacyDisabled = false;

  @override
  Future<PlaybackTelemetryResponse> recordEvent(
    PlaybackTelemetryRequest request, {
    CancelToken? cancelToken,
  }) async {
    if (throwNetworkError) {
      throw const NetworkFailure(message: 'Offline');
    }
    sent.add(('events', request));
    if (respondPrivacyDisabled) {
      return const PlaybackTelemetryResponse(
        recorded: false,
        reason: 'privacy_setting',
      );
    }
    return PlaybackTelemetryResponse(
      recorded: true,
      event: PlaybackEventRecord(
        id: sent.length,
        sessionId: request.sessionId,
        playedSeconds: request.playedSeconds,
        lastPositionSeconds: request.positionSeconds,
        completed: request.completed,
        skipped: request.skipped,
      ),
    );
  }

  @override
  Future<PlaybackTelemetryResponse> recordProgress(
    PlaybackTelemetryRequest request, {
    CancelToken? cancelToken,
  }) async {
    if (throwNetworkError) {
      throw const NetworkFailure(message: 'Offline');
    }
    sent.add(('progress', request));
    if (respondPrivacyDisabled) {
      return const PlaybackTelemetryResponse(
        recorded: false,
        reason: 'privacy_setting',
      );
    }
    return PlaybackTelemetryResponse(
      recorded: true,
      event: PlaybackEventRecord(
        id: sent.length,
        sessionId: request.sessionId,
        playedSeconds: request.playedSeconds,
        lastPositionSeconds: request.positionSeconds,
        completed: request.completed,
        skipped: request.skipped,
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

QueueItem _makeTrack(String id) {
  return QueueItem.fromNormalizedSong(
    NormalizedSong(
      id: 'jiosaavn:song:$id',
      provider: 'jiosaavn',
      providerId: id,
      title: 'Song $id',
      artists: const <SongArtistRef>[SongArtistRef(id: 'a1', name: 'Artist')],
    ),
    sourceContext: 'home_trending',
  );
}

void main() {
  group('PlaybackTelemetryService', () {
    late DateTime now;
    late _RecordingTelemetryPlaybackRepository repo;
    late InMemoryPlaybackTelemetryQueueStorage queueStorage;
    late PlaybackTelemetryService service;

    setUp(() {
      now = DateTime.utc(2026, 12, 12, 10, 0, 0);
      repo = _RecordingTelemetryPlaybackRepository();
      queueStorage = InMemoryPlaybackTelemetryQueueStorage();
      service = PlaybackTelemetryService(
        playbackRepository: repo,
        queueStorage: queueStorage,
        progressInterval: const Duration(seconds: 15),
        clock: () => now,
      );
    });

    test(
      'generates unique session_id and deduplicates start, completion, and skip',
      () async {
        final track = _makeTrack('t1');

        await service.onTrackStarted(track);
        final firstSession = service.currentSessionId;
        await service.onTrackStarted(track); // duplicate start suppressed

        now = now.add(const Duration(seconds: 40));
        await service.onCompleted(const Duration(seconds: 40));
        await service.onCompleted(const Duration(seconds: 40)); // deduped
        await service.onSkipped(
          const Duration(seconds: 40),
        ); // ignored after completed

        expect(firstSession, isNotNull);
        expect(repo.sent, hasLength(2));
        expect(repo.sent[0].$1, 'events');
        expect(repo.sent[0].$2.sessionId, firstSession);
        expect(repo.sent[0].$2.completed, isFalse);
        expect(repo.sent[0].$2.skipped, isFalse);
        expect(repo.sent[1].$1, 'events');
        expect(repo.sent[1].$2.sessionId, firstSession);
        expect(repo.sent[1].$2.completed, isTrue);
        expect(repo.sent[1].$2.playedSeconds, 40);

        // Next track opens a fresh session ID.
        await service.onTrackStarted(_makeTrack('t2'));
        expect(service.currentSessionId, isNot(firstSession));
      },
    );

    test(
      'throttles progress heartbeats to configured interval instead of firing every second',
      () async {
        final track = _makeTrack('t_throttle');
        await service.onTrackStarted(track);

        // Advance 1s at a time for 14 seconds -> zero progress requests.
        for (var sec = 1; sec <= 14; sec++) {
          now = now.add(const Duration(seconds: 1));
          await service.onPositionUpdated(
            Duration(seconds: sec),
            isPlaying: true,
          );
        }
        expect(repo.sent.where((entry) => entry.$1 == 'progress'), isEmpty);

        // Crossing 15s threshold dispatches one progress event.
        now = now.add(const Duration(seconds: 1));
        await service.onPositionUpdated(
          const Duration(seconds: 15),
          isPlaying: true,
        );
        expect(
          repo.sent.where((entry) => entry.$1 == 'progress'),
          hasLength(1),
        );

        // Additional 14s produces no second heartbeat until 30s.
        now = now.add(const Duration(seconds: 10));
        await service.onPositionUpdated(
          const Duration(seconds: 25),
          isPlaying: true,
        );
        expect(
          repo.sent.where((entry) => entry.$1 == 'progress'),
          hasLength(1),
        );

        now = now.add(const Duration(seconds: 5));
        await service.onPositionUpdated(
          const Duration(seconds: 30),
          isPlaying: true,
        );
        expect(
          repo.sent.where((entry) => entry.$1 == 'progress'),
          hasLength(2),
        );
      },
    );

    test('records pause, resume, and single skip payload cleanly', () async {
      final track = _makeTrack('t_skip');
      await service.onTrackStarted(track);

      now = now.add(const Duration(seconds: 10));
      await service.onPaused(const Duration(seconds: 10));

      now = now.add(const Duration(seconds: 20)); // paused for 20s
      await service.onResumed(const Duration(seconds: 10));

      now = now.add(const Duration(seconds: 5));
      await service.onSkipped(const Duration(seconds: 15));
      await service.onSkipped(const Duration(seconds: 15)); // deduped

      expect(repo.sent, hasLength(4));
      expect(repo.sent[1].$2.playedSeconds, 10);
      expect(repo.sent[2].$2.playedSeconds, 10);
      expect(repo.sent[3].$2.skipped, isTrue);
      expect(repo.sent[3].$2.playedSeconds, 15);
      expect(repo.sent[3].$2.positionSeconds, 15);
    });

    test(
      'handles {"recorded": false, "reason": "privacy_setting"} gracefully without errors',
      () async {
        repo.respondPrivacyDisabled = true;
        final track = _makeTrack('t_privacy');

        await service.onTrackStarted(track);
        expect(service.isPrivacySuppressedForSession, isTrue);

        now = now.add(const Duration(seconds: 20));
        await service.onPositionUpdated(
          const Duration(seconds: 20),
          isPlaying: true,
        );
        await service.onCompleted(const Duration(seconds: 20));

        // Only the initial event ran before suppression kicked in.
        expect(repo.sent, hasLength(1));
        expect(await queueStorage.readAll(), isEmpty);
      },
    );

    test(
      'queues telemetry into Hive offline queue on network failure and flushes FIFO when online',
      () async {
        final hiveDir = Directory.systemTemp.createTempSync('boycott_tele_');
        try {
          Hive.init(hiveDir.path);
          final hiveQueue = HivePlaybackTelemetryQueueStorage();
          final offlineAwareService = PlaybackTelemetryService(
            playbackRepository: repo,
            queueStorage: hiveQueue,
            progressInterval: const Duration(seconds: 15),
            clock: () => now,
          );

          repo.throwNetworkError = true;
          await offlineAwareService.onTrackStarted(_makeTrack('offline_1'));
          now = now.add(const Duration(seconds: 18));
          await offlineAwareService.onPositionUpdated(
            const Duration(seconds: 18),
            isPlaying: true,
          );
          await offlineAwareService.onSkipped(const Duration(seconds: 18));

          final queued = await hiveQueue.readAll();
          expect(queued, hasLength(3));
          expect(queued[0].endpoint, TelemetryEndpoint.events);
          expect(queued[1].endpoint, TelemetryEndpoint.progress);
          expect(queued[2].endpoint, TelemetryEndpoint.events);
          expect(queued[2].payload['skipped'], isTrue);

          // Connectivity recovers -> FIFO flush.
          repo.throwNetworkError = false;
          final flushed = await offlineAwareService.flushPending();
          expect(flushed, 3);
          expect(await hiveQueue.readAll(), isEmpty);
          expect(repo.sent, hasLength(3));
          expect(repo.sent[0].$1, 'events');
          expect(repo.sent[1].$1, 'progress');
          expect(repo.sent[2].$1, 'events');
          expect(repo.sent[2].$2.skipped, isTrue);
        } finally {
          await Hive.close();
          if (hiveDir.existsSync()) {
            hiveDir.deleteSync(recursive: true);
          }
        }
      },
    );

    test(
      'setLocalPrivacySuppression blocks events, progress, and flush across resetSession until disabled',
      () async {
        service.setLocalPrivacySuppression(true);
        expect(service.isLocallyPrivacySuppressed, isTrue);
        expect(service.isPrivacySuppressedForSession, isTrue);

        await service.onTrackStarted(_makeTrack('priv_1'));
        now = now.add(const Duration(seconds: 20));
        await service.onPositionUpdated(
          const Duration(seconds: 20),
          isPlaying: true,
        );
        await service.onPaused(const Duration(seconds: 20));
        await service.onCompleted(const Duration(seconds: 20));
        expect(repo.sent, isEmpty);

        // Persists across session reset.
        service.resetSession();
        expect(service.isPrivacySuppressedForSession, isTrue);
        await service.onTrackStarted(_makeTrack('priv_2'));
        expect(repo.sent, isEmpty);

        // Enqueued offline telemetry is also not flushed while suppressed.
        await queueStorage.enqueue(
          QueuedTelemetryEntry(
            endpoint: TelemetryEndpoint.events,
            payload: PlaybackTelemetryRequest(
              sessionId: 'queued_s1',
              providerId: 'q_1',
              playedSeconds: 10,
              positionSeconds: 10,
              completed: false,
              skipped: false,
            ).toJson(),
            queuedAt: now,
          ),
        );
        expect(await service.flushPending(), 0);
        expect(repo.sent, isEmpty);

        // Re-enabling telemetry resumes normal event recording.
        service.resetSession();
        service.setLocalPrivacySuppression(false);
        await service.onTrackStarted(_makeTrack('priv_3'));
        expect(repo.sent, hasLength(1));
      },
    );
  });
}
