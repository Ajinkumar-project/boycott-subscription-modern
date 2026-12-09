import 'package:boycott_subscription/Downloads/song_pipeline_service.dart';
import 'package:boycott_subscription/Song_Data/playingSong.dart';
import 'package:boycott_subscription/app/app.dart';
import 'package:boycott_subscription/app/di/injection.dart';
import 'package:boycott_subscription/app/platform_bootstrap.dart';
import 'package:boycott_subscription/core/config/app_config.dart';
import 'package:boycott_subscription/core/platform/platform_capabilities.dart';
import 'package:boycott_subscription/core/storage/preferences_storage.dart';
import 'package:flutter/widgets.dart';
import 'package:hive_flutter/adapters.dart';
import 'package:just_audio/just_audio.dart';

/// Initializes platform services, local storage boxes, configuration, and
/// dependency injection before launching the Flutter widget tree.
Future<void> bootstrap({
  AppConfig? config,
  PlatformCapabilities? capabilities,
  AudioPlayer? audioPlayer,
  SongPipelineService? songPipelineService,
}) async {
  WidgetsFlutterBinding.ensureInitialized();

  final resolvedConfig = config ?? AppConfig.fromEnvironment();
  final resolvedCapabilities = capabilities ?? PlatformCapabilities.current();

  await Hive.initFlutter();
  await Hive.openBox('favorite');
  final settingsBox = await Hive.openBox('settings');

  await initializeNativePlatformServices(resolvedCapabilities);

  loadFavoriteSongs();

  await configureDependencies(
    config: resolvedConfig,
    capabilities: resolvedCapabilities,
    preferencesStorage: HivePreferencesStorage(settingsBox),
    audioPlayer: audioPlayer,
    songPipelineService: songPipelineService,
  );

  runApp(
    BoycottAppScope(
      songPipelineService: sl<SongPipelineService>(),
      child: MyApp(player: sl<AudioPlayer>()),
    ),
  );
}
