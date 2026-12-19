import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:boycott_subscription/core/config/app_config.dart';
import 'package:boycott_subscription/core/constants/api_constants.dart';
import 'package:boycott_subscription/core/network/api_client.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/core/platform/platform_capabilities.dart';
import 'package:boycott_subscription/core/storage/auth_session_storage.dart';
import 'package:boycott_subscription/core/storage/offline_media_storage.dart';
import 'package:boycott_subscription/core/storage/offline_media_storage_io.dart';
import 'package:boycott_subscription/core/storage/offline_media_storage_web.dart';
import 'package:boycott_subscription/features/account/models/user_preferences.dart';
import 'package:boycott_subscription/features/downloads/repositories/downloads_repository.dart';
import 'package:boycott_subscription/features/downloads/services/offline_download_service.dart';
import 'package:boycott_subscription/features/lyrics/cubit/lyrics_cubit.dart';
import 'package:boycott_subscription/features/lyrics/cubit/lyrics_state.dart';
import 'package:boycott_subscription/features/lyrics/repositories/lyrics_repository.dart';
import 'package:boycott_subscription/features/playback/bloc/player_bloc.dart';
import 'package:boycott_subscription/features/playback/bloc/player_event.dart';
import 'package:boycott_subscription/features/playback/models/queue_item.dart';
import 'package:boycott_subscription/features/playback/repositories/playback_repository.dart';
import 'package:boycott_subscription/features/playback/services/audio_playback_driver.dart';
import 'package:boycott_subscription/features/playback/services/boycott_audio_handler.dart';
import 'package:boycott_subscription/features/playback/services/playback_source_resolver.dart';
import 'package:boycott_subscription/features/playback/services/playback_telemetry_service.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:just_audio_background/just_audio_background.dart';

class _SwitchableOfflineAdapter implements HttpClientAdapter {
  bool offline = false;
  int resolveOrStreamCallsWhileOffline = 0;
  int telemetryCallsWhileOffline = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.uri.path;
    if (offline) {
      if (path == ApiEndpoints.playbackEvents ||
          path == ApiEndpoints.playbackProgress) {
        telemetryCallsWhileOffline++;
      } else {
        resolveOrStreamCallsWhileOffline++;
      }
      throw DioException.connectionError(
        requestOptions: options,
        reason: 'Device is offline',
      );
    }
    if (path == '/api/downloads/resolve/') {
      final data = options.data as Map<String, dynamic>;
      final pid = data['provider_id'] as String;
      return ResponseBody.fromString(
        jsonEncode(<String, dynamic>{
          'permitted': true,
          'selected_quality': '320',
          'container': 'm4a',
          'codec': 'aac-lc',
          'song': <String, dynamic>{
            'id': 'jiosaavn:song:$pid',
            'provider_id': pid,
            'title': 'Offline Ready $pid',
            'artwork_url': 'https://cdn.example.com/$pid.jpg',
            'duration_seconds': 240,
            'artists': <Map<String, dynamic>>[
              <String, dynamic>{'id': 'a1', 'name': 'Test Singer'},
            ],
          },
        }),
        200,
        headers: <String, List<String>>{
          Headers.contentTypeHeader: <String>[Headers.jsonContentType],
        },
      );
    }
    if (path == '/api/downloads/direct/off_with_lyrics/' ||
        path == '/api/downloads/direct/off_no_lyrics/') {
      return ResponseBody.fromBytes(
        <int>[1, 2, 3, 4, 5, 6, 7, 8],
        200,
        headers: <String, List<String>>{
          'content-length': <String>['8'],
        },
      );
    }
    if (path == '/api/songs/off_with_lyrics/lyrics/download/') {
      return ResponseBody.fromString(
        '[00:01.00] First offline line\n[00:05.00] Second offline line',
        200,
        headers: <String, List<String>>{
          'content-disposition': <String>[
            'attachment; filename="off_with_lyrics.lrc"',
          ],
        },
      );
    }
    if (path == '/api/songs/off_no_lyrics/lyrics/download/') {
      return ResponseBody.fromString(
        jsonEncode(<String, dynamic>{
          'error': <String, dynamic>{
            'code': ApiErrorCodes.lyricsNotFound,
            'message': 'No lyrics available.',
          },
        }),
        404,
        headers: <String, List<String>>{
          Headers.contentTypeHeader: <String>[Headers.jsonContentType],
        },
      );
    }
    throw StateError('Unexpected endpoint: $path');
  }

  @override
  void close({bool force = false}) {}
}

