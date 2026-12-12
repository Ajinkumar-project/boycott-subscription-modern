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

  await initializeNativePlatformServices(resolvedCapabilities);

  loadFavoriteSongs();

  await configureDependencies(
    config: resolvedConfig,
    capabilities: resolvedCapabilities,
    authApiService: authApiService,
    authCubit: authCubit,
    offlineMediaStorage: offlineMediaStorage,
    preferencesStorage: HivePreferencesStorage(settingsBox),
    audioPlayer: audioPlayer,
    songPipelineService: songPipelineService,
  );

  final resolvedAuthCubit = sl<AuthCubit>();
  if (restoreSessionOnStartup) {
    unawaited(resolvedAuthCubit.restoreSessionOnStartup());
  }

  final app = BoycottAppScope(
    songPipelineService: sl<SongPipelineService>(),
    authCubit: resolvedAuthCubit,
    offlineStorage: sl<OfflineMediaStorage>(),
    downloadCoordinator: sl<OfflineDownloadCoordinator>(),
    child: MyApp(player: sl<AudioPlayer>()),
  );
  (appRunner ?? runApp)(app);
}
