import 'dart:io';

import 'package:boycott_subscription/Bloc/bloc_model.dart';
import 'package:boycott_subscription/Lyrics/full_lyrics.dart';
import 'package:boycott_subscription/Lyrics/id&lrc_convertor.dart';
import 'package:boycott_subscription/Ui/account_page.dart';
import 'package:boycott_subscription/Ui/analytics_page.dart';
import 'package:boycott_subscription/Ui/auth_form_helpers.dart';
import 'package:boycott_subscription/Ui/catalog_detail_pages.dart';
import 'package:boycott_subscription/Ui/download_quality_dialog.dart';
import 'package:boycott_subscription/Ui/home.dart';
import 'package:boycott_subscription/Ui/login_page.dart';
import 'package:boycott_subscription/Ui/lyric_page.dart';
import 'package:boycott_subscription/Ui/recommendations_page.dart';
import 'package:boycott_subscription/Ui/register_page.dart';
import 'package:boycott_subscription/Ui/settings_page.dart';
import 'package:boycott_subscription/Ui/smart_queue_sheet.dart';
import 'package:boycott_subscription/Ui/song_list.dart';
import 'package:boycott_subscription/Ui/support_report_page.dart';
import 'package:boycott_subscription/app/app.dart';
import 'package:boycott_subscription/core/network/models/auth_models.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/core/platform/platform_capabilities.dart';
import 'package:boycott_subscription/features/account/models/user_preferences.dart';
import 'package:boycott_subscription/features/analytics/cubit/analytics_cubit.dart';
import 'package:boycott_subscription/features/analytics/cubit/analytics_state.dart';
import 'package:boycott_subscription/features/analytics/models/analytics_models.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_cubit.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_state.dart';
import 'package:boycott_subscription/features/catalog/cubit/artist_detail_cubit.dart';
import 'package:boycott_subscription/features/catalog/cubit/artist_detail_state.dart';
import 'package:boycott_subscription/features/catalog/cubit/catalog_detail_status.dart';
import 'package:boycott_subscription/features/downloads/cubit/downloads_cubit.dart';
import 'package:boycott_subscription/features/downloads/cubit/downloads_state.dart';
import 'package:boycott_subscription/features/downloads/models/download_models.dart';
import 'package:boycott_subscription/features/playback/bloc/player_bloc.dart';
import 'package:boycott_subscription/features/playback/bloc/player_event.dart';
import 'package:boycott_subscription/features/playback/bloc/player_state.dart'
    as playback;
import 'package:boycott_subscription/features/playback/cubit/smart_queue_cubit.dart';
import 'package:boycott_subscription/features/playback/cubit/smart_queue_state.dart';
import 'package:boycott_subscription/features/playback/models/queue_item.dart';
import 'package:boycott_subscription/features/recommendations/cubit/recommendations_cubit.dart';
import 'package:boycott_subscription/features/recommendations/cubit/recommendations_state.dart';
import 'package:boycott_subscription/features/recommendations/models/recommendation_models.dart';
import 'package:boycott_subscription/features/settings/cubit/settings_cubit.dart';
import 'package:boycott_subscription/features/settings/cubit/settings_state.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:just_audio/just_audio.dart' hide PlayerEvent;
import 'package:material_ui/material_ui.dart';

class _FakeAudioPlayer extends Fake implements AudioPlayer {
  @override
  bool get playing => false;
  @override
  Future<void> dispose() async {}
}

