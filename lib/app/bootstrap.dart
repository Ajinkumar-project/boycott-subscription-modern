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
import 'package:boycott_subscription/core/storage/preferences_storage.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_cubit.dart';
import 'package:boycott_subscription/features/downloads/services/offline_download_service.dart';
import 'package:boycott_subscription/features/home/cubit/home_cubit.dart';
import 'package:boycott_subscription/features/home/services/home_cache_storage.dart';
import 'package:boycott_subscription/features/lyrics/cubit/lyrics_cubit.dart';
import 'package:boycott_subscription/features/playback/bloc/player_bloc.dart';
import 'package:boycott_subscription/features/playback/bloc/player_event.dart';
import 'package:boycott_subscription/features/playback/services/playback_queue_storage.dart';
import 'package:boycott_subscription/features/playback/services/playback_telemetry_service.dart';
import 'package:boycott_subscription/features/search/cubit/search_cubit.dart';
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

  final resolvedConfig = config ?? AppConfig.fromEnvironment();
  final resolvedCapabilities = capabilities ?? PlatformCapabilities.current();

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
    audioPlayer: audioPlayer,
    songPipelineService: songPipelineService,
  );

  final resolvedAuthCubit = sl<AuthCubit>();
  if (restoreSessionOnStartup) {
    unawaited(resolvedAuthCubit.restoreSessionOnStartup());
  }

  final resolvedPlayerBloc = sl<PlayerBloc>();
  resolvedPlayerBloc.add(const RestoreSavedQueueRequested());

  final app = BoycottAppScope(
    songPipelineService: sl<SongPipelineService>(),
    authCubit: resolvedAuthCubit,
    playerBloc: resolvedPlayerBloc,
    lyricsCubit: sl<LyricsCubit>(),
    homeCubit: sl<HomeCubit>(),
    searchCubit: sl<SearchCubit>(),
    offlineStorage: sl<OfflineMediaStorage>(),
    downloadCoordinator: sl<OfflineDownloadCoordinator>(),
    child: MyApp(player: sl<AudioPlayer>()),
  );
  (appRunner ?? runApp)(app);
}
