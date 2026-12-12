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
  });
}
