import 'dart:async';

import 'package:boycott_subscription/Downloads/song_pipeline_service.dart';
import 'package:boycott_subscription/app/platform_bootstrap.dart';
import 'package:boycott_subscription/core/config/app_config.dart';
import 'package:boycott_subscription/core/network/api_client.dart';
import 'package:boycott_subscription/core/network/auth_api_service.dart';
import 'package:boycott_subscription/core/network/auth_refresh_coordinator.dart';
import 'package:boycott_subscription/core/platform/platform_capabilities.dart';
import 'package:boycott_subscription/core/storage/auth_credential_storage_factory.dart';
import 'package:boycott_subscription/core/storage/auth_session_storage.dart';
import 'package:boycott_subscription/core/storage/offline_media_storage.dart';
import 'package:boycott_subscription/core/storage/offline_media_storage_factory.dart';
import 'package:boycott_subscription/core/storage/preferences_storage.dart';
import 'package:boycott_subscription/core/storage/public_media_exporter.dart';
import 'package:boycott_subscription/core/storage/public_media_exporter_factory.dart';
import 'package:boycott_subscription/features/account/repositories/account_repository.dart';
import 'package:boycott_subscription/features/analytics/cubit/analytics_cubit.dart';
import 'package:boycott_subscription/features/analytics/repositories/analytics_repository.dart';
import 'package:boycott_subscription/features/analytics/services/analytics_cache_storage.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_cubit.dart';
import 'package:boycott_subscription/features/catalog/cubit/album_detail_cubit.dart';
import 'package:boycott_subscription/features/catalog/cubit/artist_detail_cubit.dart';
import 'package:boycott_subscription/features/catalog/cubit/provider_playlist_detail_cubit.dart';
import 'package:boycott_subscription/features/catalog/cubit/song_detail_cubit.dart';
import 'package:boycott_subscription/features/catalog/repositories/catalog_repository.dart';
import 'package:boycott_subscription/features/downloads/cubit/downloads_cubit.dart';
import 'package:boycott_subscription/features/downloads/repositories/downloads_repository.dart';
import 'package:boycott_subscription/features/downloads/services/offline_download_service.dart';
import 'package:boycott_subscription/features/health/repositories/health_repository.dart';
import 'package:boycott_subscription/features/history/cubit/history_cubit.dart';
import 'package:boycott_subscription/features/history/repositories/history_repository.dart';
import 'package:boycott_subscription/features/history/services/history_cache_storage.dart';
import 'package:boycott_subscription/features/home/cubit/home_cubit.dart';
import 'package:boycott_subscription/features/home/repositories/home_repository.dart';
import 'package:boycott_subscription/features/home/services/home_cache_storage.dart';
import 'package:boycott_subscription/features/library/cubit/library_cubit.dart';
import 'package:boycott_subscription/features/library/repositories/library_repository.dart';
import 'package:boycott_subscription/features/library/services/library_cache_storage.dart';
import 'package:boycott_subscription/features/lyrics/cubit/lyrics_cubit.dart';
import 'package:boycott_subscription/features/lyrics/repositories/lyrics_repository.dart';
import 'package:boycott_subscription/features/playback/bloc/player_bloc.dart';
import 'package:boycott_subscription/features/playback/cubit/smart_queue_cubit.dart';
import 'package:boycott_subscription/features/playback/repositories/playback_repository.dart';
import 'package:boycott_subscription/features/playback/services/audio_playback_driver.dart';
import 'package:boycott_subscription/features/playback/services/audio_session_coordinator.dart';
import 'package:boycott_subscription/features/playback/services/boycott_audio_handler.dart';
import 'package:boycott_subscription/features/playback/services/playback_queue_storage.dart';
import 'package:boycott_subscription/features/playback/services/playback_source_resolver.dart';
import 'package:boycott_subscription/features/playback/services/playback_telemetry_service.dart';
import 'package:boycott_subscription/features/playlists/cubit/playlists_cubit.dart';
import 'package:boycott_subscription/features/playlists/repositories/playlists_repository.dart';
import 'package:boycott_subscription/features/playlists/services/playlists_cache_storage.dart';
import 'package:boycott_subscription/features/recommendations/cubit/recommendations_cubit.dart';
import 'package:boycott_subscription/features/recommendations/repositories/recommendations_repository.dart';
import 'package:boycott_subscription/features/recommendations/services/recommendations_cache_storage.dart';
import 'package:boycott_subscription/features/search/cubit/search_cubit.dart';
import 'package:boycott_subscription/features/search/repositories/search_repository.dart';
import 'package:boycott_subscription/features/settings/cubit/settings_cubit.dart';
import 'package:dio/dio.dart';
import 'package:just_audio/just_audio.dart';

