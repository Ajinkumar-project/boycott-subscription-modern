import 'dart:async';

import 'package:boycott_subscription/Downloads/song_pipeline_service.dart';
import 'package:boycott_subscription/Song_Data/playingSong.dart';
import 'package:boycott_subscription/app/app.dart';
import 'package:boycott_subscription/app/di/injection.dart';
import 'package:boycott_subscription/app/platform_bootstrap.dart';
import 'package:boycott_subscription/core/config/app_config.dart';
import 'package:boycott_subscription/core/network/auth_api_service.dart';
import 'package:boycott_subscription/core/platform/platform_capabilities.dart';
import 'package:boycott_subscription/core/storage/offline_media_storage.dart';
import 'package:boycott_subscription/core/storage/offline_media_storage_web.dart';
import 'package:boycott_subscription/core/storage/preferences_storage.dart';
import 'package:boycott_subscription/features/analytics/cubit/analytics_cubit.dart';
import 'package:boycott_subscription/features/analytics/services/analytics_cache_storage.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_cubit.dart';
import 'package:boycott_subscription/features/downloads/cubit/downloads_cubit.dart';
import 'package:boycott_subscription/features/downloads/services/offline_download_service.dart';
import 'package:boycott_subscription/features/history/cubit/history_cubit.dart';
import 'package:boycott_subscription/features/history/services/history_cache_storage.dart';
import 'package:boycott_subscription/features/home/cubit/home_cubit.dart';
import 'package:boycott_subscription/features/home/services/home_cache_storage.dart';
import 'package:boycott_subscription/features/library/cubit/library_cubit.dart';
import 'package:boycott_subscription/features/library/services/library_cache_storage.dart';
import 'package:boycott_subscription/features/lyrics/cubit/lyrics_cubit.dart';
import 'package:boycott_subscription/features/playback/bloc/player_bloc.dart';
import 'package:boycott_subscription/features/playback/bloc/player_event.dart';
import 'package:boycott_subscription/features/playback/cubit/smart_queue_cubit.dart';
import 'package:boycott_subscription/features/playback/services/playback_queue_storage.dart';
import 'package:boycott_subscription/features/playback/services/playback_telemetry_service.dart';
import 'package:boycott_subscription/features/playlists/cubit/playlists_cubit.dart';
import 'package:boycott_subscription/features/playlists/services/playlists_cache_storage.dart';
import 'package:boycott_subscription/features/recommendations/cubit/recommendations_cubit.dart';
import 'package:boycott_subscription/features/recommendations/services/recommendations_cache_storage.dart';
import 'package:boycott_subscription/features/search/cubit/search_cubit.dart';
import 'package:boycott_subscription/features/settings/cubit/glass_appearance_cubit.dart';
import 'package:boycott_subscription/features/settings/cubit/settings_cubit.dart';
import 'package:flutter/widgets.dart';
import 'package:hive_flutter/adapters.dart';
import 'package:just_audio/just_audio.dart';

