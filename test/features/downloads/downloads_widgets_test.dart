import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:boycott_subscription/Bloc/bloc_model.dart';
import 'package:boycott_subscription/Downloads/song_pipeline_service.dart';
import 'package:boycott_subscription/Ui/download_quality_dialog.dart';
import 'package:boycott_subscription/Ui/downloads_page.dart';
import 'package:boycott_subscription/Ui/home.dart';
import 'package:boycott_subscription/Ui/player_page.dart';
import 'package:boycott_subscription/app/app.dart';
import 'package:boycott_subscription/app/di/injection.dart';
import 'package:boycott_subscription/core/config/app_config.dart';
import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/network/api_client.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/core/platform/platform_capabilities.dart';
import 'package:boycott_subscription/core/storage/auth_session_storage.dart';
import 'package:boycott_subscription/core/storage/download_destination.dart';
import 'package:boycott_subscription/core/storage/offline_media_storage.dart';
import 'package:boycott_subscription/core/storage/preferences_storage.dart';
import 'package:boycott_subscription/core/storage/public_media_exporter.dart';
import 'package:boycott_subscription/features/account/models/user_preferences.dart';
import 'package:boycott_subscription/features/catalog/utils/catalog_item_helpers.dart';
import 'package:boycott_subscription/features/downloads/cubit/downloads_cubit.dart';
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
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:material_ui/material_ui.dart';

class _FakeAudioPlayer implements AudioPlayer {
  final _playerStateController = StreamController<PlayerState>.broadcast();
  final _currentIndexController = StreamController<int?>.broadcast();
  final _positionController = StreamController<Duration>.broadcast();
  final _durationController = StreamController<Duration?>.broadcast();
  final _playingController = StreamController<bool>.broadcast();

  @override
  Stream<PlayerState> get playerStateStream => _playerStateController.stream;

  @override
  Stream<int?> get currentIndexStream => _currentIndexController.stream;

  @override
  Stream<Duration> get positionStream => _positionController.stream;

  @override
  Stream<Duration?> get durationStream => _durationController.stream;

  @override
  Stream<bool> get playingStream => _playingController.stream;

  @override
  bool get playing => false;

  @override
  Future<void> seekToNext() async {}

  @override
  Future<void> dispose() async {
    await _playerStateController.close();
    await _currentIndexController.close();
    await _positionController.close();
    await _durationController.close();
    await _playingController.close();
  }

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
  }) async => PlaybackResolution(
    provider: 'jiosaavn',
    providerId: request.providerId,
    streamUrl: '/api/playback/stream/${request.providerId}/',
    resolvedStreamUri: Uri.parse(
      'https://api.boycottsub.example/api/playback/stream/${request.providerId}/',
    ),
    selectedQuality: '160',
  );

  @override
  Uri resolveStreamUri(String streamUrlOrPath) =>
      Uri.parse('https://api.boycottsub.example').resolve(streamUrlOrPath);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Adapter implements HttpClientAdapter {
  _Adapter(this.onFetch);

  final Future<ResponseBody> Function(
    RequestOptions options,
    Future<void>? cancelFuture,
  )
  onFetch;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) => onFetch(options, cancelFuture);

  @override
  void close({bool force = false}) {}
}

class _InMemoryOfflineMediaStorage implements OfflineMediaStorage {
  _InMemoryOfflineMediaStorage({
    this.supported = true,
    this.nativeFilesystemGuarantees = true,
  });

  final bool supported;
  final bool nativeFilesystemGuarantees;

  final Map<String, Uint8List> _staged = <String, Uint8List>{};
  final Map<String, OfflineTrackRecord> _tracks =
      <String, OfflineTrackRecord>{};
  final Map<String, Uint8List> _audioBytes = <String, Uint8List>{};
  final Map<String, String> _lyrics = <String, String>{};
  int _stageCounter = 0;

  @override
  bool get isSupported => supported;

  @override
  bool get hasNativeFilesystemGuarantees => nativeFilesystemGuarantees;

  @override
  Future<OfflineTrackRecord?> getTrack(String providerId) async =>
      _tracks[providerId];

  @override
  Future<bool> hasAudio(String providerId) async =>
      _tracks.containsKey(providerId) && _audioBytes.containsKey(providerId);

  @override
  Future<bool> hasTrackByTitle(String title) async =>
      (await resolveAudioLocationByTitle(title)) != null;

  @override
  Future<String?> resolveAudioLocation(String providerId) async =>
      _tracks[providerId]?.audioLocation;