/// Application-wide dependency-injection locator instance.
final ServiceLocator sl = ServiceLocator.instance;

/// Lightweight, zero-dependency typed service locator.
class ServiceLocator {
  ServiceLocator._();

  static final ServiceLocator instance = ServiceLocator._();

  final Map<Type, _Registration<dynamic>> _registrations = {};

  bool isRegistered<T extends Object>() => _registrations.containsKey(T);

  void registerSingleton<T extends Object>(
    T instance, {
    FutureOr<void> Function(T instance)? onDispose,
  }) {
    _assertNotRegistered<T>();
    _registrations[T] = _SingletonRegistration<T>(
      instance,
      onDispose: onDispose,
    );
  }

  void registerLazySingleton<T extends Object>(
    T Function() factory, {
    FutureOr<void> Function(T instance)? onDispose,
  }) {
    _assertNotRegistered<T>();
    _registrations[T] = _LazySingletonRegistration<T>(
      factory,
      onDispose: onDispose,
    );
  }

  void registerFactory<T extends Object>(T Function() factory) {
    _assertNotRegistered<T>();
    _registrations[T] = _FactoryRegistration<T>(factory);
  }

  T get<T extends Object>() {
    final registration = _registrations[T];
    if (registration == null) {
      throw StateError(
        'Dependency of type $T is not registered in ServiceLocator. '
        'Ensure configureDependencies() was called before resolving $T.',
      );
    }
    return registration.resolve() as T;
  }

  T call<T extends Object>() => get<T>();

  Future<void> reset() async {
    final values = _registrations.values.toList().reversed;
    _registrations.clear();
    for (final registration in values) {
      await registration.dispose();
    }
  }

  void _assertNotRegistered<T extends Object>() {
    if (_registrations.containsKey(T)) {
      throw StateError('Dependency of type $T is already registered.');
    }
  }
}

sealed class _Registration<T extends Object> {
  T resolve();
  FutureOr<void> dispose() {}
}

final class _SingletonRegistration<T extends Object> extends _Registration<T> {
  _SingletonRegistration(this._instance, {this.onDispose});

  final T _instance;
  final FutureOr<void> Function(T instance)? onDispose;

  @override
  T resolve() => _instance;

  @override
  FutureOr<void> dispose() => onDispose?.call(_instance);
}

final class _LazySingletonRegistration<T extends Object>
    extends _Registration<T> {
  _LazySingletonRegistration(this._factory, {this.onDispose});

  final T Function() _factory;
  final FutureOr<void> Function(T instance)? onDispose;
  T? _instance;

  @override
  T resolve() => _instance ??= _factory();

  @override
  FutureOr<void> dispose() {
    final instance = _instance;
    _instance = null;
    if (instance != null) {
      return onDispose?.call(instance);
    }
    return null;
  }
}

final class _FactoryRegistration<T extends Object> extends _Registration<T> {
  _FactoryRegistration(this._factory);

  final T Function() _factory;

  @override
  T resolve() => _factory();
}

