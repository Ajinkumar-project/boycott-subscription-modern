import 'dart:async';
import 'dart:io';

import 'package:boycott_subscription/Downloads/song_pipeline_service.dart';
import 'package:boycott_subscription/app/app.dart';
import 'package:boycott_subscription/app/bootstrap.dart';
import 'package:boycott_subscription/app/di/injection.dart';
import 'package:boycott_subscription/core/config/app_config.dart';
import 'package:boycott_subscription/core/network/api_client.dart';
import 'package:boycott_subscription/core/network/auth_api_service.dart';
import 'package:boycott_subscription/core/network/auth_refresh_coordinator.dart';
import 'package:boycott_subscription/core/network/models/auth_models.dart';
import 'package:boycott_subscription/core/platform/platform_capabilities.dart';
import 'package:boycott_subscription/core/storage/auth_session_storage.dart';
import 'package:boycott_subscription/core/storage/offline_media_storage.dart';
import 'package:boycott_subscription/core/storage/offline_media_storage_io.dart';
import 'package:boycott_subscription/core/storage/offline_media_storage_web.dart';
import 'package:boycott_subscription/features/account/repositories/account_repository.dart';
import 'package:boycott_subscription/features/analytics/cubit/analytics_cubit.dart';
import 'package:boycott_subscription/features/analytics/repositories/analytics_repository.dart';
import 'package:boycott_subscription/features/analytics/services/analytics_cache_storage.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_cubit.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_state.dart';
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
import 'package:boycott_subscription/features/playback/bloc/player_state.dart'
    as playback;
import 'package:boycott_subscription/features/playback/cubit/smart_queue_cubit.dart';
import 'package:boycott_subscription/features/playback/models/queue_item.dart';
import 'package:boycott_subscription/features/playback/repositories/playback_repository.dart';
import 'package:boycott_subscription/features/playback/services/audio_playback_driver.dart';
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
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:just_audio/just_audio.dart';

class _BootstrapStubAuthApiService implements AuthApiService {
  _BootstrapStubAuthApiService(this.hydrateGate);

  final Completer<bool> hydrateGate;
  int hydrateCalls = 0;
  int getMeCalls = 0;

  @override
  Future<bool> hydrateSession({CancelToken? cancelToken}) {
    hydrateCalls++;
    return hydrateGate.future;
  }