  @override
  Future<String?> resolveAudioLocationByTitle(String title) async {
    final normalized = title.trim().toLowerCase();
    for (final track in _tracks.values) {
      if (track.title.trim().toLowerCase() == normalized) {
        return track.audioLocation;
      }
    }
    return null;
  }

  @override
  Future<String?> readLyrics(String providerId) async => _lyrics[providerId];

  @override
  Future<List<OfflineTrackRecord>> listTracks() async {
    final items = _tracks.values.toList(growable: false);
    items.sort((a, b) {
      final bTime = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      final aTime = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      return bTime.compareTo(aTime);
    });
    return List<OfflineTrackRecord>.unmodifiable(items);
  }

  @override
  Future<OfflineStageHandle> beginStagedAudio(
    String providerId, {
    String extension = 'm4a',
  }) async {
    _stageCounter++;
    return OfflineStageHandle(
      providerId: providerId,
      stagingLocation: 'mem://staging/${providerId}_$_stageCounter.part',
      extension: extension,
    );
  }

  @override
  Future<void> writeStagedAudioBytes(
    OfflineStageHandle handle,
    Uint8List bytes,
  ) async {
    _staged[handle.stagingLocation] = Uint8List.fromList(bytes);
  }

  @override
  Future<OfflineTrackRecord> commitStagedAudio(
    OfflineStageHandle handle, {
    required OfflineTrackMetadata metadata,
    OfflineLyricsPayload? lyrics,
  }) async {
    final bytes = _staged.remove(handle.stagingLocation);
    if (bytes == null || bytes.isEmpty) {
      throw const StorageFailure(
        message: 'Staged offline audio missing.',
        code: 'OFFLINE_STAGE_MISSING',
      );
    }
    final pid = metadata.providerId;
    _audioBytes[pid] = bytes;
    String? lyricsLocation;
    OfflineLyricsFormat? lyricsFormat;
    if (lyrics != null && lyrics.content.trim().isNotEmpty) {
      _lyrics[pid] = lyrics.content;
      lyricsLocation = 'mem://lyrics/$pid.${lyrics.format.extension}';
      lyricsFormat = lyrics.format;
    }
    final audioUri = Uri.dataFromBytes(bytes, mimeType: 'audio/mp4').toString();
    final record = OfflineTrackRecord(
      providerId: pid,
      title: metadata.title,
      audioLocation: audioUri,
      lyricsLocation: lyricsLocation,
      lyricsFormat: lyricsFormat,
      quality: metadata.quality,
      fileSizeBytes: bytes.length,
      artist: metadata.artist,
      album: metadata.album,
      artworkUrl: metadata.artworkUrl,
      durationSeconds: metadata.durationSeconds,
      ownerUserId: metadata.ownerUserId,
      container: metadata.container,
      codec: metadata.codec,
      baseFilename: metadata.baseFilename ?? metadata.title,
      createdAt: metadata.createdAt ?? DateTime.now().toUtc(),
      updatedAt: metadata.updatedAt ?? DateTime.now().toUtc(),
      isPersistentFile: nativeFilesystemGuarantees,
    );
    _tracks[pid] = record;
    return record;
  }

  @override
  Future<void> abortStagedAudio(OfflineStageHandle handle) async {
    _staged.remove(handle.stagingLocation);
  }

  @override
  Future<void> saveLyricsSidecar(
    String providerId,
    OfflineLyricsPayload lyrics,
  ) async {
    _lyrics[providerId] = lyrics.content;
  }

  @override
  Future<OfflineTrackRecord> renameTrack(
    String providerId,
    String newTitle,
  ) async {
    final existing = _tracks[providerId];
    if (existing == null) {
      throw const NotFoundFailure(message: 'Track not found', statusCode: 404);
    }
    final updated = existing.copyWith(
      title: newTitle.trim(),
      baseFilename: newTitle.trim(),
      updatedAt: DateTime.now().toUtc(),
    );
    _tracks[providerId] = updated;
    return updated;
  }

  @override
  Future<void> deleteTrackMedia(String providerId) async {
    _tracks.remove(providerId);
    _audioBytes.remove(providerId);
    _lyrics.remove(providerId);
  }

  @override
  Future<int> computeTotalSizeBytes() async {
    var total = 0;
    for (final audio in _audioBytes.values) {
      total += audio.length;
    }
    for (final lyric in _lyrics.values) {
      total += utf8.encode(lyric).length;
    }
    return total;
  }

  @override
  Future<int> cleanupOrphanedStagingFiles() async {
    final count = _staged.length;
    _staged.clear();
    return count;
  }
}

