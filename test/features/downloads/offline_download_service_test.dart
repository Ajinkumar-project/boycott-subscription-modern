import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:boycott_subscription/Bloc/bloc_model.dart';
import 'package:boycott_subscription/Downloads/song_pipeline_service.dart';
import 'package:boycott_subscription/core/config/app_config.dart';
import 'package:boycott_subscription/core/constants/api_constants.dart';
import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/network/api_client.dart';
import 'package:boycott_subscription/core/platform/platform_capabilities.dart';
import 'package:boycott_subscription/core/storage/auth_session_storage.dart';
import 'package:boycott_subscription/core/storage/offline_media_storage.dart';
import 'package:boycott_subscription/core/storage/offline_media_storage_io.dart';
import 'package:boycott_subscription/features/account/models/user_preferences.dart';
import 'package:boycott_subscription/features/downloads/repositories/downloads_repository.dart';
import 'package:boycott_subscription/features/downloads/services/offline_download_service.dart';
import 'package:boycott_subscription/features/lyrics/repositories/lyrics_repository.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _Handler =
    Future<ResponseBody> Function(
      RequestOptions options,
      Stream<Uint8List>? requestStream,
      Future<void>? cancelFuture,
    );

class _MockAdapter implements HttpClientAdapter {
  _MockAdapter(this._handler);

