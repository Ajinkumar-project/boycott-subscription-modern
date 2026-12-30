import 'dart:async';

import 'package:boycott_subscription/Bloc/bloc_model.dart';
import 'package:boycott_subscription/Downloads/song_pipeline_service.dart';
import 'package:boycott_subscription/Ui/glass_surface.dart';
import 'package:boycott_subscription/Ui/home.dart';
import 'package:boycott_subscription/app/di/injection.dart';
import 'package:boycott_subscription/core/storage/offline_media_storage.dart';
import 'package:boycott_subscription/features/analytics/cubit/analytics_cubit.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_cubit.dart';
import 'package:boycott_subscription/features/downloads/cubit/downloads_cubit.dart';
import 'package:boycott_subscription/features/downloads/services/offline_download_service.dart';
import 'package:boycott_subscription/features/history/cubit/history_cubit.dart';
import 'package:boycott_subscription/features/home/cubit/home_cubit.dart';
import 'package:boycott_subscription/features/library/cubit/library_cubit.dart';
import 'package:boycott_subscription/features/lyrics/cubit/lyrics_cubit.dart';
import 'package:boycott_subscription/features/lyrics/cubit/lyrics_state.dart';
import 'package:boycott_subscription/features/playback/bloc/player_bloc.dart';
import 'package:boycott_subscription/features/playback/bloc/player_state.dart'
    as playback;
import 'package:boycott_subscription/features/playback/cubit/smart_queue_cubit.dart';
import 'package:boycott_subscription/features/playlists/cubit/playlists_cubit.dart';
import 'package:boycott_subscription/features/recommendations/cubit/recommendations_cubit.dart';
import 'package:boycott_subscription/features/search/cubit/search_cubit.dart';
import 'package:boycott_subscription/features/settings/cubit/glass_appearance_cubit.dart';
import 'package:boycott_subscription/features/settings/cubit/settings_cubit.dart';
import 'package:boycott_subscription/features/settings/cubit/settings_state.dart';
import 'package:boycott_subscription/features/settings/models/accent_color_mapper.dart';
import 'package:boycott_subscription/features/settings/models/glass_appearance.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';

/// Shared background color retained for backwards compatibility with legacy UI files.
const Color bgcolor = Colors.black;

/// Root Bloc scope preserving existing application Cubits and exposing
/// [AuthCubit], [PlayerBloc], [LyricsCubit], [HomeCubit], and [SearchCubit]
/// across the widget tree.
class BoycottAppScope extends StatelessWidget {
  const BoycottAppScope({
    super.key,
    required this.songPipelineService,
    this.authCubit,
    this.playerBloc,
    this.lyricsCubit,
    this.homeCubit,
    this.searchCubit,
    this.libraryCubit,
    this.playlistsCubit,
    this.historyCubit,
    this.recommendationsCubit,
    this.smartQueueCubit,
    this.analyticsCubit,
    this.downloadsCubit,
    this.settingsCubit,
    this.glassAppearanceCubit,
    this.offlineStorage,
    this.downloadCoordinator,
    required this.child,
  });

  final SongPipelineService songPipelineService;
  final AuthCubit? authCubit;
  final PlayerBloc? playerBloc;
  final LyricsCubit? lyricsCubit;
  final HomeCubit? homeCubit;
  final SearchCubit? searchCubit;
  final LibraryCubit? libraryCubit;
  final PlaylistsCubit? playlistsCubit;
  final HistoryCubit? historyCubit;
  final RecommendationsCubit? recommendationsCubit;
  final SmartQueueCubit? smartQueueCubit;
  final AnalyticsCubit? analyticsCubit;
  final DownloadsCubit? downloadsCubit;
  final SettingsCubit? settingsCubit;
  final GlassAppearanceCubit? glassAppearanceCubit;
  final OfflineMediaStorage? offlineStorage;
  final OfflineDownloadCoordinator? downloadCoordinator;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final resolvedAuthCubit =
        authCubit ?? (sl.isRegistered<AuthCubit>() ? sl<AuthCubit>() : null);
    final resolvedPlayerBloc =
        playerBloc ?? (sl.isRegistered<PlayerBloc>() ? sl<PlayerBloc>() : null);
    final resolvedLyricsCubit =
        lyricsCubit ??
        (sl.isRegistered<LyricsCubit>() ? sl<LyricsCubit>() : null);
    final resolvedHomeCubit =
        homeCubit ?? (sl.isRegistered<HomeCubit>() ? sl<HomeCubit>() : null);
    final resolvedSearchCubit =
        searchCubit ??
        (sl.isRegistered<SearchCubit>() ? sl<SearchCubit>() : null);
    final resolvedLibraryCubit =
        libraryCubit ??
        (sl.isRegistered<LibraryCubit>() ? sl<LibraryCubit>() : null);
    final resolvedPlaylistsCubit =
        playlistsCubit ??
        (sl.isRegistered<PlaylistsCubit>() ? sl<PlaylistsCubit>() : null);
    final resolvedHistoryCubit =
        historyCubit ??
        (sl.isRegistered<HistoryCubit>() ? sl<HistoryCubit>() : null);
    final resolvedRecommendationsCubit =
        recommendationsCubit ??
        (sl.isRegistered<RecommendationsCubit>()
            ? sl<RecommendationsCubit>()
            : null);
    final resolvedSmartQueueCubit =
        smartQueueCubit ??
        (sl.isRegistered<SmartQueueCubit>() ? sl<SmartQueueCubit>() : null);
    final resolvedAnalyticsCubit =
        analyticsCubit ??
        (sl.isRegistered<AnalyticsCubit>() ? sl<AnalyticsCubit>() : null);
    final resolvedDownloadsCubit =
        downloadsCubit ??
        (sl.isRegistered<DownloadsCubit>() ? sl<DownloadsCubit>() : null);
    final resolvedSettingsCubit =
        settingsCubit ??
        (sl.isRegistered<SettingsCubit>() ? sl<SettingsCubit>() : null);
    final resolvedOfflineStorage =
        offlineStorage ??
        (sl.isRegistered<OfflineMediaStorage>()
            ? sl<OfflineMediaStorage>()
            : null);
    final resolvedCoordinator =
        downloadCoordinator ??
        (sl.isRegistered<OfflineDownloadCoordinator>()
            ? sl<OfflineDownloadCoordinator>()
            : null);