class _OfflineSmokeHttpOverrides extends HttpOverrides {
  static const List<int> _transparentPng = <int>[
    0x89,
    0x50,
    0x4E,
    0x47,
    0x0D,
    0x0A,
    0x1A,
    0x0A,
    0x00,
    0x00,
    0x00,
    0x0D,
    0x49,
    0x48,
    0x44,
    0x52,
    0x00,
    0x00,
    0x00,
    0x01,
    0x00,
    0x00,
    0x00,
    0x01,
    0x08,
    0x06,
    0x00,
    0x00,
    0x00,
    0x1F,
    0x15,
    0xC4,
    0x89,
    0x00,
    0x00,
    0x00,
    0x0A,
    0x49,
    0x44,
    0x41,
    0x54,
    0x78,
    0x9C,
    0x63,
    0x00,
    0x01,
    0x00,
    0x00,
    0x05,
    0x00,
    0x01,
    0x0D,
    0x0A,
    0x2D,
    0xB4,
    0x00,
    0x00,
    0x00,
    0x00,
    0x49,
    0x45,
    0x4E,
    0x44,
    0xAE,
    0x42,
    0x60,
    0x82,
  ];

  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      _OfflineHttpClient(_transparentPng);
}

class _OfflineHttpClient implements HttpClient {
  _OfflineHttpClient(this._pngBytes);

  final List<int> _pngBytes;

  @override
  bool autoUncompress = true;

  @override
  Future<HttpClientRequest> getUrl(Uri url) async =>
      _OfflineHttpClientRequest(url, _pngBytes);

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async =>
      _OfflineHttpClientRequest(url, _pngBytes);