  final _Handler _handler;
  final List<RequestOptions> requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    requests.add(options);
    return _handler(options, requestStream, cancelFuture);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(Object payload, {int statusCode = 200}) {
  return ResponseBody.fromString(
    jsonEncode(payload),
    statusCode,
    headers: <String, List<String>>{
      Headers.contentTypeHeader: <String>[Headers.jsonContentType],
    },
  );
}

void main() {
  late Directory tempDir;
  late NativeOfflineMediaStorage storage;
  late AppConfig config;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('boycott_dl_coord_');
    storage = NativeOfflineMediaStorage(
      baseDirectoryPath: '${tempDir.path}/offline_media',
      legacyDirectories: const <String>[],
    );
    config = AppConfig.validated(
      environmentRaw: 'development',
      apiBaseUrlRaw: 'https://api.boycottsub.example',
      enableHttpLogging: false,
    );
  });

  tearDown(() {
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  ApiClient buildClient(_MockAdapter adapter) {
    return ApiClient(
      config: config,
      capabilities: PlatformCapabilities.forPlatform(AppTargetPlatform.android),
      accessTokenStore: InMemoryAccessTokenStore()..writeAccessToken('jwt-1'),
      credentialStorage: InMemoryAuthCredentialStorage(),
      httpClientAdapter: adapter,
    );
  }

  group('OfflineDownloadCoordinator', () {
    test(
      'downloads audio + lyrics sidecar, reports progress, resolves location, and skips duplicates',
      () async {
        var directDownloadCalls = 0;
        final adapter = _MockAdapter((options, _, _) async {
          if (options.uri.path == '/api/downloads/resolve/') {
            return _json(<String, dynamic>{
              'permitted': true,
              'selected_quality': '320',
              'container': 'm4a',
              'codec': 'aac-lc',
              'song': <String, dynamic>{
                'id': 'jiosaavn:song:dRAtNrGk',
                'provider_id': 'dRAtNrGk',
                'title': 'Halla Bol',
                'artists': <Map<String, dynamic>>[
                  <String, dynamic>{'id': '1', 'name': 'Pritam'},
                ],
              },
            });
          }
          if (options.uri.path == '/api/downloads/direct/dRAtNrGk/') {
            directDownloadCalls++;
            return ResponseBody.fromBytes(
              <int>[1, 2, 3, 4, 5, 6],
              200,
              headers: <String, List<String>>{
                Headers.contentTypeHeader: <String>['audio/mp4'],
                'content-length': <String>['6'],
                'content-disposition': <String>[
                  'attachment; filename="Halla Bol.m4a"',
                ],
              },
            );
          }
          if (options.uri.path == '/api/songs/dRAtNrGk/lyrics/download/') {
            return ResponseBody.fromString(
              '[00:12.50] Halla Bol',
              200,
              headers: <String, List<String>>{
                Headers.contentTypeHeader: <String>[
                  'text/plain; charset=utf-8',
                ],
                'content-disposition': <String>[
                  'attachment; filename="Halla Bol.lrc"',
                ],
              },
            );
          }
          fail('Unexpected path: ${options.uri}');
        });

        final client = buildClient(adapter);
        final coordinator = OfflineDownloadCoordinator(
          downloadsRepository: BackendDownloadsRepository(apiClient: client),
          lyricsRepository: BackendLyricsRepository(apiClient: client),
          offlineStorage: storage,
        );

        final progressValues = <double?>[];
        final record = await coordinator.downloadTrack(
          providerId: 'dRAtNrGk',
          quality: PlaybackQuality.kbps320,
          onProgress: progressValues.add,
        );

        expect(record.title, 'Halla Bol');
        expect(record.lyricsFormat, OfflineLyricsFormat.lrc);
        expect(progressValues, contains(1.0));
        expect(
          await coordinator.resolvePlaybackLocation('dRAtNrGk'),
          record.audioLocation,
        );
        expect(
          await coordinator.readLyrics('dRAtNrGk'),
          '[00:12.50] Halla Bol',
        );

        // Duplicate download does not hit network again.
        final second = await coordinator.downloadTrack(providerId: 'dRAtNrGk');
        expect(second.audioLocation, record.audioLocation);
        expect(directDownloadCalls, 1);
        client.close();
      },
    );

    test(
      'skips 404 LYRICS_NOT_FOUND gracefully while persisting offline audio',
      () async {
        final adapter = _MockAdapter((options, _, _) async {
          if (options.uri.path == '/api/downloads/resolve/') {
            return _json(<String, dynamic>{
              'permitted': true,
              'selected_quality': '160',
              'container': 'm4a',
              'song': <String, dynamic>{
                'id': 'no_lyr',
                'title': 'Instrumental Track',
              },
            });
          }
          if (options.uri.path == '/api/downloads/direct/no_lyr/') {
            return ResponseBody.fromBytes(<int>[7, 8, 9], 200);
          }
          if (options.uri.path == '/api/songs/no_lyr/lyrics/download/') {
            return _json(<String, dynamic>{
              'error': <String, dynamic>{
                'code': ApiErrorCodes.lyricsNotFound,
                'message': 'No lyrics found.',
              },
            }, statusCode: 404);
          }
          fail('Unexpected: ${options.uri}');
        });

        final client = buildClient(adapter);
        final coordinator = OfflineDownloadCoordinator(
          downloadsRepository: BackendDownloadsRepository(apiClient: client),
          lyricsRepository: BackendLyricsRepository(apiClient: client),
          offlineStorage: storage,
        );

        final record = await coordinator.downloadTrack(providerId: 'no_lyr');
        expect(record.lyricsLocation, isNull);
        expect(await storage.hasAudio('no_lyr'), isTrue);
        client.close();
      },
    );

    test(
      'cleans up staged .part files on transfer failure or cancellation and transitions SongDownloads cleanly',
      () async {
        final adapter = _MockAdapter((options, _, cancelFuture) async {
          if (options.uri.path == '/api/downloads/resolve/') {
            return _json(<String, dynamic>{
              'permitted': true,
              'selected_quality': '320',
              'container': 'm4a',
              'song': <String, dynamic>{
                'id': 'cancel_track',
                'title': 'Cancelable',
              },
            });
          }
          if (options.uri.path == '/api/downloads/direct/cancel_track/') {
            throw DioException(
              requestOptions: options,
              type: DioExceptionType.cancel,
            );
          }
          fail('Unexpected: ${options.uri}');
        });

        final client = buildClient(adapter);
        final coordinator = OfflineDownloadCoordinator(
          downloadsRepository: BackendDownloadsRepository(apiClient: client),
          lyricsRepository: BackendLyricsRepository(apiClient: client),
          offlineStorage: storage,
        );

        final cubit = SongDownloads(
          SongPipelineService(offlineStorage: storage),
          offlineStorage: storage,
          downloadCoordinator: coordinator,
        );

        await expectLater(
          () => coordinator.downloadTrack(
            providerId: 'cancel_track',
            cancelToken: CancelToken()..cancel(),
          ),
          throwsA(isA<UnexpectedFailure>()),
        );

        final stagingDir = Directory('${tempDir.path}/offline_media/staging');
        expect(
          stagingDir.existsSync()
              ? stagingDir.listSync()
              : const <FileSystemEntity>[],
          isEmpty,
        );
        expect(await storage.hasAudio('cancel_track'), isFalse);

        await cubit.downloadBackendTrack(providerId: 'cancel_track');
        expect(cubit.state.status, DownloadState.failed);
        await cubit.close();
        client.close();
      },
    );

    test(
      'rejects 403 / permitted=false with AuthorizationFailure and cleans staging',
      () async {
        final adapter = _MockAdapter((options, _, _) async {
          if (options.uri.path == '/api/downloads/resolve/') {
            return _json(<String, dynamic>{
              'permitted': false,
              'recommended_quality': '160',
              'available_qualities': <String>['96', '160'],
            });
          }
          fail('Direct download must not be called when permitted is false');
        });

        final client = buildClient(adapter);
        final coordinator = OfflineDownloadCoordinator(
          downloadsRepository: BackendDownloadsRepository(apiClient: client),
          lyricsRepository: BackendLyricsRepository(apiClient: client),
          offlineStorage: storage,
        );

        final resolved = await coordinator.resolveDownloadOptions('blocked_id');
        expect(resolved.permitted, isFalse);
        expect(resolved.recommendedQuality, '160');

        await expectLater(
          () => coordinator.downloadTrack(providerId: 'blocked_id'),
          throwsA(
            isA<AuthorizationFailure>().having(
              (f) => f.code,
              'code',
              'DOWNLOAD_NOT_PERMITTED',
            ),
          ),
        );
        expect(await storage.hasAudio('blocked_id'), isFalse);
        client.close();
      },
    );

    test(
      'throws StorageFailure on empty download payload and cleans staging',
      () async {
        final adapter = _MockAdapter((options, _, _) async {
          if (options.uri.path == '/api/downloads/resolve/') {
            return _json(<String, dynamic>{
              'permitted': true,
              'selected_quality': '160',
              'container': 'm4a',
              'song': <String, dynamic>{
                'id': 'empty_track',
                'title': 'Empty Audio',
              },
            });
          }
          if (options.uri.path == '/api/downloads/direct/empty_track/') {
            return ResponseBody.fromBytes(<int>[], 200);
          }
          fail('Unexpected: ${options.uri}');
        });

        final client = buildClient(adapter);
        final coordinator = OfflineDownloadCoordinator(
          downloadsRepository: BackendDownloadsRepository(apiClient: client),
          lyricsRepository: BackendLyricsRepository(apiClient: client),
          offlineStorage: storage,
        );

        await expectLater(
          () => coordinator.downloadTrack(providerId: 'empty_track'),
          throwsA(
            isA<StorageFailure>().having(
              (f) => f.code,
              'code',
              'EMPTY_DOWNLOAD_PAYLOAD',
            ),
          ),
        );
        expect(await storage.hasAudio('empty_track'), isFalse);
        client.close();
      },
    );

    test(
      'removes committed files and throws StorageFailure if post-commit verification fails',
      () async {
        final adapter = _MockAdapter((options, _, _) async {
          if (options.uri.path == '/api/downloads/resolve/') {
            return _json(<String, dynamic>{
              'permitted': true,
              'selected_quality': '320',
              'container': 'm4a',
              'song': <String, dynamic>{
                'id': 'corrupt_track',
                'title': 'Corrupt Track',
              },
            });
          }
          if (options.uri.path == '/api/downloads/direct/corrupt_track/') {
            return ResponseBody.fromBytes(<int>[1, 2, 3, 4], 200);
          }
          if (options.uri.path == '/api/songs/corrupt_track/lyrics/download/') {
            return _json(<String, dynamic>{
              'error': <String, dynamic>{
                'code': ApiErrorCodes.lyricsNotFound,
                'message': 'Missing',
              },
            }, statusCode: 404);
          }
          fail('Unexpected: ${options.uri}');
        });

        final client = buildClient(adapter);
        final coordinator = OfflineDownloadCoordinator(
          downloadsRepository: BackendDownloadsRepository(apiClient: client),
          lyricsRepository: BackendLyricsRepository(apiClient: client),
          offlineStorage: storage,
          audioReadabilityVerifier: (_) async => false,
        );

        await expectLater(
          () => coordinator.downloadTrack(providerId: 'corrupt_track'),
          throwsA(
            isA<StorageFailure>().having(
              (f) => f.code,
              'code',
              'OFFLINE_VERIFICATION_FAILED',
            ),
          ),
        );
        expect(await storage.hasAudio('corrupt_track'), isFalse);
        expect(await storage.listTracks(), isEmpty);
        client.close();
      },
    );

    test(
      'deduplicates concurrent in-flight downloads, propagates ownerUserId, and emits null progress when content-length missing',
      () async {
        var directCalls = 0;
        final gate = Completer<void>();
        final adapter = _MockAdapter((options, _, _) async {
          if (options.uri.path == '/api/downloads/resolve/') {
            return _json(<String, dynamic>{
              'permitted': true,
              'selected_quality': '160',
              'container': 'm4a',
              'song': <String, dynamic>{
                'id': 'shared_id',
                'title': 'Shared Track',
                'artwork_url': 'https://cdn.example.com/shared.jpg',
                'duration_seconds': 210,
              },
            });
          }
          if (options.uri.path == '/api/downloads/direct/shared_id/') {
            directCalls++;
            await gate.future;
            return ResponseBody(
              Stream<Uint8List>.fromIterable(<Uint8List>[
                Uint8List.fromList(<int>[9, 8, 7, 6]),
              ]),
              200,
            );
          }
          if (options.uri.path == '/api/songs/shared_id/lyrics/download/') {
            return _json(<String, dynamic>{
              'error': <String, dynamic>{
                'code': ApiErrorCodes.lyricsNotFound,
                'message': 'No lyrics',
              },
            }, statusCode: 404);
          }
          fail('Unexpected: ${options.uri}');
        });

        final client = buildClient(adapter);
        final coordinator = OfflineDownloadCoordinator(
          downloadsRepository: BackendDownloadsRepository(apiClient: client),
          lyricsRepository: BackendLyricsRepository(apiClient: client),
          offlineStorage: storage,
        );

        final progressEvents = <double?>[];
        final f1 = coordinator.downloadTrack(
          providerId: 'shared_id',
          ownerUserId: 'user_99',
          onProgress: progressEvents.add,
        );
        await Future<void>.delayed(const Duration(milliseconds: 10));
        final f2 = coordinator.downloadTrack(
          providerId: 'shared_id',
          ownerUserId: 'user_99',
        );
        gate.complete();

        final results = await Future.wait(<Future<OfflineTrackRecord>>[f1, f2]);
        expect(directCalls, 1);
        expect(results[0].audioLocation, results[1].audioLocation);
        expect(results[0].ownerUserId, 'user_99');
        expect(results[0].artworkUrl, 'https://cdn.example.com/shared.jpg');
        expect(results[0].durationSeconds, 210);
        expect(progressEvents, everyElement(isNull));
        client.close();
      },
    );

    test(
      'cleans up staged .part files and propagates StorageFailure on insufficient storage or binary write failure',
      () async {
        final adapter = _MockAdapter((options, _, _) async {
          if (options.uri.path == '/api/downloads/resolve/') {
            return _json(<String, dynamic>{
              'permitted': true,
              'selected_quality': '320',
              'container': 'm4a',
              'song': <String, dynamic>{
                'id': 'disk_full',
                'title': 'Full Disk',
              },
            });
          }
          if (options.uri.path == '/api/downloads/direct/disk_full/') {
            return ResponseBody.fromBytes(<int>[1, 2, 3, 4], 200);
          }
          fail('Unexpected: ${options.uri}');
        });

        final failingStorage = _WriteFailingStorageWrapper(storage);
        final client = buildClient(adapter);
        final coordinator = OfflineDownloadCoordinator(
          downloadsRepository: BackendDownloadsRepository(apiClient: client),
          lyricsRepository: BackendLyricsRepository(apiClient: client),
          offlineStorage: failingStorage,
        );

        await expectLater(
          () => coordinator.downloadTrack(providerId: 'disk_full'),
          throwsA(
            isA<StorageFailure>()
                .having((f) => f.code, 'code', 'INSUFFICIENT_STORAGE')
                .having(
                  (f) => f.isInsufficientSpace,
                  'isInsufficientSpace',
                  true,
                ),
          ),
        );
        expect(failingStorage.abortCount, 1);
        expect(await storage.hasAudio('disk_full'), isFalse);
        client.close();
      },
    );

    test(
      'throws ConfigurationFailure when offline storage unsupported',
      () async {
        final client = buildClient(_MockAdapter((_, _, _) async => _json({})));
        final coordinator = OfflineDownloadCoordinator(
          downloadsRepository: BackendDownloadsRepository(apiClient: client),
          lyricsRepository: BackendLyricsRepository(apiClient: client),
          offlineStorage: const _UnsupportedOfflineMediaStorage(),
        );

        expect(coordinator.isSupported, isFalse);
        await expectLater(
          () => coordinator.downloadTrack(providerId: 'any_id'),
          throwsA(isA<ConfigurationFailure>()),
        );
        client.close();
      },
    );
  });
}

class _WriteFailingStorageWrapper implements OfflineMediaStorage {
  _WriteFailingStorageWrapper(this._inner);

  final NativeOfflineMediaStorage _inner;
  int abortCount = 0;

  @override
  bool get isSupported => true;

  @override
  bool get hasNativeFilesystemGuarantees => true;

  @override
  Future<OfflineTrackRecord?> getTrack(String providerId) =>
      _inner.getTrack(providerId);

  @override
  Future<OfflineStageHandle> beginStagedAudio(
    String providerId, {
    String extension = 'm4a',
  }) => _inner.beginStagedAudio(providerId, extension: extension);

  @override
  Future<void> writeStagedAudioBytes(
    OfflineStageHandle handle,
    Uint8List bytes,
  ) async {
    throw const StorageFailure(
      message: 'Insufficient device storage to save this track offline.',
      code: 'INSUFFICIENT_STORAGE',
      isInsufficientSpace: true,
    );
  }

  @override
  Future<void> abortStagedAudio(OfflineStageHandle handle) async {
    abortCount++;
    await _inner.abortStagedAudio(handle);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _UnsupportedOfflineMediaStorage implements OfflineMediaStorage {
  const _UnsupportedOfflineMediaStorage();

  @override
  bool get isSupported => false;

  @override
  bool get hasNativeFilesystemGuarantees => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