class _FakeAuthCubit extends Cubit<AuthState> implements AuthCubit {
  _FakeAuthCubit(super.initialState);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSettingsCubit extends Cubit<SettingsState> implements SettingsCubit {
  _FakeSettingsCubit(super.initialState);

  @override
  void resetSupportReportStatus() {}

  @override
  Future<void> updatePreferences(UpdatePreferencesRequest request) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakePlayerBloc extends Cubit<playback.PlayerState>
    implements PlayerBloc {
  _FakePlayerBloc(super.initialState);

  @override
  void add(PlayerEvent event) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSmartQueueCubit extends Cubit<SmartQueueState>
    implements SmartQueueCubit {
  _FakeSmartQueueCubit(super.initialState);

  @override
  Future<void> setSmartQueueEnabled(bool enabled) async {}

  @override
  Future<void> setDiscoveryBalance(int balance) async {}

  @override
  Future<int> generateForCurrentTrack({int limit = 10}) async => 0;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAnalyticsCubit extends Cubit<AnalyticsState>
    implements AnalyticsCubit {
  _FakeAnalyticsCubit(super.initialState);

  @override
  Future<void> loadSummary({bool forceRefresh = false}) async {}

  @override
  Future<void> refresh() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeArtistDetailCubit extends Cubit<ArtistDetailState>
    implements ArtistDetailCubit {
  _FakeArtistDetailCubit(super.initialState);

  @override
  Future<void> loadArtist(
    String artistId, {
    bool forceRefresh = false,
    bool loadSongs = true,
  }) async {}

  @override
  Future<void> refresh() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeRecommendationsCubit extends Cubit<RecommendationsState>
    implements RecommendationsCubit {
  _FakeRecommendationsCubit(super.initialState);

  @override
  Future<void> loadFeed({bool forceRefresh = false, String? language}) async {}

  @override
  Future<void> loadMixes({bool forceRefresh = false}) async {}

  @override
  Future<void> loadSimilarTracks(
    String providerSongId, {
    SimilarTracksQuery? query,
    bool forceRefresh = false,
  }) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeDownloadsCubit extends Cubit<DownloadsState>
    implements DownloadsCubit {
  _FakeDownloadsCubit(super.initialState);

  @override
  Future<void> validateDownloadDestination() async {}

  @override
  Future<DownloadResolveResponse> resolveDownloadOptions(
    String idOrProviderId, {
    PlaybackQuality? quality,
  }) async {
    return const DownloadResolveResponse(
      permitted: true,
      availableQualities: <String>['160kbps', '320kbps'],
      recommendedQuality: '320kbps',
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

NormalizedSong _song(String id, String title, String artist) {
  return NormalizedSong(
    id: 'jiosaavn:song:$id',
    provider: 'jiosaavn',
    providerId: id,
    title: title,
    artists: <SongArtistRef>[SongArtistRef(id: 'art-$id', name: artist)],
    durationSeconds: 185,
  );
}

class _TestActiveColor extends Cubit<int> implements ActiveColor {
  _TestActiveColor(super.initialState);

  @override
  Box get box => Hive.box('settings');

  @override
  void activeColor(int color) {
    if (!isClosed) emit(color);
  }
}

class _TestApptheam extends Cubit<bool> implements Apptheam {
  _TestApptheam(super.initialState);

  @override
  Box get box => Hive.box('settings');

  @override
  void darkmode(bool value) {
    if (!isClosed) emit(value);
  }
}

Widget _wrap({
  required Widget child,
  Size viewport = const Size(320, 640),
  double textScale = 1.0,
  bool isDark = false,
  int activeColor = 0xFF673AB7,
}) {
  return MultiBlocProvider(
    providers: [
      BlocProvider<ActiveColor>(create: (_) => _TestActiveColor(activeColor)),
      BlocProvider<Apptheam>(create: (_) => _TestApptheam(isDark)),
      BlocProvider<PlayIndex>(create: (_) => PlayIndex()),
      BlocProvider<Isplaying>(create: (_) => Isplaying()),
      BlocProvider<Position>(create: (_) => Position()),
      BlocProvider<SongDuration>(create: (_) => SongDuration()),
      BlocProvider<Lyrices>(create: (_) => Lyrices()),
    ],
    child: MaterialApp(
      theme: isDark ? ThemeData.dark() : ThemeData.light(),
      home: MediaQuery(
        data: MediaQueryData(
          size: viewport,
          textScaler: TextScaler.linear(textScale),
        ),
        child: child,
      ),
    ),
  );
}

void main() {
  late Directory tempHiveDir;

  setUpAll(() async {
    tempHiveDir = await Directory.systemTemp.createTemp('stage_4c_hive_');
    Hive.init(tempHiveDir.path);
    await Hive.openBox('favorite');
    await Hive.openBox('settings');
  });

  tearDownAll(() async {
    for (final name in const <String>['favorite', 'settings']) {
      if (Hive.isBoxOpen(name)) {
        await Hive.box(name).close();
      }
    }
    if (await tempHiveDir.exists()) {
      await tempHiveDir.delete(recursive: true);
    }
  });

  Future<void> setViewport(WidgetTester tester, Size size) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
  }

  testWidgets(
    'SmartQueueSheet exposes close/switch/slider semantics, contextual queue tooltips, and renders without overflow at 320x640 (1.3x)',
    (tester) async {
      await setViewport(tester, const Size(320, 640));
      final semanticsHandle = tester.ensureSemantics();
      try {
        final track1 = QueueItem.fromNormalizedSong(
          _song('q1', 'Very Long First Song Title For Testing', 'Artist One'),
        );
        final track2 = QueueItem.fromNormalizedSong(
          _song('q2', 'Second Track', 'Artist Two'),
        );
        final playerBloc = _FakePlayerBloc(
          playback.PlayerState(
            queue: <QueueItem>[track1, track2],
            originalQueue: <QueueItem>[track1, track2],
            currentIndex: 0,
          ),
        );
        final smartQueueCubit = _FakeSmartQueueCubit(
          SmartQueueState(smartQueueEnabled: true, discoveryBalance: 50),
        );

        await tester.pumpWidget(
          _wrap(
            viewport: const Size(320, 640),
            textScale: 1.3,
            child: Scaffold(
              body: SmartQueueSheet(
                player: _FakeAudioPlayer(),
                playerBloc: playerBloc,
                smartQueueCubit: smartQueueCubit,
              ),
            ),
          ),
        );
        await tester.pump();

        expect(tester.takeException(), isNull);
        expect(find.byTooltip('Close'), findsOneWidget);
        expect(
          find.byTooltip(
            'Remove Very Long First Song Title For Testing from queue',
          ),
          findsOneWidget,
        );
        expect(find.byTooltip('Move Second Track up'), findsOneWidget);
        expect(find.bySemanticsLabel('Smart Queue'), findsWidgets);
        expect(find.bySemanticsLabel('Discovery balance'), findsOneWidget);

        final slider = tester.widget<Slider>(find.byType(Slider));
        expect(slider.semanticFormatterCallback?.call(50), '50%');

        await playerBloc.close();
        await smartQueueCubit.close();
      } finally {
        semanticsHandle.dispose();
      }
    },
  );

  testWidgets(
    'SettingsPage wraps capability badges at 320x640 (1.3x), exposes swatch semantics, and constrains content width on desktop',
    (tester) async {
      final settingsCubit = _FakeSettingsCubit(
        const SettingsState(
          status: SettingsStatus.loaded,
          preferences: UserPreferences(
            theme: ThemePreference.dark,
            settingsData: SettingsData(
              accentColor: 'pink',
              discoveryBalance: 50,
              defaultVolume: 0.7,
            ),
          ),
        ),
      );

      await setViewport(tester, const Size(320, 640));
      final semanticsHandle = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          _wrap(
            viewport: const Size(320, 640),
            textScale: 1.3,
            isDark: true,
            child: SettingsPage(
              settingsCubit: settingsCubit,
              capabilities: PlatformCapabilities.forPlatform(
                AppTargetPlatform.web,
              ),
            ),
          ),
        );
        await tester.pump();

        expect(tester.takeException(), isNull);
        expect(find.bySemanticsLabel('Accent color pink'), findsOneWidget);

        await setViewport(tester, const Size(1280, 800));
        await tester.pumpWidget(
          _wrap(
            viewport: const Size(1280, 800),
            isDark: true,
            child: SettingsPage(
              settingsCubit: settingsCubit,
              capabilities: PlatformCapabilities.forPlatform(
                AppTargetPlatform.web,
              ),
            ),
          ),
        );
        await tester.pump();

        expect(tester.takeException(), isNull);
        final listView = tester.widget<ListView>(find.byType(ListView));
        final padding = listView.padding! as EdgeInsets;
        final contentWidth = 1280 - padding.horizontal;
        expect(contentWidth, closeTo(760, 1));

        await settingsCubit.close();
      } finally {
        semanticsHandle.dispose();
      }
    },
  );

  testWidgets(
    'AnalyticsPage stacks Favorites and Saved Albums below 360px and keeps side-by-side layout on tablet, with empty-state bottom clearance',
    (tester) async {
      const summary = AnalyticsSummary(
        qualifiedPlays: 120,
        listeningMinutes: 360,
        favoritesCount: 25,
        savedAlbumsCount: 8,
        followedArtistsCount: 14,
      );
      final analyticsCubit = _FakeAnalyticsCubit(
        const AnalyticsState(status: AnalyticsStatus.loaded, summary: summary),
      );

      await setViewport(tester, const Size(320, 640));
      await tester.pumpWidget(
        _wrap(
          viewport: const Size(320, 640),
          textScale: 1.3,
          child: AnalyticsPage(
            player: _FakeAudioPlayer(),
            analyticsCubit: analyticsCubit,
          ),
        ),
      );
      await tester.pump();

      expect(tester.takeException(), isNull);
      final favTopNarrow = tester.getTopLeft(find.text('Favorites')).dy;
      final albumsTopNarrow = tester.getTopLeft(find.text('Saved Albums')).dy;
      expect(albumsTopNarrow, greaterThan(favTopNarrow));

      await setViewport(tester, const Size(768, 1024));
      await tester.pumpWidget(
        _wrap(
          viewport: const Size(768, 1024),
          child: AnalyticsPage(
            player: _FakeAudioPlayer(),
            analyticsCubit: analyticsCubit,
          ),
        ),
      );
      await tester.pump();

      expect(tester.takeException(), isNull);
      final favTopWide = tester.getTopLeft(find.text('Favorites')).dy;
      final albumsTopWide = tester.getTopLeft(find.text('Saved Albums')).dy;
      expect(albumsTopWide, closeTo(favTopWide, 1));

      final emptyCubit = _FakeAnalyticsCubit(
        const AnalyticsState(status: AnalyticsStatus.empty),
      );
      await tester.pumpWidget(
        _wrap(
          viewport: const Size(320, 640),
          child: AnalyticsPage(
            player: _FakeAudioPlayer(),
            analyticsCubit: emptyCubit,
          ),
        ),
      );
      await tester.pump();
      final emptyList = tester.widget<ListView>(find.byType(ListView));
      expect(
        (emptyList.padding! as EdgeInsets).bottom,
        greaterThanOrEqualTo(96),
      );

      await analyticsCubit.close();
      await emptyCubit.close();
    },
  );

  testWidgets(
    'SupportReportPage exposes Back tooltip, wraps long reference ID and buttons at 320x640 (1.3x), and constrains desktop form width',
    (tester) async {
      final successCubit = _FakeSettingsCubit(
        const SettingsState(
          supportStatus: SupportSubmissionStatus.success,
          supportReferenceId: 'BS-VERY-LONG-REFERENCE-ID-2026-999999',
        ),
      );

      await setViewport(tester, const Size(320, 640));
      await tester.pumpWidget(
        _wrap(
          viewport: const Size(320, 640),
          textScale: 1.3,
          child: SupportReportPage(settingsCubit: successCubit),
        ),
      );
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.byTooltip('Back'), findsOneWidget);
      expect(find.byTooltip('Copy Reference ID'), findsOneWidget);

      final formCubit = _FakeSettingsCubit(const SettingsState());
      await setViewport(tester, const Size(1280, 800));
      await tester.pumpWidget(
        _wrap(
          viewport: const Size(1280, 800),
          child: SupportReportPage(settingsCubit: formCubit),
        ),
      );
      await tester.pump();

      expect(tester.takeException(), isNull);
      final formSize = tester.getSize(find.byType(Form));
      expect(formSize.width, lessThanOrEqualTo(720));

      await successCubit.close();
      await formCubit.close();
    },
  );

  testWidgets(
    'AccountPage exposes Back tooltip, constrains signed-in desktop width, and renders at 320x640 (1.3x)',
    (tester) async {
      final authCubit = _FakeAuthCubit(
        const AuthAuthenticated(
          user: UserProfile(
            id: 1,
            email: 'listener@example.com',
            displayName: 'Test Listener',
          ),
        ),
      );

      await setViewport(tester, const Size(1280, 800));
      await tester.pumpWidget(
        _wrap(
          viewport: const Size(1280, 800),
          child: AccountPage(authCubit: authCubit),
        ),
      );
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.byTooltip('Back'), findsOneWidget);
      final constrained = find.ancestor(
        of: find.text('Test Listener'),
        matching: find.byWidgetPredicate(
          (w) => w is ConstrainedBox && w.constraints.maxWidth == 720,
        ),
      );
      expect(constrained, findsOneWidget);

      await setViewport(tester, const Size(320, 640));
      await tester.pumpWidget(
        _wrap(
          viewport: const Size(320, 640),
          textScale: 1.3,
          child: AccountPage(authCubit: authCubit),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);

      await authCubit.close();
    },
  );

  testWidgets(
    'ArtistDetailPage exposes Top Albums semantics and track menu tooltip without overflow at 320x640 (1.3x)',
    (tester) async {
      await setViewport(tester, const Size(320, 640));
      final semanticsHandle = tester.ensureSemantics();
      try {
        final track = _song('a1', 'Epic Symphony Track', 'Composer');
        final cubit = _FakeArtistDetailCubit(
          ArtistDetailState(
            status: CatalogDetailStatus.loaded,
            artistId: 'artist-1',
            artist: NormalizedArtist(
              id: 'artist-1',
              name: 'A Very Long Artist Display Name Here',
              topAlbums: const <NormalizedAlbum>[
                NormalizedAlbum(
                  id: 'alb-1',
                  title: 'Two Line Album Title Example',
                ),
              ],
              topSongs: <NormalizedSong>[track],
            ),
            songs: <NormalizedSong>[track],
          ),
        );

        await tester.pumpWidget(
          _wrap(
            viewport: const Size(320, 640),
            textScale: 1.3,
            child: ArtistDetailPage(
              artistId: 'artist-1',
              player: _FakeAudioPlayer(),
              initialName: 'A Very Long Artist Display Name Here',
              artistDetailCubit: cubit,
            ),
          ),
        );
        await tester.pump();

        expect(tester.takeException(), isNull);
        expect(
          find.bySemanticsLabel('Open album Two Line Album Title Example'),
          findsOneWidget,
        );
        expect(
          find.byTooltip('More options for Epic Symphony Track'),
          findsOneWidget,
        );

        await cubit.close();
      } finally {
        semanticsHandle.dispose();
      }
    },
  );

  testWidgets(
    'RecommendationsPage renders Curated Mixes and track actions without overflow at 320x640 (1.3x)',
    (tester) async {
      await setViewport(tester, const Size(320, 640));
      final track = _song('r1', 'Recommended Melody', 'Indie Band');
      final recCubit = _FakeRecommendationsCubit(
        RecommendationsState(
          status: RecommendationsStatus.loaded,
          mixes: <CuratedMix>[
            CuratedMix(
              id: 'mix-1',
              title: 'Late Night Chill Mix For Focus',
              subtitle: 'Relaxed instrumental beats and ambient sounds',
              songs: <NormalizedSong>[track],
            ),
          ],
          tracks: <RecommendedTrack>[
            RecommendedTrack(song: track, reason: 'Because you played similar'),
          ],
        ),
      );

      await tester.pumpWidget(
        _wrap(
          viewport: const Size(320, 640),
          textScale: 1.3,
          child: RecommendationsPage(
            player: _FakeAudioPlayer(),
            recommendationsCubit: recCubit,
          ),
        ),
      );
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(
        find.byTooltip('More options for Recommended Melody'),
        findsOneWidget,
      );

      await recCubit.close();
    },
  );

  testWidgets(
    'Fulllyx header scales cleanly at 320x640 (1.3x) and LyricPage respects dark mode background',
    (tester) async {
      await setViewport(tester, const Size(320, 640));
      await tester.pumpWidget(
        _wrap(
          viewport: const Size(320, 640),
          textScale: 1.3,
          isDark: true,
          child: LyricPage(
            color: Colors.purpleAccent,
            player: _FakeAudioPlayer(),
          ),
        ),
      );
      await tester.pump();

      expect(tester.takeException(), isNull);
      final scaffolds = tester.widgetList<Scaffold>(find.byType(Scaffold));
      expect(scaffolds.first.backgroundColor, bgcolor);

      await tester.pumpWidget(
        _wrap(
          viewport: const Size(320, 640),
          textScale: 1.3,
          isDark: true,
          child: Fulllyx(
            lyrics: const <LyricLine>[],
            position: Duration.zero,
            activeColor: Colors.purpleAccent,
            player: _FakeAudioPlayer(),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'LoginPage, RegisterPage, and AuthErrorBanner provide Back/password tooltips and liveRegion semantics',
    (tester) async {
      final authCubit = _FakeAuthCubit(const AuthUnauthenticated());
      final semanticsHandle = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          _wrap(
            viewport: const Size(320, 640),
            child: LoginPage(authCubit: authCubit),
          ),
        );
        await tester.pump();
        expect(find.byTooltip('Back'), findsOneWidget);
        expect(find.byTooltip('Show password'), findsOneWidget);
        await tester.tap(find.byTooltip('Show password'));
        await tester.pump();
        expect(find.byTooltip('Hide password'), findsOneWidget);

        await tester.pumpWidget(
          _wrap(
            viewport: const Size(320, 640),
            child: RegisterPage(authCubit: authCubit),
          ),
        );
        await tester.pump();
        expect(find.byTooltip('Back'), findsOneWidget);
        expect(find.byTooltip('Show password'), findsOneWidget);
        expect(find.byTooltip('Show confirm password'), findsOneWidget);

        await tester.pumpWidget(
          _wrap(
            child: const Scaffold(
              body: AuthErrorBanner(
                message: 'Invalid email or password',
                isDark: true,
              ),
            ),
          ),
        );
        await tester.pump();
        final liveRegion = find.ancestor(
          of: find.byKey(const ValueKey('auth_error_banner')),
          matching: find.byWidgetPredicate(
            (w) => w is Semantics && w.properties.liveRegion == true,
          ),
        );
        expect(liveRegion, findsOneWidget);

        await authCubit.close();
      } finally {
        semanticsHandle.dispose();
      }
    },
  );

  testWidgets(
    'SongListView Search results have bottom clearance behind Miniplayer and contextual menu tooltips',
    (tester) async {
      await setViewport(tester, const Size(320, 640));
      final track = _song('s1', 'Long Search Result Song Title', 'Artist Name');
      await tester.pumpWidget(
        _wrap(
          viewport: const Size(320, 640),
          textScale: 1.3,
          child: Scaffold(
            body: SongListView(
              playlistid: 'Search',
              playlistTitle: 'Search Results',
              player: _FakeAudioPlayer(),
              searchdata: const [],
              normalizedSongs: <NormalizedSong>[track],
            ),
          ),
        ),
      );
      await tester.pump();

      expect(tester.takeException(), isNull);
      final listView = tester.widget<ListView>(find.byType(ListView));
      expect(
        (listView.padding! as EdgeInsets).bottom,
        greaterThanOrEqualTo(90),
      );
      expect(
        find.byTooltip('More options for Long Search Result Song Title'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'Home renders cleanly across mobile, tablet, and desktop widths with bottom clearance and constrained CTA card',
    (tester) async {
      final semanticsHandle = tester.ensureSemantics();
      try {
        for (final size in const <Size>[
          Size(320, 640),
          Size(768, 1024),
          Size(1280, 800),
        ]) {
          await setViewport(tester, size);
          await tester.pumpWidget(
            _wrap(
              viewport: size,
              textScale: size.width == 320 ? 1.3 : 1.0,
              child: Home(player: _FakeAudioPlayer()),
            ),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 10));
          expect(tester.takeException(), isNull, reason: 'overflow at $size');
          if (size.width == 1280) {
            final cardSize = tester.getSize(
              find.byKey(const ValueKey('home_signed_out_cta_card')),
            );
            expect(cardSize.width, lessThanOrEqualTo(720));
          }
        }

        final homeList = tester.widget<ListView>(find.byType(ListView).first);
        expect(
          (homeList.padding! as EdgeInsets).bottom,
          greaterThanOrEqualTo(96),
        );
        expect(
          find.bySemanticsLabel(RegExp('Open Favorite Songs')),
          findsOneWidget,
        );
      } finally {
        semanticsHandle.dispose();
      }
    },
  );

  testWidgets(
    'DownloadQualityDialog displays Audio quality label without overflow on 320x480 (1.3x)',
    (tester) async {
      await setViewport(tester, const Size(320, 480));
      final downloadsCubit = _FakeDownloadsCubit(
        const DownloadsState(status: DownloadsLibraryStatus.loaded),
      );
      final track = _song('d1', 'Downloadable Track With Long Title', 'Artist');

      await tester.pumpWidget(
        _wrap(
          viewport: const Size(320, 480),
          textScale: 1.3,
          child: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => showDownloadQualityDialog(
                  context,
                  song: track,
                  downloadsCubit: downloadsCubit,
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Audio quality'), findsOneWidget);

      await downloadsCubit.close();
    },
  );
}