/// Initializes platform services, local storage boxes, configuration, and
/// dependency injection before launching the Flutter widget tree.
Future<void> bootstrap({
  AppConfig? config,
  PlatformCapabilities? capabilities,
  AuthApiService? authApiService,
  AuthCubit? authCubit,
  OfflineMediaStorage? offlineMediaStorage,
  AudioPlayer? audioPlayer,
  SongPipelineService? songPipelineService,
  String? hiveDirectoryPath,
  bool restoreSessionOnStartup = true,
  void Function(Widget app)? appRunner,
}) async {
  WidgetsFlutterBinding.ensureInitialized();

  const useSameOriginApiProxy = bool.fromEnvironment('WEB_SAME_ORIGIN_PROXY');
  final resolvedCapabilities = capabilities ?? PlatformCapabilities.current();
  final resolvedConfig =
      config ??
      ((resolvedCapabilities.isWeb && useSameOriginApiProxy)
          ? AppConfig.validated(
              environmentRaw: const String.fromEnvironment(
                'APP_ENV',
                defaultValue: 'development',
              ),
              apiBaseUrlRaw: Uri.base.origin,
            )
          : AppConfig.fromEnvironment());

  if (hiveDirectoryPath != null) {
    Hive.init(hiveDirectoryPath);
  } else {
    await Hive.initFlutter();
  }
  await Hive.openBox('favorite');
  final settingsBox = await Hive.openBox('settings');
  final playbackStateBox = await Hive.openBox(
    HivePlaybackQueueStorage.defaultBoxName,
  );
  final telemetryQueueBox = await Hive.openBox(
    HivePlaybackTelemetryQueueStorage.defaultBoxName,
  );
  final homeCacheBox = await Hive.openBox(HiveHomeCacheStorage.defaultBoxName);
  final libraryCacheBox = await Hive.openBox(
    HiveLibraryCacheStorage.defaultBoxName,
  );
  final playlistsCacheBox = await Hive.openBox(
    HivePlaylistsCacheStorage.defaultBoxName,
  );
  final historyCacheBox = await Hive.openBox(
    HiveHistoryCacheStorage.defaultBoxName,
  );
  final recommendationsCacheBox = await Hive.openBox(
    HiveRecommendationsCacheStorage.defaultBoxName,
  );
  final analyticsCacheBox = await Hive.openBox(
    HiveAnalyticsCacheStorage.defaultBoxName,
  );
  if (resolvedCapabilities.isWeb && offlineMediaStorage == null) {
    await Hive.openBox<dynamic>(WebOfflineMediaStorage.defaultMetaBoxName);
    await Hive.openBox<dynamic>(WebOfflineMediaStorage.defaultAudioBoxName);
    await Hive.openBox<dynamic>(WebOfflineMediaStorage.defaultLyricsBoxName);
  }

  await initializeNativePlatformServices(resolvedCapabilities);

  loadFavoriteSongs();

  await configureDependencies(
    config: resolvedConfig,
    capabilities: resolvedCapabilities,
    authApiService: authApiService,
    authCubit: authCubit,
    offlineMediaStorage: offlineMediaStorage,
    preferencesStorage: HivePreferencesStorage(settingsBox),
    playbackQueueStorage: HivePlaybackQueueStorage(box: playbackStateBox),
    telemetryQueueStorage: HivePlaybackTelemetryQueueStorage(
      box: telemetryQueueBox,
    ),
    homeCacheStorage: HiveHomeCacheStorage(box: homeCacheBox),
    libraryCacheStorage: HiveLibraryCacheStorage(box: libraryCacheBox),
    playlistsCacheStorage: HivePlaylistsCacheStorage(box: playlistsCacheBox),
    historyCacheStorage: HiveHistoryCacheStorage(box: historyCacheBox),
    recommendationsCacheStorage: HiveRecommendationsCacheStorage(
      box: recommendationsCacheBox,
    ),
    analyticsCacheStorage: HiveAnalyticsCacheStorage(box: analyticsCacheBox),
    audioPlayer: audioPlayer,
    songPipelineService: songPipelineService,
  );

  final resolvedAuthCubit = sl<AuthCubit>();
  if (restoreSessionOnStartup) {
    unawaited(resolvedAuthCubit.restoreSessionOnStartup());
  }

  final resolvedPlayerBloc = sl<PlayerBloc>();
  resolvedPlayerBloc.add(const RestoreSavedQueueRequested());

  final resolvedDownloadsCubit = sl<DownloadsCubit>();
  unawaited(resolvedDownloadsCubit.loadOfflineLibrary(cleanupStaging: true));

  final resolvedSettingsCubit = sl<SettingsCubit>();
  unawaited(resolvedSettingsCubit.loadPreferences());

  final resolvedGlassAppearanceCubit = GlassAppearanceCubit(
    storage: HivePreferencesStorage(settingsBox),
  );

  final app = BoycottAppScope(
    songPipelineService: sl<SongPipelineService>(),
    authCubit: resolvedAuthCubit,
    playerBloc: resolvedPlayerBloc,
    lyricsCubit: sl<LyricsCubit>(),
    homeCubit: sl<HomeCubit>(),
    searchCubit: sl<SearchCubit>(),
    libraryCubit: sl<LibraryCubit>(),
    playlistsCubit: sl<PlaylistsCubit>(),
    historyCubit: sl<HistoryCubit>(),
    recommendationsCubit: sl<RecommendationsCubit>(),
    smartQueueCubit: sl<SmartQueueCubit>(),
    analyticsCubit: sl<AnalyticsCubit>(),
    downloadsCubit: resolvedDownloadsCubit,
    settingsCubit: resolvedSettingsCubit,
    glassAppearanceCubit: resolvedGlassAppearanceCubit,
    offlineStorage: sl<OfflineMediaStorage>(),
    downloadCoordinator: sl<OfflineDownloadCoordinator>(),
    child: MyApp(player: sl<AudioPlayer>()),
  );
  (appRunner ?? runApp)(app);
}
