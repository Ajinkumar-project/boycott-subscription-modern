import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:boycott_subscription/core/config/app_config.dart';
import 'package:boycott_subscription/core/constants/api_constants.dart';
import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/network/api_client.dart';
import 'package:boycott_subscription/core/network/auth_api_service.dart';
import 'package:boycott_subscription/core/network/models/auth_models.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/core/platform/platform_capabilities.dart';
import 'package:boycott_subscription/core/storage/auth_session_storage.dart';
import 'package:boycott_subscription/core/storage/offline_media_storage.dart';
import 'package:boycott_subscription/core/storage/offline_media_storage_io.dart';
import 'package:boycott_subscription/features/account/models/user_preferences.dart';
import 'package:boycott_subscription/features/account/repositories/account_repository.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_cubit.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_state.dart';
import 'package:boycott_subscription/features/downloads/cubit/downloads_cubit.dart';
import 'package:boycott_subscription/features/downloads/cubit/downloads_state.dart';
import 'package:boycott_subscription/features/downloads/repositories/downloads_repository.dart';
import 'package:boycott_subscription/features/downloads/services/offline_download_service.dart';
import 'package:boycott_subscription/features/lyrics/repositories/lyrics_repository.dart';
import 'package:boycott_subscription/features/playback/bloc/player_bloc.dart';
import 'package:boycott_subscription/features/playback/bloc/player_event.dart';
import 'package:boycott_subscription/features/playback/models/playback_models.dart';
import 'package:boycott_subscription/features/playback/models/queue_item.dart';
import 'package:boycott_subscription/features/playback/repositories/playback_repository.dart';
import 'package:boycott_subscription/features/playback/services/audio_playback_driver.dart';
import 'package:boycott_subscription/features/playback/services/boycott_audio_handler.dart';
import 'package:boycott_subscription/features/playback/services/playback_source_resolver.dart';
import 'package:boycott_subscription/features/playback/services/playback_telemetry_service.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio_background/just_audio_background.dart';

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

class _StubAccountRepository implements AccountRepository {
  PlaybackQuality downloadQuality = PlaybackQuality.kbps320;
  int getPreferencesCalls = 0;

