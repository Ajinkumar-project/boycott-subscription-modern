import 'dart:io';
import 'dart:typed_data';

import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/core/storage/offline_media_storage.dart';
import 'package:boycott_subscription/core/storage/offline_media_storage_io.dart';
import 'package:boycott_subscription/core/storage/offline_media_storage_web.dart';
import 'package:boycott_subscription/features/account/models/user_preferences.dart';
import 'package:boycott_subscription/features/playback/models/playback_models.dart';
import 'package:boycott_subscription/features/playback/models/queue_item.dart';
import 'package:boycott_subscription/features/playback/repositories/playback_repository.dart';
import 'package:boycott_subscription/features/playback/services/playback_source_resolver.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

class _StubPlaybackRepository implements PlaybackRepository {
  final List<PlaybackResolveRequest> resolveCalls = <PlaybackResolveRequest>[];
  String streamUrlToReturn =
      '/api/playback/stream/track_1/?quality=320&st=ticket_abc_123';
  Uri Function(String)? uriResolver;

  @override
  Future<PlaybackResolution> resolveStream(
    PlaybackResolveRequest request, {
    CancelToken? cancelToken,
  }) async {
    resolveCalls.add(request);
    final uri = resolveStreamUri(streamUrlToReturn);
    return PlaybackResolution(
      provider: 'jiosaavn',
      providerId: request.providerId,
      streamUrl: streamUrlToReturn,
      resolvedStreamUri: uri,
      selectedQuality: request.quality?.wireValue ?? '320',
      durationSeconds: 215,
    );
  }

