import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:boycott_subscription/Bloc/bloc_model.dart';
import 'package:boycott_subscription/Downloads/song_pipeline_service.dart';
import 'package:boycott_subscription/Song_Data/playingSong.dart';
import 'package:boycott_subscription/app/app.dart';
import 'package:boycott_subscription/app/di/injection.dart';
import 'package:boycott_subscription/core/config/app_config.dart';
import 'package:boycott_subscription/core/platform/platform_capabilities.dart';
import 'package:boycott_subscription/core/storage/preferences_storage.dart';
import 'package:boycott_subscription/features/analytics/cubit/analytics_cubit.dart';
import 'package:boycott_subscription/features/analytics/cubit/analytics_state.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_cubit.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_state.dart';
import 'package:boycott_subscription/features/downloads/cubit/downloads_cubit.dart';
import 'package:boycott_subscription/features/history/cubit/history_cubit.dart';
import 'package:boycott_subscription/features/history/cubit/history_state.dart';
import 'package:boycott_subscription/features/home/cubit/home_cubit.dart';
import 'package:boycott_subscription/features/home/cubit/home_state.dart';
import 'package:boycott_subscription/features/home/services/home_cache_storage.dart';
import 'package:boycott_subscription/features/library/cubit/library_cubit.dart';
import 'package:boycott_subscription/features/library/cubit/library_state.dart';
import 'package:boycott_subscription/features/lyrics/cubit/lyrics_cubit.dart';
import 'package:boycott_subscription/features/lyrics/cubit/lyrics_state.dart';
import 'package:boycott_subscription/features/playback/bloc/player_bloc.dart';
import 'package:boycott_subscription/features/playback/bloc/player_state.dart'
    as playback;
import 'package:boycott_subscription/features/playback/cubit/smart_queue_cubit.dart';
import 'package:boycott_subscription/features/playback/cubit/smart_queue_state.dart';
import 'package:boycott_subscription/features/playlists/cubit/playlists_cubit.dart';
import 'package:boycott_subscription/features/playlists/cubit/playlists_state.dart';
import 'package:boycott_subscription/features/recommendations/cubit/recommendations_cubit.dart';
import 'package:boycott_subscription/features/recommendations/cubit/recommendations_state.dart';
import 'package:boycott_subscription/features/search/cubit/search_cubit.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';

class _FakeAudioPlayer implements AudioPlayer {
  final StreamController<PlayerState> _playerStateController =
      StreamController<PlayerState>.broadcast();
  final StreamController<int?> _currentIndexController =
      StreamController<int?>.broadcast();
  final StreamController<Duration> _positionController =
      StreamController<Duration>.broadcast();
  final StreamController<Duration?> _durationController =
      StreamController<Duration?>.broadcast();
  final StreamController<bool> _playingController =
      StreamController<bool>.broadcast();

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

class _OfflineSmokeHttpOverrides extends HttpOverrides {
  static const List<int> _transparentPng = <int>[
    0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, //
    0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
    0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
    0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
    0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
    0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
    0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
    0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
    0x42, 0x60, 0x82,
  ];

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return _OfflineHttpClient(_transparentPng);
  }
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
    final bytes = isImage ? _pngBytes : utf8.encode('{}');
    return _OfflineHttpClientResponse(bytes);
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
    return Stream<List<int>>.fromIterable([_bytes]).listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late Directory tempHiveDir;
  late _FakeAudioPlayer fakePlayer;
  HttpOverrides? previousHttpOverrides;

  setUp(() async {
    previousHttpOverrides = HttpOverrides.current;
    HttpOverrides.global = _OfflineSmokeHttpOverrides();

    tempHiveDir = Directory.systemTemp.createTempSync('boycott_smoke_');
    Hive.init(tempHiveDir.path);
    await Hive.openBox('favorite');
    final settingsBox = await Hive.openBox('settings');

    fakePlayer = _FakeAudioPlayer();
    final pipeline = SongPipelineService();

    await configureDependencies(
      config: AppConfig.validated(environmentRaw: 'development'),
      capabilities: PlatformCapabilities.forPlatform(AppTargetPlatform.linux),
      preferencesStorage: HivePreferencesStorage(settingsBox),
      homeCacheStorage: InMemoryHomeCacheStorage(),
      audioPlayer: fakePlayer,
      songPipelineService: pipeline,
    );
  });