  @override
  Future<UserPreferences> getPreferences({CancelToken? cancelToken}) async {
    getPreferencesCalls++;
    return UserPreferences(
      settingsData: SettingsData(downloadQuality: downloadQuality),
      playbackQuality: downloadQuality,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubAuthApiService implements AuthApiService {
  UserProfile nextProfile = const UserProfile(id: 1, email: 'u1@example.com');

  @override
  Future<AuthSessionResponse> login({
    required String email,
    required String password,
    CancelToken? cancelToken,
  }) async {
    return AuthSessionResponse(
      user: nextProfile,
      tokens: const AuthTokens(accessToken: 'jwt', refreshToken: 'ref'),
    );
  }

  @override
  Future<void> logout({CancelToken? cancelToken}) async {}

  @override
  Future<bool> hydrateSession({CancelToken? cancelToken}) async => true;

  @override
  Future<UserProfile> getMe({CancelToken? cancelToken}) async => nextProfile;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeDriver implements AudioPlaybackDriver {
  final _snap = StreamController<DriverPlaybackSnapshot>.broadcast();
  final _pos = StreamController<Duration>.broadcast();
  final _dur = StreamController<Duration?>.broadcast();
  final _buf = StreamController<Duration>.broadcast();
  final _vol = StreamController<double>.broadcast();
  final _err = StreamController<DriverPlaybackError>.broadcast();
  final List<Uri> loadedUris = <Uri>[];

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
  Future<void> setAudioSource({
    required Uri uri,
    required MediaItem mediaItem,
    Duration initialPosition = Duration.zero,
    bool preload = true,
  }) async {
    loadedUris.add(uri);
  }

  @override
  Future<void> play() async {}

  @override
  Future<void> pause() async {}

  @override
  Future<void> stop() async {}

  @override
  Future<void> seek(Duration position) async {}

  @override
  Future<void> setVolume(double volume) async {}

  @override
  Future<void> setSkipSilence(bool enabled) async {}

  @override
  Future<void> setEqualizerPreset(String preset, {List<num>? bands}) async {}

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

class _NoopPlaybackRepo implements PlaybackRepository {
  @override
  Future<PlaybackResolution> resolveStream(
    PlaybackResolveRequest request, {
    CancelToken? cancelToken,
  }) => throw StateError('Unexpected online resolve for offline track');

  @override
  Uri resolveStreamUri(String streamUrlOrPath) => Uri.parse(streamUrlOrPath);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

NormalizedSong _song(String id, {String title = 'Song'}) {
  return NormalizedSong(
    id: 'jiosaavn:song:$id',
    provider: 'jiosaavn',
    providerId: id,
    title: '$title $id',
    artworkUrl: 'https://cdn.example.com/$id.jpg',
    durationSeconds: 180,
    artists: const <SongArtistRef>[SongArtistRef(id: 'a1', name: 'Artist One')],
  );
}

Future<void> _waitUntil(
  bool Function() predicate, {
  Duration timeout = const Duration(seconds: 3),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!predicate()) {
    if (DateTime.now().isAfter(deadline)) {
      throw TimeoutException('Condition not satisfied within $timeout');
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  late Directory tempDir;
  late NativeOfflineMediaStorage storage;
  late AppConfig config;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('boycott_dl_cubit_');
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

  group('DownloadsCubit', () {
    test(
      'loads persisted tracks on startup, cleans orphaned .part files, and computes total bytes',
      () async {
        final stage = await storage.beginStagedAudio('saved_1');
        await storage.writeStagedAudioBytes(
          stage,
          Uint8List.fromList(<int>[1, 2, 3, 4, 5]),
        );
        await storage.commitStagedAudio(
          stage,
          metadata: const OfflineTrackMetadata(
            providerId: 'saved_1',
            title: 'Persisted Track',
            container: 'm4a',
          ),
        );

        final orphan = await storage.beginStagedAudio('orphan_part');
        await storage.writeStagedAudioBytes(
          orphan,
          Uint8List.fromList(<int>[9, 9]),
        );

        final client = buildClient(_MockAdapter((_, _, _) async => _json({})));
        final coordinator = OfflineDownloadCoordinator(
          downloadsRepository: BackendDownloadsRepository(apiClient: client),
          lyricsRepository: BackendLyricsRepository(apiClient: client),
          offlineStorage: storage,
        );
        final cubit = DownloadsCubit(
          coordinator: coordinator,
          offlineStorage: storage,
        );

        await cubit.loadOfflineLibrary(cleanupStaging: true);

        expect(cubit.state.status, DownloadsLibraryStatus.loaded);
        expect(cubit.state.offlineTracks, hasLength(1));
        expect(cubit.state.offlineTracks.single.providerId, 'saved_1');
        expect(cubit.state.totalSizeBytes, 5);
        expect(File(orphan.stagingLocation).existsSync(), isFalse);

        await cubit.close();
        client.close();
      },
    );

    test(
      'enforces maxConcurrentDownloads, prevents duplicate enqueues, supports cancellation & starts next queued task',
      () async {
        final gate1 = Completer<void>();
        final gate2 = Completer<void>();
        final gate3 = Completer<void>();
        final startedDirectIds = <String>[];

        final adapter = _MockAdapter((options, _, cancelFuture) async {
          final path = options.uri.path;
          if (path == '/api/downloads/resolve/') {
            final data = options.data as Map<String, dynamic>;
            final pid = data['provider_id'] as String;
            return _json(<String, dynamic>{
              'permitted': true,
              'selected_quality': data['quality'] ?? '320',
              'container': 'm4a',
              'song': <String, dynamic>{'id': pid, 'title': 'Track $pid'},
            });
          }
          if (path.startsWith('/api/downloads/direct/')) {
            final pid = path.split('/')[4];
            startedDirectIds.add(pid);
            if (pid == 't1') {
              unawaited(
                cancelFuture?.then((_) {
                  if (!gate1.isCompleted) gate1.complete();
                }),
              );
              await gate1.future;
              if (options.cancelToken?.isCancelled == true) {
                throw DioException(
                  requestOptions: options,
                  type: DioExceptionType.cancel,
                );
              }
            } else if (pid == 't2') {
              await gate2.future;
            } else if (pid == 't3') {
              await gate3.future;
            }
            return ResponseBody.fromBytes(
              <int>[1, 2, 3, 4],
              200,
              headers: <String, List<String>>{
                'content-length': <String>['4'],
              },
            );
          }
          if (path.endsWith('/lyrics/download/')) {
            return _json(<String, dynamic>{
              'error': <String, dynamic>{
                'code': ApiErrorCodes.lyricsNotFound,
                'message': 'Missing',
              },
            }, statusCode: 404);
          }
          fail('Unexpected path: $path');
        });

        final client = buildClient(adapter);
        final coordinator = OfflineDownloadCoordinator(
          downloadsRepository: BackendDownloadsRepository(apiClient: client),
          lyricsRepository: BackendLyricsRepository(apiClient: client),
          offlineStorage: storage,
        );
        final accountRepo = _StubAccountRepository()
          ..downloadQuality = PlaybackQuality.kbps160;
        final cubit = DownloadsCubit(
          coordinator: coordinator,
          offlineStorage: storage,
          accountRepository: accountRepo,
          maxConcurrentDownloads: 2,
        );

        await cubit.enqueueDownload(_song('t1'));
        await cubit.enqueueDownload(_song('t2'));
        await cubit.enqueueDownload(_song('t3'));
        // Duplicate active enqueue is ignored.
        await cubit.enqueueDownload(_song('t1'));

        await _waitUntil(() => startedDirectIds.length >= 2);

        expect(startedDirectIds, <String>['t1', 't2']);
        expect(cubit.state.taskForTrack('t1')?.isDownloading, isTrue);
        expect(
          cubit.state.taskForTrack('t1')?.selectedQuality,
          PlaybackQuality.kbps160,
        );
        expect(cubit.state.taskForTrack('t2')?.isDownloading, isTrue);
        expect(cubit.state.taskForTrack('t3')?.isQueued, isTrue);

        // Cancel t1 -> should cancel active token and start t3.
        cubit.cancelDownload('t1');
        await _waitUntil(
          () =>
              cubit.state.taskForTrack('t1')?.isCancelled == true &&
              startedDirectIds.contains('t3'),
        );

        expect(cubit.state.taskForTrack('t1')?.isCancelled, isTrue);
        expect(startedDirectIds, contains('t3'));
        expect(cubit.state.taskForTrack('t3')?.isDownloading, isTrue);

        // Complete t2 and t3.
        gate2.complete();
        gate3.complete();
        await _waitUntil(
          () =>
              cubit.state.isTrackDownloaded('t2') &&
              cubit.state.isTrackDownloaded('t3'),
        );

        expect(cubit.state.isTrackDownloaded('t2'), isTrue);
        expect(cubit.state.isTrackDownloaded('t3'), isTrue);
        expect(cubit.state.isTrackDownloaded('t1'), isFalse);
        expect(cubit.state.totalSizeBytes, 8);

        // Duplicate enqueue of already downloaded track does not re-download.
        final callsBefore = startedDirectIds.length;
        await cubit.enqueueDownload(_song('t2'));
        expect(startedDirectIds.length, callsBefore);

        // Dismiss cancelled task row.
        cubit.dismissTask('t1');
        expect(cubit.state.taskForTrack('t1'), isNull);

        await cubit.close();
        client.close();
      },
    );

    test(
      'surfaces failure, supports retryDownload, renameOfflineTrack, and deleteOfflineTrack',
      () async {
        var shouldFail = true;
        final adapter = _MockAdapter((options, _, _) async {
          if (options.uri.path == '/api/downloads/resolve/') {
            if (shouldFail) {
              return _json(<String, dynamic>{'permitted': false});
            }
            return _json(<String, dynamic>{
              'permitted': true,
              'selected_quality': '320',
              'container': 'm4a',
              'song': <String, dynamic>{'id': 'f1', 'title': 'Retry Song'},
            });
          }
          if (options.uri.path == '/api/downloads/direct/f1/') {
            return ResponseBody.fromBytes(<int>[10, 20, 30, 40], 200);
          }
          if (options.uri.path == '/api/songs/f1/lyrics/download/') {
            return ResponseBody.fromString(
              '[00:01.00]Hello',
              200,
              headers: <String, List<String>>{
                'content-disposition': <String>[
                  'attachment; filename="Retry Song.lrc"',
                ],
              },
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
        final cubit = DownloadsCubit(
          coordinator: coordinator,
          offlineStorage: storage,
        );

        await cubit.enqueueDownload(
          _song('f1'),
          quality: PlaybackQuality.kbps320,
        );
        await _waitUntil(
          () => cubit.state.taskForTrack('f1')?.isFailed == true,
        );

        expect(cubit.state.taskForTrack('f1')?.isFailed, isTrue);
        expect(cubit.state.mutationError, isA<AuthorizationFailure>());
        cubit.clearMutationError();
        expect(cubit.state.mutationError, isNull);

        // Retry succeeds when server grants permission.
        shouldFail = false;
        await cubit.retryDownload('f1');
        await _waitUntil(() => cubit.state.isTrackDownloaded('f1'));

        expect(cubit.state.isTrackDownloaded('f1'), isTrue);
        expect(cubit.state.totalSizeBytes, 4 + '[00:01.00]Hello'.length);

        // Empty rename triggers ValidationFailure.
        final emptyRenameOk = await cubit.renameOfflineTrack('f1', '   ');
        expect(emptyRenameOk, isFalse);
        expect(cubit.state.mutationError, isA<ValidationFailure>());

        // Valid rename updates metadata cleanly.
        final renameOk = await cubit.renameOfflineTrack('f1', 'Renamed Title');
        expect(renameOk, isTrue);
        expect(cubit.state.findOfflineTrack('f1')?.title, 'Renamed Title');

        // Delete removes audio + lyrics and resets totalSizeBytes.
        final deleteOk = await cubit.deleteOfflineTrack('f1');
        expect(deleteOk, isTrue);
        expect(cubit.state.status, DownloadsLibraryStatus.empty);
        expect(cubit.state.offlineTracks, isEmpty);
        expect(cubit.state.totalSizeBytes, 0);

        // Verify device download lifecycle never invoked server DownloadRecord endpoints.
        expect(
          adapter.requests.where((r) => r.uri.path == '/api/downloads/'),
          isEmpty,
        );

        await cubit.close();
        client.close();
      },
    );

    test(
      'surfaces NetworkFailure on transfer interruption and succeeds on retry',
      () async {
        var dropConnection = true;
        final adapter = _MockAdapter((options, _, _) async {
          if (options.uri.path == '/api/downloads/resolve/') {
            return _json(<String, dynamic>{
              'permitted': true,
              'selected_quality': '160',
              'container': 'm4a',
              'song': <String, dynamic>{'id': 'net_1', 'title': 'Flaky Track'},
            });
          }
          if (options.uri.path == '/api/downloads/direct/net_1/') {
            if (dropConnection) {
              throw DioException.connectionError(
                requestOptions: options,
                reason: 'Connection dropped mid-stream',
              );
            }
            return ResponseBody.fromBytes(<int>[1, 2, 3, 4, 5], 200);
          }
          if (options.uri.path == '/api/songs/net_1/lyrics/download/') {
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
        );
        final cubit = DownloadsCubit(
          coordinator: coordinator,
          offlineStorage: storage,
        );

        await cubit.enqueueDownload(
          _song('net_1'),
          quality: PlaybackQuality.kbps160,
        );
        await _waitUntil(
          () => cubit.state.taskForTrack('net_1')?.isFailed == true,
        );

        expect(cubit.state.taskForTrack('net_1')?.error, isA<NetworkFailure>());
        expect(await storage.hasAudio('net_1'), isFalse);

        dropConnection = false;
        await cubit.retryDownload('net_1');
        await _waitUntil(() => cubit.state.isTrackDownloaded('net_1'));

        expect(cubit.state.isTrackDownloaded('net_1'), isTrue);
        expect(cubit.state.totalSizeBytes, 5);

        await cubit.close();
        client.close();
      },
    );

    test(
      'auth sign-out & account switch cancel active downloads, partition ownership, and keep offline files playable',
      () async {
        final gate = Completer<void>();
        final authService = _StubAuthApiService();
        final authCubit = AuthCubit(authApiService: authService);
        await authCubit.login(email: 'u1@example.com', password: 'pw');

        // Pre-seed a downloaded track owned by user 1.
        final stage = await storage.beginStagedAudio('u1_track');
        await storage.writeStagedAudioBytes(
          stage,
          Uint8List.fromList(<int>[1, 2, 3]),
        );
        await storage.commitStagedAudio(
          stage,
          metadata: const OfflineTrackMetadata(
            providerId: 'u1_track',
            title: 'User1 Song',
            ownerUserId: '1',
            container: 'm4a',
          ),
        );

        final adapter = _MockAdapter((options, _, cancelFuture) async {
          if (options.uri.path == '/api/downloads/resolve/') {
            return _json(<String, dynamic>{
              'permitted': true,
              'selected_quality': '160',
              'container': 'm4a',
              'song': <String, dynamic>{'id': 'inflight', 'title': 'InFlight'},
            });
          }
          if (options.uri.path == '/api/downloads/direct/inflight/') {
            await cancelFuture;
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
        final cubit = DownloadsCubit(
          coordinator: coordinator,
          offlineStorage: storage,
          authCubit: authCubit,
        );

        await cubit.loadOfflineLibrary();
        expect(cubit.state.tracksOwnedByActiveAccount, hasLength(1));
        expect(cubit.state.tracksFromOtherAccounts, isEmpty);

        // Start in-flight download then switch to user 2.
        await cubit.enqueueDownload(_song('inflight'));
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(cubit.state.taskForTrack('inflight')?.isDownloading, isTrue);

        authService.nextProfile = const UserProfile(
          id: 2,
          email: 'u2@example.com',
        );
        await authCubit.login(email: 'u2@example.com', password: 'pw');
        await Future<void>.delayed(const Duration(milliseconds: 30));

        expect(cubit.state.activeUserId, '2');
        expect(cubit.state.taskForTrack('inflight')?.isCancelled, isTrue);
        // Offline track saved under user 1 remains on device and playable.
        expect(cubit.state.offlineTracks, hasLength(1));
        expect(cubit.state.tracksOwnedByActiveAccount, isEmpty);
        expect(cubit.state.tracksFromOtherAccounts, hasLength(1));

        // Sign out cancels active tasks and preserves local offline media.
        await authCubit.logout();
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(authCubit.state, isA<AuthUnauthenticated>());
        expect(cubit.state.activeUserId, isNull);
        expect(cubit.state.offlineTracks, hasLength(1));

        if (!gate.isCompleted) gate.complete();
        await cubit.close();
        await authCubit.close();
        client.close();
      },
    );

    test(
      'dispatches playTrack, playAll, and addToQueue into PlayerBloc with artworkUrl and durationSeconds',
      () async {
        final s1 = await storage.beginStagedAudio('p1');
        await storage.writeStagedAudioBytes(
          s1,
          Uint8List.fromList(<int>[1, 2]),
        );
        await storage.commitStagedAudio(
          s1,
          metadata: const OfflineTrackMetadata(
            providerId: 'p1',
            title: 'Offline One',
            artist: 'Artist A',
            artworkUrl: 'https://cdn.example.com/p1.jpg',
            durationSeconds: 195,
            container: 'm4a',
          ),
        );

        final driver = _FakeDriver();
        final handler = BoycottAudioHandler(driver: driver);
        final playbackRepo = _NoopPlaybackRepo();
        final sourceResolver = PlaybackSourceResolver(
          offlineStorage: storage,
          playbackRepository: playbackRepo,
        );
        final telemetry = PlaybackTelemetryService(
          playbackRepository: playbackRepo,
        );
        final playerBloc = PlayerBloc(
          audioHandler: handler,
          sourceResolver: sourceResolver,
          telemetryService: telemetry,
        );

        final client = buildClient(_MockAdapter((_, _, _) async => _json({})));
        final coordinator = OfflineDownloadCoordinator(
          downloadsRepository: BackendDownloadsRepository(apiClient: client),
          lyricsRepository: BackendLyricsRepository(apiClient: client),
          offlineStorage: storage,
        );
        final cubit = DownloadsCubit(
          coordinator: coordinator,
          offlineStorage: storage,
          playerBloc: playerBloc,
        );

        await cubit.loadOfflineLibrary();
        final track = cubit.state.offlineTracks.single;

        cubit.playTrack(track);
        await _waitUntil(
          () =>
              playerBloc.state.currentTrack?.providerId == 'p1' &&
              driver.loadedUris.isNotEmpty &&
              playerBloc.state.sourceType == PlaybackSourceType.offline,
        );

        expect(playerBloc.state.currentTrack?.providerId, 'p1');
        expect(
          playerBloc.state.currentTrack?.artworkUrl,
          'https://cdn.example.com/p1.jpg',
        );
        expect(
          playerBloc.state.currentTrack?.metadataDuration,
          const Duration(seconds: 195),
        );
        expect(playerBloc.state.sourceType, PlaybackSourceType.offline);
        expect(driver.loadedUris.single.scheme, 'file');

        cubit.addToQueue(track);
        await _waitUntil(() => playerBloc.state.queue.length == 2);
        expect(playerBloc.state.queue, hasLength(2));

        playerBloc.add(const StopRequested());
        cubit.playAll();
        await _waitUntil(
          () =>
              playerBloc.state.sourceContext == 'downloads' &&
              driver.loadedUris.length >= 2,
        );
        expect(playerBloc.state.sourceContext, 'downloads');

        await cubit.close();
        await playerBloc.close();
        await handler.dispose();
        client.close();
      },
    );

    test(
      'loadOfflineLibrary handles synchronous throws before first await without LateInitializationError and retries cleanly',
      () async {
        final coordinator = _SyncThrowingCoordinator();
        final cubit = DownloadsCubit(
          coordinator: coordinator,
          offlineStorage: _StubOfflineStorage(),
        );

        await cubit.loadOfflineLibrary();
        expect(cubit.state.status, DownloadsLibraryStatus.error);
        expect(cubit.state.error, isNotNull);
        expect(cubit.state.isRefreshing, isFalse);

        // Next call must not reuse a stale in-flight future and should recover.
        coordinator.shouldThrow = false;
        await cubit.loadOfflineLibrary(forceRefresh: true);
        expect(cubit.state.status, DownloadsLibraryStatus.empty);
        expect(cubit.state.error, isNull);
        expect(cubit.state.isRefreshing, isFalse);

        await cubit.close();
      },
    );
  });
}

class _SyncThrowingCoordinator extends Fake
    implements OfflineDownloadCoordinator {
  bool shouldThrow = true;

  @override
  Future<int> cleanupOrphanedStagingFiles() async => 0;

  @override
  Future<List<OfflineTrackRecord>> listOfflineTracks() {
    if (shouldThrow) {
      throw StateError('Synchronous storage failure');
    }
    return Future<List<OfflineTrackRecord>>.value(const <OfflineTrackRecord>[]);
  }

  @override
  Future<int> computeTotalSizeBytes() async => 0;
}

class _StubOfflineStorage extends Fake implements OfflineMediaStorage {
  @override
  bool get isSupported => true;

  @override
  bool get hasNativeFilesystemGuarantees => false;
}