class _FakeAudioDriver implements AudioPlaybackDriver {
  final _snap = StreamController<DriverPlaybackSnapshot>.broadcast();
  final _pos = StreamController<Duration>.broadcast();
  final _dur = StreamController<Duration?>.broadcast();
  final _buf = StreamController<Duration>.broadcast();
  final _vol = StreamController<double>.broadcast();
  final _err = StreamController<DriverPlaybackError>.broadcast();
  final List<({Uri uri, MediaItem mediaItem})> loadedSources =
      <({Uri uri, MediaItem mediaItem})>[];
  bool _playing = false;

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
  bool get playing => _playing;

  @override
  Duration get position => Duration.zero;

  @override
  Duration? get duration => const Duration(seconds: 240);

  @override
  Future<void> setAudioSource({
    required Uri uri,
    required MediaItem mediaItem,
    Duration initialPosition = Duration.zero,
    bool preload = true,
  }) async {
    loadedSources.add((uri: uri, mediaItem: mediaItem));
    _snap.add(
      const DriverPlaybackSnapshot(
        processingState: DriverProcessingState.ready,
        playing: false,
      ),
    );
  }

  @override
  Future<void> play() async {
    _playing = true;
    _snap.add(
      const DriverPlaybackSnapshot(
        processingState: DriverProcessingState.ready,
        playing: true,
      ),
    );
  }

  @override
  Future<void> pause() async {
    _playing = false;
  }