    return MultiBlocProvider(
      providers: [
        if (resolvedAuthCubit != null)
          BlocProvider<AuthCubit>.value(value: resolvedAuthCubit),
        if (resolvedPlayerBloc != null)
          BlocProvider<PlayerBloc>.value(value: resolvedPlayerBloc),
        if (resolvedLyricsCubit != null)
          BlocProvider<LyricsCubit>.value(value: resolvedLyricsCubit),
        if (resolvedHomeCubit != null)
          BlocProvider<HomeCubit>.value(value: resolvedHomeCubit),
        if (resolvedSearchCubit != null)
          BlocProvider<SearchCubit>.value(value: resolvedSearchCubit),
        if (resolvedLibraryCubit != null)
          BlocProvider<LibraryCubit>.value(value: resolvedLibraryCubit),
        if (resolvedPlaylistsCubit != null)
          BlocProvider<PlaylistsCubit>.value(value: resolvedPlaylistsCubit),
        if (resolvedHistoryCubit != null)
          BlocProvider<HistoryCubit>.value(value: resolvedHistoryCubit),
        if (resolvedRecommendationsCubit != null)
          BlocProvider<RecommendationsCubit>.value(
            value: resolvedRecommendationsCubit,
          ),
        if (resolvedSmartQueueCubit != null)
          BlocProvider<SmartQueueCubit>.value(value: resolvedSmartQueueCubit),
        if (resolvedAnalyticsCubit != null)
          BlocProvider<AnalyticsCubit>.value(value: resolvedAnalyticsCubit),
        if (resolvedDownloadsCubit != null)
          BlocProvider<DownloadsCubit>.value(value: resolvedDownloadsCubit),
        if (resolvedSettingsCubit != null)
          BlocProvider<SettingsCubit>.value(value: resolvedSettingsCubit),
        if (glassAppearanceCubit != null)
          BlocProvider<GlassAppearanceCubit>.value(value: glassAppearanceCubit!)
        else
          BlocProvider<GlassAppearanceCubit>(
            create: (BuildContext context) => GlassAppearanceCubit(),
          ),
        BlocProvider<PlayIndex>(create: (BuildContext context) => PlayIndex()),
        BlocProvider<ActiveColor>(
          create: (BuildContext context) => ActiveColor(),
        ),
        BlocProvider<Apptheam>(create: (BuildContext context) => Apptheam()),
        BlocProvider<Isplaying>(create: (BuildContext context) => Isplaying()),
        BlocProvider<Continueplaying>(
          create: (BuildContext context) => Continueplaying(),
        ),
        BlocProvider<Position>(create: (BuildContext context) => Position()),
        BlocProvider<SongDuration>(
          create: (BuildContext context) => SongDuration(),
        ),
        BlocProvider<Seeker>(create: (BuildContext context) => Seeker()),
        BlocProvider<Lyrices>(create: (BuildContext context) => Lyrices()),
        BlocProvider<SongDownloads>(
          create: (BuildContext context) => SongDownloads(
            songPipelineService,
            offlineStorage: resolvedOfflineStorage,
            downloadCoordinator: resolvedCoordinator,
          ),
        ),
      ],
      child: child,
    );
  }
}

/// Root Material application widget.
///
/// Resolves its single [AudioPlayer] once in [initState] rather than inside
/// [build] and keeps legacy playback Cubits synchronized with [PlayerBloc] and
/// [LyricsCubit] without duplicate stream listeners.
class MyApp extends StatefulWidget {
  const MyApp({super.key, this.player});

  final AudioPlayer? player;

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  late final AudioPlayer _player;
  late final bool _ownsPlayer;
  StreamSubscription<PlayerState>? _legacyPlayerSub;
  StreamSubscription<playback.PlayerState>? _playerBlocSub;
  StreamSubscription<LyricsState>? _lyricsCubitSub;
  StreamSubscription<SettingsState>? _settingsCubitSub;