  @override
  void close({bool force = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _OfflineHttpClientRequest implements HttpClientRequest {
  _OfflineHttpClientRequest(this.uri, this._pngBytes);

  @override
  final Uri uri;
  final List<int> _pngBytes;

  @override
  bool followRedirects = true;

  @override
  int maxRedirects = 5;

  @override
  bool persistentConnection = false;

  @override
  int contentLength = -1;

  @override
  final HttpHeaders headers = _OfflineHttpHeaders();

  @override
  Future<void> addStream(Stream<List<int>> stream) async {
    await stream.drain<void>();
  }

  @override
  Future<HttpClientResponse> close() async {
    final path = uri.path.toLowerCase();
    final isImage =
        path.endsWith('.jpg') ||
        path.endsWith('.jpeg') ||
        path.endsWith('.png') ||
        path.endsWith('.webp');
    return _OfflineHttpClientResponse(isImage ? _pngBytes : utf8.encode('{}'));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _OfflineHttpHeaders implements HttpHeaders {
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {}

  @override
  void add(String name, Object value, {bool preserveHeaderCase = false}) {}

  @override
  String? value(String name) => null;

  @override
  void forEach(void Function(String name, List<String> values) action) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _OfflineHttpClientResponse extends Stream<List<int>>
    implements HttpClientResponse {
  _OfflineHttpClientResponse(this._bytes);

  final List<int> _bytes;

  @override
  int get statusCode => HttpStatus.ok;

  @override
  int get contentLength => _bytes.length;

  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;

  @override
  HttpHeaders get headers => _OfflineHttpHeaders();

  @override
  bool get isRedirect => false;

  @override
  bool get persistentConnection => false;

  @override
  String get reasonPhrase => 'OK';

  @override
  List<RedirectInfo> get redirects => const <RedirectInfo>[];

  @override
  List<Cookie> get cookies => const <Cookie>[];

  @override
  X509Certificate? get certificate => null;

  @override
  HttpConnectionInfo? get connectionInfo => null;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    return Stream<List<int>>.fromIterable(<List<int>>[_bytes]).listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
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
  late Directory hiveDir;
  late _InMemoryOfflineMediaStorage storage;
  late _FakeAudioPlayer audioPlayer;
  late _FakeDriver driver;
  late BoycottAudioHandler audioHandler;
  late PlayerBloc playerBloc;
  late AppConfig config;
  HttpOverrides? previousHttpOverrides;

  setUp(() async {
    previousHttpOverrides = HttpOverrides.current;
    HttpOverrides.global = _OfflineSmokeHttpOverrides();

    hiveDir = Directory.systemTemp.createTempSync('boycott_dl_hive_');
    Hive.init(hiveDir.path);
    await Hive.openBox('favorite');
    await Hive.openBox('settings');

    storage = _InMemoryOfflineMediaStorage();
    audioPlayer = _FakeAudioPlayer();
    driver = _FakeDriver();
    audioHandler = BoycottAudioHandler(driver: driver);
    playerBloc = PlayerBloc(
      audioHandler: audioHandler,
      sourceResolver: PlaybackSourceResolver(
        offlineStorage: storage,
        playbackRepository: _NoopPlaybackRepo(),
      ),
      telemetryService: PlaybackTelemetryService(
        playbackRepository: _NoopPlaybackRepo(),
      ),
    );
    config = AppConfig.validated(
      environmentRaw: 'development',
      apiBaseUrlRaw: 'https://api.boycottsub.example',
      enableHttpLogging: false,
    );
  });

  tearDown(() async {
    await sl.reset();
    await playerBloc.close();
    await audioHandler.dispose();
    await audioPlayer.dispose();
    await Hive.close();
    if (hiveDir.existsSync()) hiveDir.deleteSync(recursive: true);
    HttpOverrides.global = previousHttpOverrides;
  });

  ApiClient buildClient(_Adapter adapter) {
    return ApiClient(
      config: config,
      capabilities: PlatformCapabilities.forPlatform(AppTargetPlatform.android),
      accessTokenStore: InMemoryAccessTokenStore()..writeAccessToken('jwt-1'),
      credentialStorage: InMemoryAuthCredentialStorage(),
      httpClientAdapter: adapter,
    );
  }

  Widget wrapWithBlocs(Widget child, DownloadsCubit downloadsCubit) {
    return MultiBlocProvider(
      providers: [
        BlocProvider<ActiveColor>(create: (_) => ActiveColor()),
        BlocProvider<Apptheam>(create: (_) => Apptheam()),
        BlocProvider<PlayIndex>(create: (_) => PlayIndex()),
        BlocProvider<Seeker>(create: (_) => Seeker()),
        BlocProvider<Lyrices>(create: (_) => Lyrices()),
        BlocProvider<SongDownloads>(
          create: (_) =>
              SongDownloads(SongPipelineService(offlineStorage: storage)),
        ),
        BlocProvider<PlayerBloc>.value(value: playerBloc),
        BlocProvider<DownloadsCubit>.value(value: downloadsCubit),
      ],
      child: MaterialApp(home: child),
    );
  }

  testWidgets(
    'DownloadsPage renders empty state, Web storage notice, active progress/cancel, retry/dismiss, play, rename, and confirmed delete',
    (tester) async {
      final transferGate = Completer<void>();

      final adapter = _Adapter((options, cancelFuture) async {
        final path = options.uri.path;
        if (path == '/api/downloads/resolve/') {
          final pid = (options.data as Map<String, dynamic>)['provider_id'];
          if (pid == 'fail_track') {
            return _json(<String, dynamic>{'permitted': false});
          }
          return _json(<String, dynamic>{
            'permitted': true,
            'selected_quality': '320',
            'container': 'm4a',
            'song': <String, dynamic>{'id': pid, 'title': 'Queued $pid'},
          });
        }
        if (path == '/api/downloads/direct/active_track/') {
          unawaited(
            cancelFuture?.then((_) {
              if (!transferGate.isCompleted) transferGate.complete();
            }),
          );
          await transferGate.future;
          if (options.cancelToken?.isCancelled == true) {
            throw DioException(
              requestOptions: options,
              type: DioExceptionType.cancel,
            );
          }
          return ResponseBody.fromBytes(<int>[1, 2, 3], 200);
        }
        return _json(<String, dynamic>{}, statusCode: 404);
      });

      final client = buildClient(adapter);
      final webStorage = _InMemoryOfflineMediaStorage(
        supported: true,
        nativeFilesystemGuarantees: false,
      );
      final coordinator = OfflineDownloadCoordinator(
        downloadsRepository: BackendDownloadsRepository(apiClient: client),
        lyricsRepository: BackendLyricsRepository(apiClient: client),
        offlineStorage: webStorage,
      );
      final cubit = DownloadsCubit(
        coordinator: coordinator,
        offlineStorage: webStorage,
        playerBloc: playerBloc,
      );

      await tester.pumpWidget(
        wrapWithBlocs(
          DownloadsPage(player: audioPlayer, downloadsCubit: cubit),
          cubit,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Offline Library'), findsOneWidget);
      expect(find.text('No offline tracks saved yet'), findsOneWidget);
      expect(
        find.textContaining(
          'Browser IndexedDB offline storage is origin-scoped',
        ),
        findsOneWidget,
      );

      // Persist one saved track with lyrics and reload.
      final s1 = await webStorage.beginStagedAudio('saved_ui');
      await webStorage.writeStagedAudioBytes(
        s1,
        Uint8List.fromList(List<int>.filled(2048, 5)),
      );
      await webStorage.commitStagedAudio(
        s1,
        metadata: const OfflineTrackMetadata(
          providerId: 'saved_ui',
          title: 'Sunrise Groove',
          artist: 'A. R. Rahman',
          durationSeconds: 185,
          quality: '320',
          container: 'm4a',
        ),
        lyrics: const OfflineLyricsPayload(
          content: '[00:01.00]Sunrise',
          format: OfflineLyricsFormat.lrc,
        ),
      );

      await cubit.loadOfflineLibrary(forceRefresh: true);
      await tester.pumpAndSettle();

      expect(find.text('1 track saved'), findsOneWidget);
      expect(find.text('Sunrise Groove'), findsOneWidget);
      expect(
        find.textContaining('A. R. Rahman • 3:05 • 2.0 KB • 320 kbps • Lyrics'),
        findsOneWidget,
      );
      expect(find.byTooltip('Play All Offline'), findsOneWidget);

      // Enqueue an active download and a failing download.
      await cubit.enqueueDownload(
        const NormalizedSong(
          id: 'jiosaavn:song:active_track',
          provider: 'jiosaavn',
          providerId: 'active_track',
          title: 'Active Song',
        ),
      );
      await cubit.enqueueDownload(
        const NormalizedSong(
          id: 'jiosaavn:song:fail_track',
          provider: 'jiosaavn',
          providerId: 'fail_track',
          title: 'Blocked Song',
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('Downloads Queue'), findsOneWidget);
      expect(find.text('Active Song'), findsOneWidget);
      expect(find.text('Blocked Song'), findsOneWidget);

      // Cancel active download from the UI button.
      await tester.tap(find.byTooltip('Cancel download'));
      await tester.pumpAndSettle();
      expect(cubit.state.taskForTrack('active_track')?.isCancelled, isTrue);

      // Dismiss cancelled and failed tasks via clear icons.
      await tester.tap(find.byTooltip('Dismiss').first);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Dismiss').first);
      await tester.pumpAndSettle();

      // Add saved track to queue via popup menu.
      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add to Queue'));
      await tester.pumpAndSettle();
      expect(playerBloc.state.queue, hasLength(1));

      // Rename saved track via dialog.
      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rename'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Sunrise Remix');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Sunrise Remix'), findsOneWidget);

      // Delete saved track via confirmation dialog.
      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(find.text('Delete Offline Track'), findsOneWidget);
      await tester.tap(find.widgetWithText(ElevatedButton, 'Delete'));
      await tester.pumpAndSettle();

      expect(find.text('No offline tracks saved yet'), findsOneWidget);
      expect(cubit.state.offlineTracks, isEmpty);

      if (!transferGate.isCompleted) transferGate.complete();
      await cubit.close();
      client.close();
    },
  );

  testWidgets(
    'PlayerPage opens quality picker, queues download, shows progress & downloaded state',
    (tester) async {
      final localDriver = _FakeDriver();
      final localAudioHandler = BoycottAudioHandler(driver: localDriver);
      final localPlayerBloc = PlayerBloc(
        audioHandler: localAudioHandler,
        sourceResolver: PlaybackSourceResolver(
          offlineStorage: storage,
          playbackRepository: _NoopPlaybackRepo(),
        ),
        telemetryService: PlaybackTelemetryService(
          playbackRepository: _NoopPlaybackRepo(),
        ),
      );
      addTearDown(() async {
        await localPlayerBloc.close();
        await localAudioHandler.dispose();
      });

      final gate = Completer<void>();
      final adapter = _Adapter((options, cancelFuture) async {
        final path = options.uri.path;
        if (path == '/api/downloads/resolve/') {
          return _json(<String, dynamic>{
            'permitted': true,
            'recommended_quality': '320',
            'selected_quality': '320',
            'available_qualities': <String>['96', '160', '320'],
            'container': 'm4a',
            'song': <String, dynamic>{
              'id': 'player_dl_1',
              'provider_id': 'player_dl_1',
              'title': 'Player Track',
              'artists': <Map<String, dynamic>>[
                <String, dynamic>{'id': 'a1', 'name': 'Singer'},
              ],
            },
          });
        }
        if (path == '/api/downloads/direct/player_dl_1/') {
          await gate.future;
          return ResponseBody.fromBytes(<int>[1, 2, 3, 4], 200);
        }
        return _json(<String, dynamic>{}, statusCode: 404);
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
        playerBloc: localPlayerBloc,
      );

      const normalizedTrack = NormalizedSong(
        id: 'jiosaavn:song:player_dl_1',
        provider: 'jiosaavn',
        providerId: 'player_dl_1',
        title: 'Player Track',
        artists: <SongArtistRef>[SongArtistRef(id: 'a1', name: 'Singer')],
        durationSeconds: 180,
      );
      final legacySongs = [CatalogItemHelpers.toLegacySong(normalizedTrack)];
      localPlayerBloc.add(
        SetQueueRequested(
          queue: <QueueItem>[QueueItem.fromNormalizedSong(normalizedTrack)],
          initialIndex: 0,
          autoPlay: false,
        ),
      );

      await tester.pumpWidget(
        MultiBlocProvider(
          providers: [
            BlocProvider<ActiveColor>(create: (_) => ActiveColor()),
            BlocProvider<Apptheam>(create: (_) => Apptheam()),
            BlocProvider<PlayIndex>(create: (_) => PlayIndex()),
            BlocProvider<Seeker>(create: (_) => Seeker()),
            BlocProvider<Lyrices>(create: (_) => Lyrices()),
            BlocProvider<SongDownloads>(
              create: (_) =>
                  SongDownloads(SongPipelineService(offlineStorage: storage)),
            ),
            BlocProvider<PlayerBloc>.value(value: localPlayerBloc),
            BlocProvider<DownloadsCubit>.value(value: cubit),
          ],
          child: MaterialApp(
            home: PlayerPage(songdata: legacySongs, player: audioPlayer),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpAndSettle();
      expect(localPlayerBloc.state.currentTrack, isNotNull);

      // Tap Download button -> opens quality dialog -> select 160 kbps -> confirm Download.
      final downloadBtn = find.byTooltip('Download Offline');
      await tester.ensureVisible(downloadBtn);
      await tester.tap(downloadBtn);
      await tester.pumpAndSettle();
      expect(find.text('Download Track'), findsOneWidget);
      expect(find.text('Select audio quality:'), findsOneWidget);
      expect(find.text('160 kbps (Balanced)'), findsOneWidget);

      await tester.tap(find.byType(DropdownButtonFormField<PlaybackQuality>));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('320 kbps (High Quality) • Best match'), findsWidgets);
      expect(find.text('96 kbps (Data Saver)'), findsWidgets);
      await tester.tap(find.text('160 kbps (Balanced)').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.widgetWithText(ElevatedButton, 'Download'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // Active download renders Cancel Download progress button.
      expect(find.byTooltip('Cancel Download'), findsOneWidget);

      // Finish transfer -> wait deterministically for download completion.
      gate.complete();
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 25));
        if (cubit.state.isTrackDownloaded('player_dl_1')) {
          break;
        }
      }
      expect(cubit.state.isTrackDownloaded('player_dl_1'), isTrue);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byTooltip('Saved offline (View Library)'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await cubit.close();
      client.close();
    },
  );

  testWidgets('Home Drawer opens Offline Library & Downloads screen', (
    tester,
  ) async {
    await configureDependencies(
      config: config,
      capabilities: PlatformCapabilities.forPlatform(AppTargetPlatform.linux),
      preferencesStorage: HivePreferencesStorage(Hive.box('settings')),
      audioPlayer: audioPlayer,
      songPipelineService: SongPipelineService(),
      offlineMediaStorage: storage,
    );

    await tester.pumpWidget(
      BoycottAppScope(
        songPipelineService: sl<SongPipelineService>(),
        child: MaterialApp(home: Home(player: audioPlayer)),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));

    final scaffoldState = tester.firstState<ScaffoldState>(
      find.byType(Scaffold),
    );
    scaffoldState.openDrawer();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.text('Offline Library & Downloads'), findsOneWidget);
    await tester.tap(find.text('Offline Library & Downloads'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.byType(DownloadsPage), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(DownloadsPage),
        matching: find.text('Offline Library'),
      ),
      findsOneWidget,
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets(
    'handleTrackDownloadAction prevents duplicate queue & shows feedback for already-saved tracks',
    (tester) async {
      final s1 = await storage.beginStagedAudio('dup_1');
      await storage.writeStagedAudioBytes(s1, Uint8List.fromList(<int>[1, 2]));
      await storage.commitStagedAudio(
        s1,
        metadata: const OfflineTrackMetadata(
          providerId: 'dup_1',
          title: 'Saved Song',
          container: 'm4a',
        ),
      );

      final client = buildClient(_Adapter((_, _) async => _json({})));
      final coordinator = OfflineDownloadCoordinator(
        downloadsRepository: BackendDownloadsRepository(apiClient: client),
        lyricsRepository: BackendLyricsRepository(apiClient: client),
        offlineStorage: storage,
      );
      final cubit = DownloadsCubit(
        coordinator: coordinator,
        offlineStorage: storage,
      );
      await cubit.loadOfflineLibrary();

      await tester.pumpWidget(
        wrapWithBlocs(
          Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => handleTrackDownloadAction(
                  context,
                  song: const NormalizedSong(
                    id: 'jiosaavn:song:dup_1',
                    provider: 'jiosaavn',
                    providerId: 'dup_1',
                    title: 'Saved Song',
                  ),
                  downloadsCubit: cubit,
                ),
                child: const Text('Trigger'),
              ),
            ),
          ),
          cubit,
        ),
      );

      await tester.tap(find.text('Trigger'));
      await tester.pumpAndSettle();

      expect(
        find.text('Track is already saved for offline playback.'),
        findsOneWidget,
      );

      await cubit.close();
      client.close();
    },
  );

  testWidgets(
    'DownloadsPage exposes SAF folder save, discoverable .lrc export, missing-lyrics disabled item, and cancel/success feedback',
    (tester) async {
      final exporter = _FakePublicMediaExporter();
      final androidStorage = _InMemoryOfflineMediaStorage(
        supported: true,
        nativeFilesystemGuarantees: true,
      );

      final s1 = await androidStorage.beginStagedAudio('with_lrc');
      await androidStorage.writeStagedAudioBytes(
        s1,
        Uint8List.fromList(<int>[1, 2, 3, 4]),
      );
      await androidStorage.commitStagedAudio(
        s1,
        metadata: const OfflineTrackMetadata(
          providerId: 'with_lrc',
          title: 'Lyric Track',
          artist: 'Singer A',
          container: 'm4a',
        ),
        lyrics: const OfflineLyricsPayload(
          content: '[00:01.00]Line one',
          format: OfflineLyricsFormat.lrc,
        ),
      );

      final s2 = await androidStorage.beginStagedAudio('no_lrc');
      await androidStorage.writeStagedAudioBytes(
        s2,
        Uint8List.fromList(<int>[5, 6, 7]),
      );
      await androidStorage.commitStagedAudio(
        s2,
        metadata: const OfflineTrackMetadata(
          providerId: 'no_lrc',
          title: 'Plain Track',
          artist: 'Singer B',
          container: 'mp3',
        ),
      );

      final client = buildClient(_Adapter((_, _) async => _json({})));
      final coordinator = OfflineDownloadCoordinator(
        downloadsRepository: BackendDownloadsRepository(apiClient: client),
        lyricsRepository: BackendLyricsRepository(apiClient: client),
        offlineStorage: androidStorage,
      );
      final cubit = DownloadsCubit(
        coordinator: coordinator,
        offlineStorage: androidStorage,
        publicMediaExporter: exporter,
      );
      await cubit.loadOfflineLibrary();

      await tester.pumpWidget(
        wrapWithBlocs(
          DownloadsPage(player: audioPlayer, downloadsCubit: cubit),
          cubit,
        ),
      );
      await tester.pumpAndSettle();

      // Track with .lrc displays clear badge and menu actions.
      expect(find.textContaining('Lyrics (.lrc)'), findsOneWidget);

      final lyricTile = find.widgetWithText(ListTile, 'Lyric Track');
      await tester.tap(
        find.descendant(
          of: lyricTile,
          matching: find.byType(PopupMenuButton<String>),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Export to Music/Boycott Sub (+ .lrc)'), findsOneWidget);
      expect(find.text('Save to Folder (+ .lrc)'), findsOneWidget);
      expect(find.text('Export Lyrics (.lrc)'), findsOneWidget);

      // Cancel SAF picker -> shows neutral feedback.
      exporter.cancelNext = true;
      await tester.tap(find.text('Save to Folder (+ .lrc)'));
      await tester.pumpAndSettle();
      expect(find.text('Export cancelled.'), findsOneWidget);

      // Successful SAF export -> shows audio + .lrc saved message.
      exporter.cancelNext = false;
      await tester.tap(
        find.descendant(
          of: lyricTile,
          matching: find.byType(PopupMenuButton<String>),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save to Folder (+ .lrc)'));
      await tester.pumpAndSettle();
      expect(
        find.text('Saved Lyric Track.m4a and Lyric Track.lrc to Music/Picked'),
        findsOneWidget,
      );

      // Track without .lrc shows disabled item (never creates fake lyrics).
      final plainTile = find.widgetWithText(ListTile, 'Plain Track');
      await tester.tap(
        find.descendant(
          of: plainTile,
          matching: find.byType(PopupMenuButton<String>),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Save to Folder (Choose Location)'), findsOneWidget);
      final noLrcItem = tester.widget<PopupMenuItem<String>>(
        find.widgetWithText(PopupMenuItem<String>, 'No .lrc Lyrics Available'),
      );
      expect(noLrcItem.enabled, isFalse);

      await cubit.close();
      client.close();
    },
  );
}

class _FakePublicMediaExporter implements PublicMediaExporter {
  bool cancelNext = false;

  @override
  bool get isSupported => true;

  @override
  bool get supportsCustomDestinationPicker => true;

  @override
  String get targetRelativePath => kPublicMusicExportRelativePath;

  @override
  Future<DownloadDestination?> pickDownloadFolder() async => cancelNext
      ? null
      : const DownloadDestination(
          type: DownloadDestinationType.customSaf,
          treeUri:
              'content://com.android.externalstorage.documents/tree/primary%3AMusic%2FPicked',
          displayPath: 'Music/Picked',
        );

  @override
  Future<bool> hasPersistedFolderAccess(String treeUri) async => true;

  @override
  Future<PublicMediaExportResult> exportTrackToDestination(
    OfflineTrackRecord record, {
    required DownloadDestination destination,
  }) async {
    return PublicMediaExportResult(
      providerId: record.providerId,
      audioFilename: '${record.title}.${record.container ?? 'm4a'}',
      audioRelativePath: destination.displayPath,
      audioUri: 'content://saf/audio/1',
      lyricsExported: record.lyricsFormat == OfflineLyricsFormat.lrc,
      lyricsFilename: record.lyricsFormat == OfflineLyricsFormat.lrc
          ? '${record.title}.lrc'
          : null,
      lyricsRelativePath: record.lyricsFormat == OfflineLyricsFormat.lrc
          ? destination.displayPath
          : null,
    );
  }

  @override
  Future<PublicMediaExportResult> exportTrack(OfflineTrackRecord record) async {
    return PublicMediaExportResult(
      providerId: record.providerId,
      audioFilename: '${record.title}.${record.container ?? 'm4a'}',
      audioRelativePath: kPublicMusicExportRelativePath,
      audioUri: 'content://media/external/audio/media/1',
      lyricsExported: record.lyricsFormat == OfflineLyricsFormat.lrc,
      lyricsFilename: record.lyricsFormat == OfflineLyricsFormat.lrc
          ? '${record.title}.lrc'
          : null,
    );
  }

  @override
  Future<PublicMediaExportResult> exportTrackToUserFolder(
    OfflineTrackRecord record,
  ) async {
    if (cancelNext) {
      return PublicMediaExportResult(
        providerId: record.providerId,
        audioFilename: '${record.title}.${record.container ?? 'm4a'}',
        audioRelativePath: 'selected folder',
        audioUri: '',
        cancelled: true,
      );
    }
    return PublicMediaExportResult(
      providerId: record.providerId,
      audioFilename: '${record.title}.${record.container ?? 'm4a'}',
      audioRelativePath: 'Music/Picked',
      audioUri: 'content://saf/audio/1',
      lyricsExported: record.lyricsFormat == OfflineLyricsFormat.lrc,
      lyricsFilename: record.lyricsFormat == OfflineLyricsFormat.lrc
          ? '${record.title}.lrc'
          : null,
      lyricsRelativePath: 'Music/Picked',
      lyricsUri: record.lyricsFormat == OfflineLyricsFormat.lrc
          ? 'content://saf/lyrics/1'
          : null,
    );
  }

  @override
  Future<PublicMediaExportResult> exportLyricsToUserFolder(
    OfflineTrackRecord record,
  ) async {
    if (cancelNext) {
      return PublicMediaExportResult(
        providerId: record.providerId,
        audioFilename: '',
        audioRelativePath: 'selected folder',
        audioUri: '',
        cancelled: true,
      );
    }
    return PublicMediaExportResult(
      providerId: record.providerId,
      audioFilename: '',
      audioRelativePath: 'Music/Picked',
      audioUri: '',
      lyricsExported: true,
      lyricsFilename: '${record.title}.lrc',
      lyricsRelativePath: 'Music/Picked',
      lyricsUri: 'content://saf/lyrics/1',
    );
  }
}