  @override
  Uri resolveStreamUri(String streamUrlOrPath) {
    if (uriResolver != null) {
      return uriResolver!(streamUrlOrPath);
    }
    return Uri.parse('https://api.example.com').resolve(streamUrlOrPath);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

QueueItem _makeTrack({
  String providerId = 'track_1',
  String title = 'Ocean Echoes',
}) {
  return QueueItem.fromNormalizedSong(
    NormalizedSong(
      id: 'jiosaavn:song:$providerId',
      provider: 'jiosaavn',
      providerId: providerId,
      title: title,
      artists: const <SongArtistRef>[
        SongArtistRef(id: 'art_1', name: 'Test Artist'),
      ],
      durationSeconds: 215,
    ),
  );
}

void main() {
  group('PlaybackSourceResolver', () {
    late Directory tempDir;
    late Directory legacyDir;
    late NativeOfflineMediaStorage nativeStorage;
    late _StubPlaybackRepository playbackRepo;
    late PlaybackSourceResolver resolver;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('boycott_resolver_');
      legacyDir = Directory.systemTemp.createTempSync('boycott_legacy_');
      nativeStorage = NativeOfflineMediaStorage(
        baseDirectoryPath: tempDir.path,
        legacyDirectories: <String>[legacyDir.path],
      );
      playbackRepo = _StubPlaybackRepository();
      resolver = PlaybackSourceResolver(
        offlineStorage: nativeStorage,
        playbackRepository: playbackRepo,
        clock: () => DateTime.utc(2026, 12, 12, 12, 0, 0),
      );
    });

    tearDown(() async {
      await Hive.close();
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
      if (legacyDir.existsSync()) {
        legacyDir.deleteSync(recursive: true);
      }
    });

    test(
      'resolves local offline audio first by providerId with zero network calls',
      () async {
        final stage = await nativeStorage.beginStagedAudio('track_1');
        await nativeStorage.writeStagedAudioBytes(
          stage,
          Uint8List.fromList(List<int>.filled(64, 7)),
        );
        final record = await nativeStorage.commitStagedAudio(
          stage,
          metadata: const OfflineTrackMetadata(
            providerId: 'track_1',
            title: 'Ocean Echoes',
            quality: '320',
          ),
        );

        final resolved = await resolver.resolve(_makeTrack());

        expect(resolved.isOffline, isTrue);
        expect(resolved.sourceType, PlaybackSourceType.offline);
        expect(resolved.localAudioLocation, record.audioLocation);
        expect(resolved.sourceUri.scheme, 'file');
        expect(File.fromUri(resolved.sourceUri).path, record.audioLocation);
        expect(resolved.effectiveQuality, '320');
        expect(resolved.fellBackFromUnreadableOffline, isFalse);
        expect(playbackRepo.resolveCalls, isEmpty);
      },
    );

    test('resolves local legacy track by title fallback', () async {
      final legacyFile = File('${legacyDir.path}/Ocean Echoes.m4a');
      await legacyFile.writeAsBytes(Uint8List.fromList(<int>[1, 2, 3, 4]));

      final resolved = await resolver.resolve(
        _makeTrack(providerId: 'different_id', title: 'Ocean Echoes'),
      );

      expect(resolved.isOffline, isTrue);
      expect(resolved.localAudioLocation, legacyFile.path);
      expect(playbackRepo.resolveCalls, isEmpty);
    });

    test(
      'falls back to remote signed stream when offline file is empty/corrupt without deleting user files',
      () async {
        final stage = await nativeStorage.beginStagedAudio('track_1');
        await nativeStorage.writeStagedAudioBytes(
          stage,
          Uint8List.fromList(<int>[1, 2, 3]),
        );
        final record = await nativeStorage.commitStagedAudio(
          stage,
          metadata: const OfflineTrackMetadata(
            providerId: 'track_1',
            title: 'Ocean Echoes',
            quality: '320',
          ),
        );
        // Corrupt the audio file on disk by truncating to 0 bytes.
        await File(record.audioLocation).writeAsBytes(const <int>[]);

        final resolved = await resolver.resolve(
          _makeTrack(),
          quality: PlaybackQuality.kbps320,
        );

        expect(resolved.isOffline, isFalse);
        expect(resolved.sourceType, PlaybackSourceType.remote);
        expect(resolved.fellBackFromUnreadableOffline, isTrue);
        expect(playbackRepo.resolveCalls, hasLength(1));
        expect(resolved.sourceUri.queryParameters['st'], 'ticket_abc_123');

        // Critically: non-destructive fallback must NOT delete files or metadata.
        expect(File(record.audioLocation).existsSync(), isTrue);
        expect(await nativeStorage.getTrack('track_1'), isNotNull);
      },
    );

    test(
      'falls back cleanly when offline audio file was deleted externally and preserves metadata',
      () async {
        final stage = await nativeStorage.beginStagedAudio('track_1');
        await nativeStorage.writeStagedAudioBytes(
          stage,
          Uint8List.fromList(<int>[1, 2, 3, 4]),
        );
        final record = await nativeStorage.commitStagedAudio(
          stage,
          metadata: const OfflineTrackMetadata(
            providerId: 'track_1',
            title: 'Ocean Echoes',
          ),
        );
        await File(record.audioLocation).delete();

        final resolved = await resolver.resolve(_makeTrack());

        expect(resolved.isOffline, isFalse);
        expect(playbackRepo.resolveCalls, hasLength(1));
        expect(
          File('${tempDir.path}/metadata/track_1.metadata.json').existsSync(),
          isTrue,
        );
      },
    );

    test(
      'preserves stream_url and ?st= query parameters verbatim on remote resolution',
      () async {
        playbackRepo.streamUrlToReturn =
            'https://stream.cdn.example.com/api/playback/stream/track_1/?quality=320&st=AbC.123_xyz%2B99&exp=900';

        final resolved = await resolver.resolve(
          _makeTrack(),
          quality: PlaybackQuality.kbps320,
        );

        expect(resolved.isOffline, isFalse);
        expect(
          resolved.sourceUri.toString(),
          'https://stream.cdn.example.com/api/playback/stream/track_1/?quality=320&st=AbC.123_xyz%2B99&exp=900',
        );
      },
    );

    test(
      'WebOfflineMediaStorage data: URI resolves locally without dart:io',
      () async {
        final hiveDir = Directory.systemTemp.createTempSync(
          'boycott_web_resolver_',
        );
        try {
          Hive.init(hiveDir.path);
          final webStorage = WebOfflineMediaStorage();
          final webResolver = PlaybackSourceResolver(
            offlineStorage: webStorage,
            playbackRepository: playbackRepo,
          );

          final stage = await webStorage.beginStagedAudio('track_web');
          await webStorage.writeStagedAudioBytes(
            stage,
            Uint8List.fromList(<int>[11, 22, 33, 44]),
          );
          await webStorage.commitStagedAudio(
            stage,
            metadata: const OfflineTrackMetadata(
              providerId: 'track_web',
              title: 'Web Track',
              container: 'm4a',
              quality: '160',
            ),
          );

          final resolved = await webResolver.resolve(
            _makeTrack(providerId: 'track_web', title: 'Web Track'),
          );

          expect(resolved.isOffline, isTrue);
          expect(resolved.sourceUri.scheme, 'data');
          expect(playbackRepo.resolveCalls, isEmpty);
        } finally {
          await Hive.close();
          if (hiveDir.existsSync()) {
            hiveDir.deleteSync(recursive: true);
          }
        }
      },
    );

    test(
      'preload resolves remote stream with PlaybackResolveMode.preload and skips network for local offline tracks',
      () async {
        final remotePreloaded = await resolver.preload(
          _makeTrack(providerId: 'remote_preload'),
          quality: PlaybackQuality.kbps160,
        );
        expect(remotePreloaded, isNotNull);
        expect(remotePreloaded!.isOffline, isFalse);
        expect(playbackRepo.resolveCalls, hasLength(1));
        expect(
          playbackRepo.resolveCalls.single.mode,
          PlaybackResolveMode.preload,
        );

        final stage = await nativeStorage.beginStagedAudio('offline_preload');
        await nativeStorage.writeStagedAudioBytes(
          stage,
          Uint8List.fromList(<int>[9, 8, 7, 6]),
        );
        await nativeStorage.commitStagedAudio(
          stage,
          metadata: const OfflineTrackMetadata(
            providerId: 'offline_preload',
            title: 'Offline Preload',
          ),
        );

        final offlinePreloaded = await resolver.preload(
          _makeTrack(providerId: 'offline_preload', title: 'Offline Preload'),
        );
        expect(offlinePreloaded, isNotNull);
        expect(offlinePreloaded!.isOffline, isTrue);
        expect(playbackRepo.resolveCalls, hasLength(1));
      },
    );
  });
}