  @override
  Future<void> stop() async {
    _playing = false;
  }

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

Future<void> _waitUntil(
  bool Function() predicate, {
  Duration timeout = const Duration(seconds: 3),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!predicate()) {
    if (DateTime.now().isAfter(deadline)) {
      break;
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  late Directory tempDir;
  late NativeOfflineMediaStorage storage;
  late _SwitchableOfflineAdapter adapter;
  late ApiClient apiClient;
  late OfflineDownloadCoordinator coordinator;
  late LyricsCubit lyricsCubit;
  late _FakeAudioDriver driver;
  late BoycottAudioHandler audioHandler;
  late PlayerBloc playerBloc;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('boycott_offline_e2e_');
    storage = NativeOfflineMediaStorage(
      baseDirectoryPath: '${tempDir.path}/offline_media',
      legacyDirectories: const <String>[],
    );
    adapter = _SwitchableOfflineAdapter();
    apiClient = ApiClient(
      config: AppConfig.validated(
        environmentRaw: 'development',
        apiBaseUrlRaw: 'https://api.boycottsub.example',
        enableHttpLogging: false,
      ),
      capabilities: PlatformCapabilities.forPlatform(AppTargetPlatform.android),
      accessTokenStore: InMemoryAccessTokenStore()..writeAccessToken('jwt-1'),
      credentialStorage: InMemoryAuthCredentialStorage(),
      httpClientAdapter: adapter,
    );
    final downloadsRepo = BackendDownloadsRepository(apiClient: apiClient);
    final lyricsRepo = BackendLyricsRepository(apiClient: apiClient);
    final playbackRepo = BackendPlaybackRepository(apiClient: apiClient);

    coordinator = OfflineDownloadCoordinator(
      downloadsRepository: downloadsRepo,
      lyricsRepository: lyricsRepo,
      offlineStorage: storage,
    );
    lyricsCubit = LyricsCubit(
      lyricsRepository: lyricsRepo,
      offlineStorage: storage,
    );
    driver = _FakeAudioDriver();
    audioHandler = BoycottAudioHandler(driver: driver);
    playerBloc = PlayerBloc(
      audioHandler: audioHandler,
      sourceResolver: PlaybackSourceResolver(
        offlineStorage: storage,
        playbackRepository: playbackRepo,
      ),
      telemetryService: PlaybackTelemetryService(
        playbackRepository: playbackRepo,
      ),
      lyricsCubit: lyricsCubit,
    );
  });

  tearDown(() async {
    await playerBloc.close();
    await lyricsCubit.close();
    await audioHandler.dispose();
    apiClient.close();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  test(
    'downloaded track plays local audio and loads local LRC lyrics with zero network calls when offline',
    () async {
      // 1. Download two tracks while online: one with .lrc sidecar, one without.
      final withLyrics = await coordinator.downloadTrack(
        providerId: 'off_with_lyrics',
        quality: PlaybackQuality.kbps320,
      );
      final withoutLyrics = await coordinator.downloadTrack(
        providerId: 'off_no_lyrics',
        quality: PlaybackQuality.kbps160,
      );

      // 2. Disconnect network completely.
      adapter.offline = true;
      adapter.resolveOrStreamCallsWhileOffline = 0;

      // 3. Play downloaded track with lyrics via PlayerBloc.
      final item1 = QueueItem.fromOfflineRecord(withLyrics);
      playerBloc.add(PlayTrackRequested(track: item1));
      await _waitUntil(
        () =>
            playerBloc.state.sourceType == PlaybackSourceType.offline &&
            driver.loadedSources.isNotEmpty &&
            lyricsCubit.state.status == LyricsStatus.synced,
      );

      expect(adapter.resolveOrStreamCallsWhileOffline, 0);
      expect(playerBloc.state.sourceType, PlaybackSourceType.offline);
      expect(driver.loadedSources.last.uri.scheme, 'file');
      expect(
        File.fromUri(driver.loadedSources.last.uri).path,
        withLyrics.audioLocation,
      );
      expect(lyricsCubit.state.status, LyricsStatus.synced);
      expect(lyricsCubit.state.isFromOfflineSidecar, isTrue);
      expect(lyricsCubit.state.lines.first.text, 'First offline line');

      // 4. Play downloaded track without sidecar while offline: audio still plays,
      //    lyrics fall back cleanly to unavailable when network fails.
      final item2 = QueueItem.fromOfflineRecord(withoutLyrics);
      playerBloc.add(PlayTrackRequested(track: item2));
      await _waitUntil(
        () =>
            driver.loadedSources.length >= 2 &&
            lyricsCubit.state.status == LyricsStatus.unavailable,
      );

      expect(playerBloc.state.sourceType, PlaybackSourceType.offline);
      expect(
        File.fromUri(driver.loadedSources.last.uri).path,
        withoutLyrics.audioLocation,
      );
      expect(lyricsCubit.state.status, LyricsStatus.unavailable);

      // 5. Existing queue order is preserved when playing offline tracks in a mixed queue.
      final onlineOnly = QueueItem.fromNormalizedSong(
        const NormalizedSong(
          id: 'jiosaavn:song:not_downloaded',
          provider: 'jiosaavn',
          providerId: 'not_downloaded',
          title: 'Online Only',
        ),
      );
      adapter.resolveOrStreamCallsWhileOffline = 0;
      playerBloc.add(
        PlayTrackRequested(
          track: item1,
          queue: <QueueItem>[item1, onlineOnly, item2],
          initialIndex: 0,
          sourceContext: 'downloads',
        ),
      );
      await _waitUntil(
        () =>
            playerBloc.state.queue.length == 3 &&
            driver.loadedSources.length >= 3 &&
            lyricsCubit.state.status == LyricsStatus.synced,
      );

      expect(adapter.resolveOrStreamCallsWhileOffline, 0);
      expect(playerBloc.state.queue.map((e) => e.providerId).toList(), <String>[
        'off_with_lyrics',
        'not_downloaded',
        'off_no_lyrics',
      ]);
      expect(playerBloc.state.currentIndex, 0);

      // 6. Deleting an offline track removes its lyrics sidecar so stale lyrics are not read.
      await coordinator.deleteOfflineTrack('off_with_lyrics');
      await lyricsCubit.loadLyricsForTrack(
        'off_with_lyrics',
        forceRefresh: true,
      );
      expect(lyricsCubit.state.isFromOfflineSidecar, isFalse);
      expect(lyricsCubit.state.status, LyricsStatus.error);

      // 7. Non-downloaded track still attempts online resolution and fails cleanly offline.
      playerBloc.add(PlayTrackRequested(track: onlineOnly));
      await _waitUntil(() => playerBloc.state.error != null);

      expect(adapter.resolveOrStreamCallsWhileOffline, greaterThan(0));
      expect(playerBloc.state.error, isNotNull);
    },
  );

  test(
    'WebOfflineMediaStorage resolves playable data URI and offline LRC lyrics with zero network calls',
    () async {
      final webHiveDir = Directory.systemTemp.createTempSync(
        'boycott_web_e2e_',
      );
      try {
        Hive.init(webHiveDir.path);
        final webStorage = WebOfflineMediaStorage(
          metaBoxName: 'e2e_web_meta',
          audioBoxName: 'e2e_web_audio',
          lyricsBoxName: 'e2e_web_lyrics',
        );
        final stage = await webStorage.beginStagedAudio('web_off_1');
        await webStorage.writeStagedAudioBytes(
          stage,
          Uint8List.fromList(<int>[11, 22, 33, 44]),
        );
        final record = await webStorage.commitStagedAudio(
          stage,
          metadata: const OfflineTrackMetadata(
            providerId: 'web_off_1',
            title: 'Web Offline Track',
            container: 'm4a',
          ),
          lyrics: const OfflineLyricsPayload(
            content: '[00:02.00] Browser offline line',
            format: OfflineLyricsFormat.lrc,
          ),
        );

        adapter.offline = true;
        adapter.resolveOrStreamCallsWhileOffline = 0;

        final webLyricsCubit = LyricsCubit(
          lyricsRepository: BackendLyricsRepository(apiClient: apiClient),
          offlineStorage: webStorage,
        );
        final webDriver = _FakeAudioDriver();
        final webHandler = BoycottAudioHandler(driver: webDriver);
        final webPlayerBloc = PlayerBloc(
          audioHandler: webHandler,
          sourceResolver: PlaybackSourceResolver(
            offlineStorage: webStorage,
            playbackRepository: BackendPlaybackRepository(apiClient: apiClient),
          ),
          telemetryService: PlaybackTelemetryService(
            playbackRepository: BackendPlaybackRepository(apiClient: apiClient),
          ),
          lyricsCubit: webLyricsCubit,
        );

        webPlayerBloc.add(
          PlayTrackRequested(track: QueueItem.fromOfflineRecord(record)),
        );
        await _waitUntil(
          () =>
              webPlayerBloc.state.sourceType == PlaybackSourceType.offline &&
              webDriver.loadedSources.isNotEmpty &&
              webLyricsCubit.state.status == LyricsStatus.synced,
        );

        expect(adapter.resolveOrStreamCallsWhileOffline, 0);
        expect(webPlayerBloc.state.sourceType, PlaybackSourceType.offline);
        expect(webDriver.loadedSources.single.uri.scheme, 'data');
        expect(webLyricsCubit.state.status, LyricsStatus.synced);
        expect(webLyricsCubit.state.isFromOfflineSidecar, isTrue);
        expect(webLyricsCubit.state.lines.single.text, 'Browser offline line');

        await webPlayerBloc.close();
        await webLyricsCubit.close();
        await webHandler.dispose();
        await Hive.close();
      } finally {
        if (webHiveDir.existsSync()) {
          webHiveDir.deleteSync(recursive: true);
        }
      }
    },
  );
}