  @override
  Future<UserProfile> getMe({CancelToken? cancelToken}) async {
    getMeCalls++;
    return const UserProfile(id: 7, email: 'boot@example.com');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoopAudioPlayer implements AudioPlayer {
  @override
  Future<void> dispose() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  tearDown(() async {
    await sl.reset();
  });

  group('ServiceLocator & configureDependencies', () {
    test(
      'registers core dependencies, offline storage, all 13 backend repositories, and Phase 3.5 playback/lyrics services outside widgets',
      () async {
        final config = AppConfig.validated(environmentRaw: 'development');
        final caps = PlatformCapabilities.forPlatform(
          AppTargetPlatform.android,
        );

        await configureDependencies(
          config: config,
          capabilities: caps,
          audioPlayer: _NoopAudioPlayer(),
        );

        expect(sl.isRegistered<AppConfig>(), isTrue);
        expect(sl.isRegistered<PlatformCapabilities>(), isTrue);
        expect(sl.isRegistered<AccessTokenStore>(), isTrue);
        expect(sl.isRegistered<AuthCredentialStorage>(), isTrue);
        expect(sl.isRegistered<OfflineMediaStorage>(), isTrue);
        expect(sl<OfflineMediaStorage>(), isA<NativeOfflineMediaStorage>());
        expect(sl.isRegistered<ApiClient>(), isTrue);
        expect(sl.isRegistered<AuthRefreshCoordinator>(), isTrue);
        expect(sl.isRegistered<AuthApiService>(), isTrue);
        expect(sl.isRegistered<AuthCubit>(), isTrue);
        expect(sl.isRegistered<HealthRepository>(), isTrue);
        expect(sl.isRegistered<AccountRepository>(), isTrue);
        expect(sl.isRegistered<HomeRepository>(), isTrue);
        expect(sl.isRegistered<SearchRepository>(), isTrue);
        expect(sl.isRegistered<CatalogRepository>(), isTrue);
        expect(sl.isRegistered<LyricsRepository>(), isTrue);
        expect(sl.isRegistered<PlaybackRepository>(), isTrue);
        expect(sl.isRegistered<DownloadsRepository>(), isTrue);
        expect(sl.isRegistered<LibraryRepository>(), isTrue);
        expect(sl.isRegistered<PlaylistsRepository>(), isTrue);
        expect(sl.isRegistered<HistoryRepository>(), isTrue);
        expect(sl.isRegistered<RecommendationsRepository>(), isTrue);
        expect(sl.isRegistered<AnalyticsRepository>(), isTrue);
        expect(sl.isRegistered<OfflineDownloadCoordinator>(), isTrue);
        expect(sl.isRegistered<SongPipelineService>(), isTrue);
        expect(sl.isRegistered<PlaybackQueueStorage>(), isTrue);
        expect(sl.isRegistered<PlaybackTelemetryQueueStorage>(), isTrue);
        expect(sl.isRegistered<PlaybackSourceResolver>(), isTrue);
        expect(sl.isRegistered<PlaybackTelemetryService>(), isTrue);
        expect(sl.isRegistered<LyricsCubit>(), isTrue);
        expect(sl.isRegistered<AudioPlaybackDriver>(), isTrue);
        expect(sl.isRegistered<BoycottAudioHandler>(), isTrue);
        expect(sl.isRegistered<PlayerBloc>(), isTrue);
        expect(sl.isRegistered<HomeCacheStorage>(), isTrue);
        expect(sl.isRegistered<LibraryCacheStorage>(), isTrue);
        expect(sl.isRegistered<PlaylistsCacheStorage>(), isTrue);
        expect(sl.isRegistered<HistoryCacheStorage>(), isTrue);
        expect(sl.isRegistered<RecommendationsCacheStorage>(), isTrue);
        expect(sl.isRegistered<AnalyticsCacheStorage>(), isTrue);
        expect(sl.isRegistered<HomeCubit>(), isTrue);
        expect(sl.isRegistered<SearchCubit>(), isTrue);
        expect(sl.isRegistered<LibraryCubit>(), isTrue);
        expect(sl.isRegistered<PlaylistsCubit>(), isTrue);
        expect(sl.isRegistered<HistoryCubit>(), isTrue);
        expect(sl.isRegistered<RecommendationsCubit>(), isTrue);
        expect(sl.isRegistered<SmartQueueCubit>(), isTrue);
        expect(sl.isRegistered<AnalyticsCubit>(), isTrue);
        expect(sl.isRegistered<DownloadsCubit>(), isTrue);
        expect(sl.isRegistered<SettingsCubit>(), isTrue);
        expect(sl.isRegistered<SongDetailCubit>(), isTrue);
        expect(sl.isRegistered<AlbumDetailCubit>(), isTrue);
        expect(sl.isRegistered<ArtistDetailCubit>(), isTrue);
        expect(sl.isRegistered<ProviderPlaylistDetailCubit>(), isTrue);
        final songDetail1 = sl<SongDetailCubit>();
        final songDetail2 = sl<SongDetailCubit>();
        expect(identical(songDetail1, songDetail2), isFalse);
        await songDetail1.close();
        await songDetail2.close();
        expect(
          sl<AuthCredentialStorage>().persistsClientRefreshCredentials,
          isTrue,
        );
        expect(identical(sl<AppConfig>(), config), isTrue);
        expect(identical(sl<PlatformCapabilities>(), caps), isTrue);

        final registeredAuthCubit = sl<AuthCubit>();
        final registeredLyricsCubit = sl<LyricsCubit>();
        final registeredPlayerBloc = sl<PlayerBloc>();
        final registeredHomeCubit = sl<HomeCubit>();
        final registeredSearchCubit = sl<SearchCubit>();
        final registeredLibraryCubit = sl<LibraryCubit>();
        final registeredPlaylistsCubit = sl<PlaylistsCubit>();
        final registeredHistoryCubit = sl<HistoryCubit>();
        final registeredRecommendationsCubit = sl<RecommendationsCubit>();
        final registeredSmartQueueCubit = sl<SmartQueueCubit>();
        final registeredAnalyticsCubit = sl<AnalyticsCubit>();
        final registeredDownloadsCubit = sl<DownloadsCubit>();
        final registeredSettingsCubit = sl<SettingsCubit>();
        await sl.reset();
        expect(registeredAuthCubit.isClosed, isTrue);
        expect(registeredLyricsCubit.isClosed, isTrue);
        expect(registeredPlayerBloc.isClosed, isTrue);
        expect(registeredHomeCubit.isClosed, isTrue);
        expect(registeredSearchCubit.isClosed, isTrue);
        expect(registeredLibraryCubit.isClosed, isTrue);
        expect(registeredPlaylistsCubit.isClosed, isTrue);
        expect(registeredHistoryCubit.isClosed, isTrue);
        expect(registeredRecommendationsCubit.isClosed, isTrue);
        expect(registeredSmartQueueCubit.isClosed, isTrue);
        expect(registeredAnalyticsCubit.isClosed, isTrue);
        expect(registeredDownloadsCubit.isClosed, isTrue);
        expect(registeredSettingsCubit.isClosed, isTrue);

        await configureDependencies(
          config: config,
          capabilities: PlatformCapabilities.forPlatform(AppTargetPlatform.web),
          audioPlayer: _NoopAudioPlayer(),
        );
        expect(sl<OfflineMediaStorage>(), isA<WebOfflineMediaStorage>());
        expect(sl.isRegistered<AndroidEqualizer>(), isFalse);

        // Android registers hardware AndroidEqualizer when audioPlayer is not injected.
        await configureDependencies(
          config: config,
          capabilities: PlatformCapabilities.forPlatform(
            AppTargetPlatform.android,
          ),
        );
        expect(sl.isRegistered<AndroidEqualizer>(), isTrue);
        // Clear before teardown without instantiating lazy AudioPlayer platform channels.
        await sl.reset();
      },
    );

    test('throws StateError when resolving unregistered type', () async {
      await sl.reset();
      expect(() => sl<AppConfig>(), throwsA(isA<StateError>()));
    });

    test('runs onDispose hooks during reset', () async {
      var disposed = false;
      sl.registerSingleton<String>(
        'resource',
        onDispose: (_) {
          disposed = true;
        },
      );

      expect(sl<String>(), 'resource');
      await sl.reset();

      expect(disposed, isTrue);
      expect(sl.isRegistered<String>(), isFalse);
    });

    test(
      'bootstrap triggers non-blocking startup session restoration without duplication',
      () async {
        final tempDir = Directory.systemTemp.createTempSync('boycott_boot_');
        final hydrateGate = Completer<bool>();
        final stubAuth = _BootstrapStubAuthApiService(hydrateGate);
        final noopPlayer = _NoopAudioPlayer();
        Widget? launchedApp;

        try {
          await bootstrap(
            config: AppConfig.validated(environmentRaw: 'development'),
            capabilities: PlatformCapabilities.forPlatform(
              AppTargetPlatform.web,
            ),
            authApiService: stubAuth,
            audioPlayer: noopPlayer,
            songPipelineService: SongPipelineService(),
            hiveDirectoryPath: tempDir.path,
            appRunner: (app) {
              launchedApp = app;
            },
          );

          // App renders immediately while hydration is still pending.
          expect(launchedApp, isA<BoycottAppScope>());
          expect(stubAuth.hydrateCalls, 1);
          expect(sl<AuthCubit>().state.isCheckingSession, isTrue);

          // Repeated startup call does not duplicate hydration.
          final duplicateCall = sl<AuthCubit>().restoreSessionOnStartup();
          expect(stubAuth.hydrateCalls, 1);

          hydrateGate.complete(true);
          await duplicateCall;
          await sl<DownloadsCubit>().loadOfflineLibrary();

          expect(stubAuth.hydrateCalls, 1);
          expect(stubAuth.getMeCalls, 1);
          expect(sl<AuthCubit>().state, isA<AuthAuthenticated>());
          expect(sl<AuthCubit>().state.user?.email, 'boot@example.com');
        } finally {
          await sl.reset();
          await Hive.close();
          if (tempDir.existsSync()) {
            tempDir.deleteSync(recursive: true);
          }
        }
      },
    );

    test(
      'bootstrap restores non-sensitive queue snapshot paused without auto-play',
      () async {
        final tempDir = Directory.systemTemp.createTempSync(
          'boycott_boot_queue_',
        );
        final hydrateGate = Completer<bool>();
        final stubAuth = _BootstrapStubAuthApiService(hydrateGate);
        final noopPlayer = _NoopAudioPlayer();

        try {
          Hive.init(tempDir.path);
          final storage = HivePlaybackQueueStorage();
          await storage.saveSnapshot(
            PlaybackQueueSnapshot(
              queue: <QueueItem>[
                QueueItem.fromNormalizedSong(
                  const NormalizedSong(
                    id: 'jiosaavn:song:q1',
                    provider: 'jiosaavn',
                    providerId: 'q1',
                    title: 'Restored Track',
                    durationSeconds: 180,
                  ),
                ),
              ],
              currentIndex: 0,
              position: const Duration(seconds: 35),
              repeatMode: playback.RepeatMode.all,
            ),
          );
          await Hive.close();

          await bootstrap(
            config: AppConfig.validated(environmentRaw: 'development'),
            capabilities: PlatformCapabilities.forPlatform(
              AppTargetPlatform.web,
            ),
            authApiService: stubAuth,
            audioPlayer: noopPlayer,
            songPipelineService: SongPipelineService(),
            hiveDirectoryPath: tempDir.path,
            appRunner: (_) {},
          );
          await Future<void>.delayed(const Duration(milliseconds: 20));
          hydrateGate.complete(false);
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await sl<DownloadsCubit>().loadOfflineLibrary();

          final restoredState = sl<PlayerBloc>().state;
          expect(restoredState.queue, hasLength(1));
          expect(restoredState.currentTrack?.providerId, 'q1');
          expect(restoredState.status, playback.PlaybackStatus.paused);
          expect(restoredState.position, const Duration(seconds: 35));
          expect(restoredState.repeatMode, playback.RepeatMode.all);
        } finally {
          await sl.reset();
          await Hive.close();
          if (tempDir.existsSync()) {
            tempDir.deleteSync(recursive: true);
          }
        }
      },
    );
  });
}