/// Registers all core foundation dependencies, networking services, storage
/// strategies, backend repositories, playback engine, discovery/search/catalog
/// state managers, and runtime services outside widgets.
Future<void> configureDependencies({
  required AppConfig config,
  PlatformCapabilities? capabilities,
  AccessTokenStore? accessTokenStore,
  AuthCredentialStorage? authCredentialStorage,
  HttpClientAdapter? httpClientAdapter,
  ApiClient? apiClient,
  AuthApiService? authApiService,
  AuthCubit? authCubit,
  PreferencesStorage? preferencesStorage,
  OfflineMediaStorage? offlineMediaStorage,
  PublicMediaExporter? publicMediaExporter,
  PlaybackQueueStorage? playbackQueueStorage,
  PlaybackTelemetryQueueStorage? telemetryQueueStorage,
  HomeCacheStorage? homeCacheStorage,
  LibraryCacheStorage? libraryCacheStorage,
  PlaylistsCacheStorage? playlistsCacheStorage,
  HistoryCacheStorage? historyCacheStorage,
  RecommendationsCacheStorage? recommendationsCacheStorage,
  AnalyticsCacheStorage? analyticsCacheStorage,
  HealthRepository? healthRepository,
  AccountRepository? accountRepository,
  HomeRepository? homeRepository,
  SearchRepository? searchRepository,
  CatalogRepository? catalogRepository,
  LyricsRepository? lyricsRepository,
  PlaybackRepository? playbackRepository,
  DownloadsRepository? downloadsRepository,
  LibraryRepository? libraryRepository,
  PlaylistsRepository? playlistsRepository,
  HistoryRepository? historyRepository,
  RecommendationsRepository? recommendationsRepository,
  AnalyticsRepository? analyticsRepository,
  OfflineDownloadCoordinator? offlineDownloadCoordinator,
  PlaybackSourceResolver? playbackSourceResolver,
  PlaybackTelemetryService? playbackTelemetryService,
  AudioPlayer? audioPlayer,
  AudioPlaybackDriver? audioPlaybackDriver,
  BoycottAudioHandler? audioHandler,
  AudioSessionCoordinator? audioSessionCoordinator,
  LyricsCubit? lyricsCubit,
  PlayerBloc? playerBloc,
  HomeCubit? homeCubit,
  SearchCubit? searchCubit,
  LibraryCubit? libraryCubit,
  PlaylistsCubit? playlistsCubit,
  HistoryCubit? historyCubit,
  RecommendationsCubit? recommendationsCubit,
  SmartQueueCubit? smartQueueCubit,
  AnalyticsCubit? analyticsCubit,
  DownloadsCubit? downloadsCubit,
  SettingsCubit? settingsCubit,
  SongPipelineService? songPipelineService,
}) async {
  await sl.reset();

  final resolvedCapabilities = capabilities ?? PlatformCapabilities.current();
  final resolvedAccessTokenStore =
      accessTokenStore ?? InMemoryAccessTokenStore();
  final resolvedCredentialStorage =
      authCredentialStorage ??
      createAuthCredentialStorage(resolvedCapabilities);
  final resolvedOfflineStorage =
      offlineMediaStorage ?? createOfflineMediaStorage(resolvedCapabilities);
  final resolvedPublicMediaExporter =
      publicMediaExporter ??
      createPlatformPublicMediaExporter(
        offlineStorage: resolvedOfflineStorage,
        capabilities: resolvedCapabilities,
      );
  final resolvedQueueStorage =
      playbackQueueStorage ?? HivePlaybackQueueStorage();
  final resolvedTelemetryQueueStorage =
      telemetryQueueStorage ?? HivePlaybackTelemetryQueueStorage();
  final resolvedHomeCacheStorage = homeCacheStorage ?? HiveHomeCacheStorage();
  final resolvedLibraryCacheStorage =
      libraryCacheStorage ?? HiveLibraryCacheStorage();
  final resolvedPlaylistsCacheStorage =
      playlistsCacheStorage ?? HivePlaylistsCacheStorage();
  final resolvedHistoryCacheStorage =
      historyCacheStorage ?? HiveHistoryCacheStorage();
  final resolvedRecommendationsCacheStorage =
      recommendationsCacheStorage ?? HiveRecommendationsCacheStorage();
  final resolvedAnalyticsCacheStorage =
      analyticsCacheStorage ?? HiveAnalyticsCacheStorage();

  sl.registerSingleton<AppConfig>(config);
  sl.registerSingleton<PlatformCapabilities>(resolvedCapabilities);
  sl.registerSingleton<AccessTokenStore>(resolvedAccessTokenStore);
  sl.registerSingleton<AuthCredentialStorage>(resolvedCredentialStorage);
  sl.registerSingleton<OfflineMediaStorage>(resolvedOfflineStorage);
  sl.registerSingleton<PublicMediaExporter>(resolvedPublicMediaExporter);
  sl.registerSingleton<PlaybackQueueStorage>(resolvedQueueStorage);
  sl.registerSingleton<PlaybackTelemetryQueueStorage>(
    resolvedTelemetryQueueStorage,
  );
  sl.registerSingleton<HomeCacheStorage>(resolvedHomeCacheStorage);
  sl.registerSingleton<LibraryCacheStorage>(resolvedLibraryCacheStorage);
  sl.registerSingleton<PlaylistsCacheStorage>(resolvedPlaylistsCacheStorage);
  sl.registerSingleton<HistoryCacheStorage>(resolvedHistoryCacheStorage);
  sl.registerSingleton<RecommendationsCacheStorage>(
    resolvedRecommendationsCacheStorage,
  );
  sl.registerSingleton<AnalyticsCacheStorage>(resolvedAnalyticsCacheStorage);

  final resolvedApiClient =
      apiClient ??
      ApiClient(
        config: config,
        capabilities: resolvedCapabilities,
        accessTokenStore: resolvedAccessTokenStore,
        credentialStorage: resolvedCredentialStorage,
        httpClientAdapter: httpClientAdapter,
      );
  sl.registerSingleton<ApiClient>(
    resolvedApiClient,
    onDispose: (client) => client.close(),
  );
  sl.registerSingleton<AuthRefreshCoordinator>(
    resolvedApiClient.refreshCoordinator,
  );
  final resolvedAuthApiService =
      authApiService ?? AuthApiService(apiClient: resolvedApiClient);
  sl.registerSingleton<AuthApiService>(resolvedAuthApiService);

  final resolvedAccountRepository =
      accountRepository ??
      BackendAccountRepository(
        apiClient: resolvedApiClient,
        authApiService: resolvedAuthApiService,
      );
  sl.registerSingleton<AccountRepository>(resolvedAccountRepository);

  sl.registerSingleton<AuthCubit>(
    authCubit ??
        AuthCubit(
          authApiService: resolvedAuthApiService,
          clearLocalSession:
              resolvedApiClient.refreshCoordinator.clearLocalSession,
          deleteAccountHandler: resolvedAccountRepository.deleteAccount,
        ),
    onDispose: (cubit) => cubit.close(),
  );

  // Module repositories sharing the single ApiClient and AuthApiService.
  sl.registerSingleton<HealthRepository>(
    healthRepository ?? BackendHealthRepository(apiClient: resolvedApiClient),
  );
  sl.registerSingleton<HomeRepository>(
    homeRepository ?? BackendHomeRepository(apiClient: resolvedApiClient),
  );
  sl.registerSingleton<SearchRepository>(
    searchRepository ?? BackendSearchRepository(apiClient: resolvedApiClient),
  );
  sl.registerSingleton<CatalogRepository>(
    catalogRepository ?? BackendCatalogRepository(apiClient: resolvedApiClient),
  );
  final resolvedLyricsRepository =
      lyricsRepository ?? BackendLyricsRepository(apiClient: resolvedApiClient);
  sl.registerSingleton<LyricsRepository>(resolvedLyricsRepository);
  final resolvedPlaybackRepository =
      playbackRepository ??
      BackendPlaybackRepository(apiClient: resolvedApiClient);
  sl.registerSingleton<PlaybackRepository>(resolvedPlaybackRepository);
  final resolvedDownloadsRepository =
      downloadsRepository ??
      BackendDownloadsRepository(apiClient: resolvedApiClient);
  sl.registerSingleton<DownloadsRepository>(resolvedDownloadsRepository);
  sl.registerSingleton<LibraryRepository>(
    libraryRepository ?? BackendLibraryRepository(apiClient: resolvedApiClient),
  );
  sl.registerSingleton<PlaylistsRepository>(
    playlistsRepository ??
        BackendPlaylistsRepository(apiClient: resolvedApiClient),
  );
  sl.registerSingleton<HistoryRepository>(
    historyRepository ?? BackendHistoryRepository(apiClient: resolvedApiClient),
  );
  sl.registerSingleton<RecommendationsRepository>(
    recommendationsRepository ??
        BackendRecommendationsRepository(apiClient: resolvedApiClient),
  );
  sl.registerSingleton<AnalyticsRepository>(
    analyticsRepository ??
        BackendAnalyticsRepository(apiClient: resolvedApiClient),
  );

  sl.registerSingleton<OfflineDownloadCoordinator>(
    offlineDownloadCoordinator ??
        OfflineDownloadCoordinator(
          downloadsRepository: resolvedDownloadsRepository,
          lyricsRepository: resolvedLyricsRepository,
          offlineStorage: resolvedOfflineStorage,
        ),
  );

  final resolvedSourceResolver =
      playbackSourceResolver ??
      PlaybackSourceResolver(
        offlineStorage: resolvedOfflineStorage,
        playbackRepository: resolvedPlaybackRepository,
      );
  sl.registerSingleton<PlaybackSourceResolver>(resolvedSourceResolver);

  final resolvedTelemetryService =
      playbackTelemetryService ??
      PlaybackTelemetryService(
        playbackRepository: resolvedPlaybackRepository,
        queueStorage: resolvedTelemetryQueueStorage,
      );
  sl.registerSingleton<PlaybackTelemetryService>(resolvedTelemetryService);

  final resolvedLyricsCubit =
      lyricsCubit ??
      LyricsCubit(
        lyricsRepository: resolvedLyricsRepository,
        offlineStorage: resolvedOfflineStorage,
      );
  sl.registerSingleton<LyricsCubit>(
    resolvedLyricsCubit,
    onDispose: (cubit) => cubit.close(),
  );

  if (preferencesStorage != null) {
    sl.registerSingleton<PreferencesStorage>(preferencesStorage);
  }

  AndroidEqualizer? resolvedAndroidEqualizer;
  if (audioPlayer != null) {
    sl.registerSingleton<AudioPlayer>(audioPlayer);
  } else if (resolvedCapabilities.supportsHardwareEqualizer) {
    resolvedAndroidEqualizer = AndroidEqualizer();
    sl.registerSingleton<AndroidEqualizer>(resolvedAndroidEqualizer);
    sl.registerLazySingleton<AudioPlayer>(
      () => AudioPlayer(
        handleInterruptions: !resolvedCapabilities.supportsAudioSession,
        audioPipeline: AudioPipeline(
          androidAudioEffects: <AndroidAudioEffect>[resolvedAndroidEqualizer!],
        ),
      ),
      onDispose: (player) => player.dispose(),
    );
  } else {
    sl.registerLazySingleton<AudioPlayer>(
      () => AudioPlayer(
        handleInterruptions: !resolvedCapabilities.supportsAudioSession,
      ),
      onDispose: (player) => player.dispose(),
    );
  }

  if (audioPlaybackDriver != null) {
    sl.registerSingleton<AudioPlaybackDriver>(
      audioPlaybackDriver,
      onDispose: (driver) => driver.dispose(),
    );
  } else {
    sl.registerLazySingleton<AudioPlaybackDriver>(
      () => JustAudioPlaybackDriver(
        player: sl<AudioPlayer>(),
        androidEqualizer: resolvedAndroidEqualizer,
      ),
      onDispose: (driver) => driver.dispose(),
    );
  }

  if (audioHandler != null) {
    sl.registerSingleton<BoycottAudioHandler>(
      audioHandler,
      onDispose: (handler) => handler.dispose(),
    );
  } else {
    sl.registerLazySingleton<BoycottAudioHandler>(
      () => BoycottAudioHandler(driver: sl<AudioPlaybackDriver>()),
      onDispose: (handler) => handler.dispose(),
    );
  }

  if (audioSessionCoordinator != null) {
    sl.registerSingleton<AudioSessionCoordinator>(
      audioSessionCoordinator,
      onDispose: (coordinator) => coordinator.dispose(),
    );
  } else if (resolvedCapabilities.supportsAudioSession) {
    sl.registerLazySingleton<AudioSessionCoordinator>(
      () => AudioSessionCoordinator(capabilities: resolvedCapabilities),
      onDispose: (coordinator) => coordinator.dispose(),
    );
  }

  if (playerBloc != null) {
    sl.registerSingleton<PlayerBloc>(
      playerBloc,
      onDispose: (bloc) => bloc.close(),
    );
  } else {
    sl.registerLazySingleton<PlayerBloc>(
      () => PlayerBloc(
        audioHandler: sl<BoycottAudioHandler>(),
        sourceResolver: sl<PlaybackSourceResolver>(),
        telemetryService: sl<PlaybackTelemetryService>(),
        queueStorage: sl<PlaybackQueueStorage>(),
        lyricsCubit: sl<LyricsCubit>(),
        mediaBridge: activeMediaBridge,
        audioSessionCoordinator: sl.isRegistered<AudioSessionCoordinator>()
            ? sl<AudioSessionCoordinator>()
            : null,
      ),
      onDispose: (bloc) => bloc.close(),
    );
  }

  if (homeCubit != null) {
    sl.registerSingleton<HomeCubit>(
      homeCubit,
      onDispose: (cubit) => cubit.close(),
    );
  } else {
    sl.registerLazySingleton<HomeCubit>(
      () => HomeCubit(
        homeRepository: sl<HomeRepository>(),
        cacheStorage: sl<HomeCacheStorage>(),
        authCubit: sl<AuthCubit>(),
        playerBloc: sl<PlayerBloc>(),
      ),
      onDispose: (cubit) => cubit.close(),
    );
  }

  if (searchCubit != null) {
    sl.registerSingleton<SearchCubit>(
      searchCubit,
      onDispose: (cubit) => cubit.close(),
    );
  } else {
    sl.registerLazySingleton<SearchCubit>(
      () => SearchCubit(
        searchRepository: sl<SearchRepository>(),
        accountRepository: sl<AccountRepository>(),
        preferencesStorage: sl.isRegistered<PreferencesStorage>()
            ? sl<PreferencesStorage>()
            : null,
        authCubit: sl<AuthCubit>(),
        playerBloc: sl<PlayerBloc>(),
      ),
      onDispose: (cubit) => cubit.close(),
    );
  }

  sl.registerFactory<SongDetailCubit>(
    () => SongDetailCubit(
      catalogRepository: sl<CatalogRepository>(),
      libraryRepository: sl<LibraryRepository>(),
      authCubit: sl<AuthCubit>(),
      playerBloc: sl<PlayerBloc>(),
    ),
  );
  sl.registerFactory<AlbumDetailCubit>(
    () => AlbumDetailCubit(
      catalogRepository: sl<CatalogRepository>(),
      libraryRepository: sl<LibraryRepository>(),
      authCubit: sl<AuthCubit>(),
      playerBloc: sl<PlayerBloc>(),
    ),
  );
  sl.registerFactory<ArtistDetailCubit>(
    () => ArtistDetailCubit(
      catalogRepository: sl<CatalogRepository>(),
      libraryRepository: sl<LibraryRepository>(),
      authCubit: sl<AuthCubit>(),
      playerBloc: sl<PlayerBloc>(),
    ),
  );
  sl.registerFactory<ProviderPlaylistDetailCubit>(
    () => ProviderPlaylistDetailCubit(
      catalogRepository: sl<CatalogRepository>(),
      libraryRepository: sl<LibraryRepository>(),
      authCubit: sl<AuthCubit>(),
      playerBloc: sl<PlayerBloc>(),
    ),
  );

  if (libraryCubit != null) {
    sl.registerSingleton<LibraryCubit>(
      libraryCubit,
      onDispose: (cubit) => cubit.close(),
    );
  } else {
    sl.registerLazySingleton<LibraryCubit>(
      () => LibraryCubit(
        libraryRepository: sl<LibraryRepository>(),
        cacheStorage: sl<LibraryCacheStorage>(),
        authCubit: sl<AuthCubit>(),
        playerBloc: sl<PlayerBloc>(),
      ),
      onDispose: (cubit) => cubit.close(),
    );
  }

  if (playlistsCubit != null) {
    sl.registerSingleton<PlaylistsCubit>(
      playlistsCubit,
      onDispose: (cubit) => cubit.close(),
    );
  } else {
    sl.registerLazySingleton<PlaylistsCubit>(
      () => PlaylistsCubit(
        playlistsRepository: sl<PlaylistsRepository>(),
        cacheStorage: sl<PlaylistsCacheStorage>(),
        authCubit: sl<AuthCubit>(),
        playerBloc: sl<PlayerBloc>(),
      ),
      onDispose: (cubit) => cubit.close(),
    );
  }

  if (historyCubit != null) {
    sl.registerSingleton<HistoryCubit>(
      historyCubit,
      onDispose: (cubit) => cubit.close(),
    );
  } else {
    sl.registerLazySingleton<HistoryCubit>(
      () => HistoryCubit(
        historyRepository: sl<HistoryRepository>(),
        accountRepository: sl<AccountRepository>(),
        cacheStorage: sl<HistoryCacheStorage>(),
        authCubit: sl<AuthCubit>(),
        playerBloc: sl<PlayerBloc>(),
        telemetryService: sl<PlaybackTelemetryService>(),
      ),
      onDispose: (cubit) => cubit.close(),
    );
  }

  if (recommendationsCubit != null) {
    sl.registerSingleton<RecommendationsCubit>(
      recommendationsCubit,
      onDispose: (cubit) => cubit.close(),
    );
  } else {
    sl.registerLazySingleton<RecommendationsCubit>(
      () => RecommendationsCubit(
        recommendationsRepository: sl<RecommendationsRepository>(),
        cacheStorage: sl<RecommendationsCacheStorage>(),
        authCubit: sl<AuthCubit>(),
        playerBloc: sl<PlayerBloc>(),
      ),
      onDispose: (cubit) => cubit.close(),
    );
  }

  if (smartQueueCubit != null) {
    sl.registerSingleton<SmartQueueCubit>(
      smartQueueCubit,
      onDispose: (cubit) => cubit.close(),
    );
  } else {
    sl.registerLazySingleton<SmartQueueCubit>(
      () => SmartQueueCubit(
        recommendationsRepository: sl<RecommendationsRepository>(),
        playerBloc: sl<PlayerBloc>(),
        accountRepository: sl<AccountRepository>(),
        recommendationsCubit: sl<RecommendationsCubit>(),
        authCubit: sl<AuthCubit>(),
      ),
      onDispose: (cubit) => cubit.close(),
    );
  }

  if (analyticsCubit != null) {
    sl.registerSingleton<AnalyticsCubit>(
      analyticsCubit,
      onDispose: (cubit) => cubit.close(),
    );
  } else {
    sl.registerLazySingleton<AnalyticsCubit>(
      () => AnalyticsCubit(
        analyticsRepository: sl<AnalyticsRepository>(),
        cacheStorage: sl<AnalyticsCacheStorage>(),
        authCubit: sl<AuthCubit>(),
      ),
      onDispose: (cubit) => cubit.close(),
    );
  }

  if (downloadsCubit != null) {
    sl.registerSingleton<DownloadsCubit>(
      downloadsCubit,
      onDispose: (cubit) => cubit.close(),
    );
  } else {
    sl.registerLazySingleton<DownloadsCubit>(
      () => DownloadsCubit(
        coordinator: sl<OfflineDownloadCoordinator>(),
        offlineStorage: sl<OfflineMediaStorage>(),
        accountRepository: sl<AccountRepository>(),
        authCubit: sl<AuthCubit>(),
        playerBloc: sl<PlayerBloc>(),
        publicMediaExporter: sl<PublicMediaExporter>(),
        preferencesStorage: sl.isRegistered<PreferencesStorage>()
            ? sl<PreferencesStorage>()
            : preferencesStorage,
      ),
      onDispose: (cubit) => cubit.close(),
    );
  }

  if (settingsCubit != null) {
    sl.registerSingleton<SettingsCubit>(
      settingsCubit,
      onDispose: (cubit) => cubit.close(),
    );
  } else {
    sl.registerLazySingleton<SettingsCubit>(
      () => SettingsCubit(
        accountRepository: sl<AccountRepository>(),
        preferencesStorage: sl.isRegistered<PreferencesStorage>()
            ? sl<PreferencesStorage>()
            : preferencesStorage,
        authCubit: sl<AuthCubit>(),
        playerBloc: sl<PlayerBloc>(),
        telemetryService: sl<PlaybackTelemetryService>(),
        historyCubit: sl<HistoryCubit>(),
        homeCubit: sl<HomeCubit>(),
        searchCubit: sl<SearchCubit>(),
        capabilities: sl<PlatformCapabilities>(),
      ),
      onDispose: (cubit) => cubit.close(),
    );
  }

  if (songPipelineService != null) {
    sl.registerSingleton<SongPipelineService>(songPipelineService);
  } else {
    sl.registerLazySingleton<SongPipelineService>(
      () => SongPipelineService(offlineStorage: resolvedOfflineStorage),
    );
  }
}
