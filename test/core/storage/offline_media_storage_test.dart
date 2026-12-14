import 'dart:io';
import 'dart:typed_data';

import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/platform/platform_capabilities.dart';
import 'package:boycott_subscription/core/storage/offline_media_storage.dart';
import 'package:boycott_subscription/core/storage/offline_media_storage_factory.dart';
import 'package:boycott_subscription/core/storage/offline_media_storage_io.dart';
import 'package:boycott_subscription/core/storage/offline_media_storage_web.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

void main() {
  group('OfflinePathSanitizer', () {
    test('strips traversal and filesystem-reserved characters', () {
      expect(
        OfflinePathSanitizer.safeTrackId('../etc/passwd?a=1:2'),
        'etc_passwd_a=1_2',
      );
      expect(OfflinePathSanitizer.sanitizeSegment('..'), 'track');
      expect(OfflinePathSanitizer.sanitizeSegment('   '), 'track');
    });
  });

  group('createOfflineMediaStorage factory', () {
    test('selects Web storage on web and native storage on native targets', () {
      final web = createOfflineMediaStorage(
        PlatformCapabilities.forPlatform(AppTargetPlatform.web),
      );
      expect(web, isA<WebOfflineMediaStorage>());
      expect(web.isSupported, isTrue);
      expect(web.hasNativeFilesystemGuarantees, isFalse);

      final android = createOfflineMediaStorage(
        PlatformCapabilities.forPlatform(AppTargetPlatform.android),
      );
      expect(android, isA<NativeOfflineMediaStorage>());
      expect(android.isSupported, isTrue);
      expect(android.hasNativeFilesystemGuarantees, isTrue);
    });
  });

  group('NativeOfflineMediaStorage', () {
    late Directory tempDir;
    late Directory legacyDir;
    late NativeOfflineMediaStorage storage;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('boycott_native_offline_');
      legacyDir = Directory.systemTemp.createTempSync('boycott_legacy_music_');
      storage = NativeOfflineMediaStorage(
        baseDirectoryPath: '${tempDir.path}/offline_media',
        legacyDirectories: <String>[legacyDir.path],
      );
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
      if (legacyDir.existsSync()) {
        legacyDir.deleteSync(recursive: true);
      }
    });

    test(
      'stages, commits atomically, reads lyrics, renames, calculates size, and deletes',
      () async {
        final handle = await storage.beginStagedAudio('dRAtNrGk');
        expect(handle.stagingLocation, endsWith('.part'));

        final bytes = Uint8List.fromList(<int>[10, 20, 30, 40, 50]);
        await storage.writeStagedAudioBytes(handle, bytes);
        expect(File(handle.stagingLocation).existsSync(), isTrue);

        // Partial staged file is not listed as downloaded yet.
        expect(await storage.hasAudio('dRAtNrGk'), isFalse);
        expect(await storage.listTracks(), isEmpty);

        final committed = await storage.commitStagedAudio(
          handle,
          metadata: const OfflineTrackMetadata(
            providerId: 'dRAtNrGk',
            title: 'Halla Bol',
            artist: 'Pritam',
            album: 'Goal',
            artworkUrl: 'https://cdn.example.com/halla.jpg',
            durationSeconds: 245,
            ownerUserId: '42',
            quality: '320',
            container: 'm4a',
            codec: 'aac-lc',
          ),
          lyrics: const OfflineLyricsPayload(
            content: '[00:12.50] Halla Bol',
            format: OfflineLyricsFormat.lrc,
          ),
        );

        expect(File(handle.stagingLocation).existsSync(), isFalse);
        expect(File(committed.audioLocation).existsSync(), isTrue);
        expect(File(committed.lyricsLocation!).existsSync(), isTrue);
        expect(committed.fileSizeBytes, 5);
        expect(committed.isPersistentFile, isTrue);
        expect(committed.artworkUrl, 'https://cdn.example.com/halla.jpg');
        expect(committed.durationSeconds, 245);
        expect(committed.ownerUserId, '42');

        expect(await storage.hasAudio('dRAtNrGk'), isTrue);
        expect(await storage.hasTrackByTitle('Halla Bol'), isTrue);
        expect(
          await storage.resolveAudioLocation('dRAtNrGk'),
          committed.audioLocation,
        );
        expect(await storage.readLyrics('dRAtNrGk'), '[00:12.50] Halla Bol');
        final listed = await storage.listTracks();
        expect(listed, hasLength(1));
        expect(listed.single.artworkUrl, 'https://cdn.example.com/halla.jpg');
        expect(listed.single.durationSeconds, 245);
        expect(listed.single.ownerUserId, '42');
        expect(
          await storage.computeTotalSizeBytes(),
          5 + '[00:12.50] Halla Bol'.length,
        );

        final renamed = await storage.renameTrack('dRAtNrGk', 'Halla Bol Live');
        expect(renamed.title, 'Halla Bol Live');
        expect(renamed.ownerUserId, '42');
        expect(await storage.hasTrackByTitle('Halla Bol Live'), isTrue);

        await storage.deleteTrackMedia('dRAtNrGk');
        expect(await storage.hasAudio('dRAtNrGk'), isFalse);
        expect(await storage.listTracks(), isEmpty);
        expect(await storage.computeTotalSizeBytes(), 0);
      },
    );

    test(
      'throws StorageFailure when committing a missing staged file',
      () async {
        final missingStage = await storage.beginStagedAudio('missing_stage');
        await expectLater(
          () => storage.commitStagedAudio(
            missingStage,
            metadata: const OfflineTrackMetadata(
              providerId: 'missing_stage',
              title: 'Missing',
            ),
          ),
          throwsA(
            isA<StorageFailure>().having(
              (f) => f.code,
              'code',
              'OFFLINE_STAGE_MISSING',
            ),
          ),
        );
      },
    );

    test(
      'aborts staged audio cleanly and removes orphaned .part files',
      () async {
        final abortedHandle = await storage.beginStagedAudio('cancel1');
        await storage.writeStagedAudioBytes(
          abortedHandle,
          Uint8List.fromList(<int>[1, 2, 3]),
        );
        expect(File(abortedHandle.stagingLocation).existsSync(), isTrue);

        await storage.abortStagedAudio(abortedHandle);
        expect(File(abortedHandle.stagingLocation).existsSync(), isFalse);
        expect(await storage.hasAudio('cancel1'), isFalse);

        final orphanHandle = await storage.beginStagedAudio('orphan1');
        await storage.writeStagedAudioBytes(
          orphanHandle,
          Uint8List.fromList(<int>[4, 5]),
        );
        final removed = await storage.cleanupOrphanedStagingFiles();
        expect(removed, 1);
        expect(File(orphanHandle.stagingLocation).existsSync(), isFalse);
      },
    );

    test(
      'discovers legacy downloads read-only without deleting user files',
      () async {
        final legacyFile = File('${legacyDir.path}/Legacy Song.m4a');
        await legacyFile.writeAsBytes(<int>[1, 2, 3, 4], flush: true);

        expect(await storage.hasTrackByTitle('Legacy Song'), isTrue);
        expect(
          await storage.resolveAudioLocationByTitle('Legacy Song'),
          legacyFile.path,
        );
        // Legacy files are not silently deleted when managing app-owned media.
        await storage.deleteTrackMedia('Legacy Song');
        expect(legacyFile.existsSync(), isTrue);
      },
    );
  });

  group('WebOfflineMediaStorage (Hive/IndexedDB abstraction)', () {
    late Directory hiveDir;
    late WebOfflineMediaStorage webStorage;

    setUp(() async {
      hiveDir = Directory.systemTemp.createTempSync('boycott_web_offline_');
      Hive.init(hiveDir.path);
      webStorage = WebOfflineMediaStorage(
        metaBoxName: 'test_web_meta',
        audioBoxName: 'test_web_audio',
        lyricsBoxName: 'test_web_lyrics',
      );
    });

    tearDown(() async {
      await Hive.close();
      if (hiveDir.existsSync()) {
        hiveDir.deleteSync(recursive: true);
      }
    });

    test(
      'persists tracks, serves playable data URI, tracks sizes, and handles abort/delete',
      () async {
        expect(webStorage.hasNativeFilesystemGuarantees, isFalse);

        final stage = await webStorage.beginStagedAudio('track_web');
        await webStorage.writeStagedAudioBytes(
          stage,
          Uint8List.fromList(<int>[10, 20, 30]),
        );

        final record = await webStorage.commitStagedAudio(
          stage,
          metadata: const OfflineTrackMetadata(
            providerId: 'track_web',
            title: 'Web Song',
            artworkUrl: 'https://cdn.example.com/web.jpg',
            durationSeconds: 180,
            ownerUserId: '7',
            container: 'm4a',
          ),
          lyrics: const OfflineLyricsPayload(
            content: 'Plain lyrics',
            format: OfflineLyricsFormat.txt,
          ),
        );

        expect(record.isPersistentFile, isFalse);
        expect(record.artworkUrl, 'https://cdn.example.com/web.jpg');
        expect(record.durationSeconds, 180);
        expect(record.ownerUserId, '7');
        expect(await webStorage.hasAudio('track_web'), isTrue);
        final uri = await webStorage.resolveAudioLocation('track_web');
        expect(uri, startsWith('data:audio/mp4;base64,'));
        expect(await webStorage.readLyrics('track_web'), 'Plain lyrics');
        expect(
          await webStorage.computeTotalSizeBytes(),
          3 + 'Plain lyrics'.length,
        );

        final renamed = await webStorage.renameTrack(
          'track_web',
          'Renamed Web',
        );
        expect(renamed.title, 'Renamed Web');
        expect(renamed.ownerUserId, '7');

        await webStorage.deleteTrackMedia('track_web');
        expect(await webStorage.hasAudio('track_web'), isFalse);
        expect(await webStorage.listTracks(), isEmpty);

        final aborted = await webStorage.beginStagedAudio('aborted_web');
        await webStorage.writeStagedAudioBytes(
          aborted,
          Uint8List.fromList(<int>[1, 2]),
        );
        await webStorage.abortStagedAudio(aborted);
        expect(await webStorage.cleanupOrphanedStagingFiles(), 0);
      },
    );
  });
}