  tearDown(() async {
    nowplayingdata = [];
    favoriteSongs = [];
    await sl.reset();
    await fakePlayer.dispose();
    await Hive.close();
    if (tempHiveDir.existsSync()) {
      tempHiveDir.deleteSync(recursive: true);
    }
    HttpOverrides.global = previousHttpOverrides;
  });

  testWidgets('BoycottAppScope and MyApp render home shell cleanly', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      BoycottAppScope(
        songPipelineService: sl<SongPipelineService>(),
        child: MyApp(player: sl<AudioPlayer>()),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump();

    expect(find.byType(MaterialApp), findsOneWidget);
    expect(find.text('Music Api'), findsOneWidget);
    expect(find.text('Favorite'), findsWidgets);
    expect(find.text('Connect Your Boycott Sub Account'), findsOneWidget);
    expect(find.text('Sign In'), findsOneWidget);
    expect(find.byIcon(Icons.search), findsOneWidget);

    final materialAppContext = tester.element(find.byType(MaterialApp));
    expect(materialAppContext.read<AuthCubit>().state, isA<AuthInitial>());
    expect(
      materialAppContext.read<PlayerBloc>().state.status,
      playback.PlaybackStatus.idle,
    );
    expect(
      materialAppContext.read<LyricsCubit>().state.status,
      LyricsStatus.initial,
    );
    expect(
      materialAppContext.read<HomeCubit>().state.status,
      HomeStatus.initial,
    );
    expect(materialAppContext.read<SearchCubit>().state.query, isEmpty);
    expect(
      materialAppContext.read<LibraryCubit>().state.status,
      LibraryStatus.initial,
    );
    expect(
      materialAppContext.read<PlaylistsCubit>().state.status,
      PlaylistsStatus.initial,
    );
    expect(
      materialAppContext.read<HistoryCubit>().state.status,
      HistoryStatus.initial,
    );
    expect(
      materialAppContext.read<RecommendationsCubit>().state.status,
      RecommendationsStatus.initial,
    );
    expect(
      materialAppContext.read<SmartQueueCubit>().state.status,
      SmartQueueStatus.idle,
    );
    expect(
      materialAppContext.read<AnalyticsCubit>().state.status,
      AnalyticsStatus.initial,
    );
    expect(materialAppContext.read<DownloadsCubit>(), isNotNull);
    expect(materialAppContext.read<PlayIndex>(), isNotNull);
    expect(materialAppContext.read<SongDownloads>(), isNotNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 50));
    expect(sl<AuthCubit>().isClosed, isFalse);
  });

  for (final entry in <String, int>{
    'crimson (backend default)': 0xFFDC143C,
    'teal': 0xFF64FFDA,
    'unknown legacy color': 0xFF123456,
  }.entries) {
    testWidgets(
      'Home sidebar Drawer opens cleanly with ${entry.key} and has unique dropdown items',
      (WidgetTester tester) async {
        final settingsBox = Hive.box('settings');
        await tester.runAsync(() => settingsBox.put('color1', entry.value));

        await tester.pumpWidget(
          BoycottAppScope(
            songPipelineService: sl<SongPipelineService>(),
            child: MyApp(player: sl<AudioPlayer>()),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));

        final scaffoldState = tester.state<ScaffoldState>(
          find.byType(Scaffold).first,
        );
        scaffoldState.openDrawer();
        await tester.pump(const Duration(milliseconds: 300));

        expect(tester.takeException(), isNull);
        expect(find.text('Active Color'), findsOneWidget);

        final colorDropdown = tester.widget<DropdownButton<int>>(
          find.byType(DropdownButton<int>),
        );
        final itemValues = colorDropdown.items!
            .map((item) => item.value)
            .toList(growable: false);
        expect(itemValues.toSet().length, equals(itemValues.length));
        expect(itemValues, contains(colorDropdown.value));
        expect(
          itemValues.where((v) => v == colorDropdown.value).length,
          equals(1),
        );

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 50));
      },
    );
  }
}