  @override
  void initState() {
    super.initState();
    if (widget.player != null) {
      _player = widget.player!;
      _ownsPlayer = false;
    } else if (sl.isRegistered<AudioPlayer>()) {
      _player = sl<AudioPlayer>();
      _ownsPlayer = false;
    } else {
      _player = AudioPlayer();
      _ownsPlayer = true;
    }

    PlayerBloc? playerBloc;
    LyricsCubit? lyricsCubit;
    try {
      playerBloc = context.read<PlayerBloc>();
    } catch (_) {}
    try {
      lyricsCubit = context.read<LyricsCubit>();
    } catch (_) {}

    if (playerBloc != null) {
      _syncLegacyCubitsFromPlayerState(playerBloc.state);
      _playerBlocSub = playerBloc.stream.listen((state) {
        if (mounted) {
          _syncLegacyCubitsFromPlayerState(state);
        }
      });
    } else {
      context.read<PlayIndex>().current(_player);
      _legacyPlayerSub = _player.playerStateStream.listen((playerState) {
        if (!mounted) {
          return;
        }
        if (playerState.processingState == ProcessingState.completed) {
          _player.seekToNext();
          context.read<Lyrices>().empty();
        }
      });
    }

    if (lyricsCubit != null) {
      context.read<Lyrices>().syncFromState(lyricsCubit.state);
      _lyricsCubitSub = lyricsCubit.stream.listen((lyricsState) {
        if (mounted) {
          context.read<Lyrices>().syncFromState(lyricsState);
        }
      });
    }

    SettingsCubit? settingsCubit;
    try {
      settingsCubit = context.read<SettingsCubit>();
    } catch (_) {}

    if (settingsCubit != null) {
      _syncLegacyAppearanceFromSettings(settingsCubit.state);
      _settingsCubitSub = settingsCubit.stream.listen((settingsState) {
        if (mounted) {
          _syncLegacyAppearanceFromSettings(settingsState);
        }
      });
    }
  }

  void _syncLegacyAppearanceFromSettings(SettingsState state) {
    if (state.status != SettingsStatus.loaded && !state.isSaving) {
      return;
    }

    final apptheam = context.read<Apptheam>();
    final themePref = state.preferences.theme;
    if (themePref != null) {
      final targetDark = switch (themePref.wireValue) {
        'dark' => true,
        'light' => false,
        _ =>
          WidgetsBinding.instance.platformDispatcher.platformBrightness ==
              Brightness.dark,
      };
      if (apptheam.state != targetDark) {
        apptheam.darkmode(targetDark);
      }
    }

    final accentName = state.preferences.settingsData?.accentColor;
    if (accentName != null) {
      final activeColor = context.read<ActiveColor>();
      final targetArgb = AccentColorMapper.toArgb(accentName);
      if (activeColor.state != targetArgb) {
        activeColor.activeColor(targetArgb);
      }
    }
  }

  void _syncLegacyCubitsFromPlayerState(playback.PlayerState state) {
    final playIndexCubit = context.read<PlayIndex>();
    final nextIdx = state.currentIndex ?? -1;
    if (playIndexCubit.state != nextIdx) {
      playIndexCubit.playindex(nextIdx);
    }

    final isPlayingCubit = context.read<Isplaying>();
    final showMiniPlayer =
        state.hasTrack && state.status != playback.PlaybackStatus.idle;
    if (isPlayingCubit.state != showMiniPlayer) {
      isPlayingCubit.isplaying(showMiniPlayer);
    }

    final positionCubit = context.read<Position>();
    if (positionCubit.state != state.position) {
      positionCubit.syncValue(state.position);
    }

    final durationCubit = context.read<SongDuration>();
    if (durationCubit.state != state.duration) {
      durationCubit.syncValue(state.duration);
    }
  }

  @override
  void dispose() {
    _legacyPlayerSub?.cancel();
    _playerBlocSub?.cancel();
    _lyricsCubitSub?.cancel();
    _settingsCubitSub?.cancel();
    if (_ownsPlayer) {
      _player.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<Apptheam, bool>(
      builder: (context, isdark) {
        return BlocBuilder<ActiveColor, int>(
          builder: (context, activeColorValue) {
            final accentColor = Color(activeColorValue);
            return BlocBuilder<GlassAppearanceCubit, GlassAppearance>(
              builder: (context, appearance) {
                return MaterialApp(
                  title: 'Boycott Sub',
                  home: Home(player: _player),
                  theme: GlassTheme.build(
                    brightness: Brightness.light,
                    accentColor: accentColor,
                    appearance: appearance,
                  ),
                  darkTheme: GlassTheme.build(
                    brightness: Brightness.dark,
                    accentColor: accentColor,
                    appearance: appearance,
                  ),
                  themeMode: isdark ? ThemeMode.dark : ThemeMode.light,
                );
              },
            );
          },
        );
      },
    );
  }
}
