import 'dart:async';

import 'package:boycott_subscription/Bloc/bloc_model.dart';
import 'package:boycott_subscription/Downloads/song_pipeline_service.dart';
import 'package:boycott_subscription/Ui/home.dart';
import 'package:boycott_subscription/app/di/injection.dart';
import 'package:boycott_subscription/core/storage/offline_media_storage.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_cubit.dart';
import 'package:boycott_subscription/features/downloads/services/offline_download_service.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';

/// Shared background color retained for backwards compatibility with legacy UI files.
const Color bgcolor = Colors.black;

/// Root Bloc scope preserving all existing application Cubits and exposing
/// [AuthCubit] state across the widget tree.
class BoycottAppScope extends StatelessWidget {
  const BoycottAppScope({
    super.key,
    required this.songPipelineService,
    this.authCubit,
    this.offlineStorage,
    this.downloadCoordinator,
    required this.child,
  });

  final SongPipelineService songPipelineService;
  final AuthCubit? authCubit;
  final OfflineMediaStorage? offlineStorage;
  final OfflineDownloadCoordinator? downloadCoordinator;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final resolvedAuthCubit =
        authCubit ?? (sl.isRegistered<AuthCubit>() ? sl<AuthCubit>() : null);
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
/// Resolves its [AudioPlayer] once in [initState] rather than inside [build]
/// and disposes its player-state subscription in [dispose].
class MyApp extends StatefulWidget {
  const MyApp({super.key, this.player});

  final AudioPlayer? player;

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  late final AudioPlayer _player;
  late final bool _ownsPlayer;
  StreamSubscription<PlayerState>? _playerSub;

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

    context.read<PlayIndex>().current(_player);
    _playerSub = _player.playerStateStream.listen((playerState) {
      if (!mounted) {
        return;
      }
      if (playerState.processingState == ProcessingState.completed) {
        _player.seekToNext();
        context.read<Lyrices>().empty();
      }
    });
  }

  @override
  void dispose() {
    _playerSub?.cancel();
    if (_ownsPlayer) {
      _player.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<Apptheam, bool>(
      builder: (context, isdark) {
        return MaterialApp(
          home: Home(player: _player),
          darkTheme: ThemeData(
            brightness: Brightness.dark,
            scaffoldBackgroundColor: isdark ? bgcolor : Colors.white,
          ),
          themeMode: isdark ? ThemeMode.dark : ThemeMode.light,
        );
      },
    );
  }
}
