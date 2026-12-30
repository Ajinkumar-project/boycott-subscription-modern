import 'package:boycott_subscription/Bloc/bloc_model.dart';
import 'package:boycott_subscription/Lyrics/id&lrc_convertor.dart';
import 'package:boycott_subscription/Lyrics/lyric_model.dart';
import 'package:boycott_subscription/Models/song_model.dart';
import 'package:boycott_subscription/Song_Data/playingSong.dart';
import 'package:boycott_subscription/Ui/download_quality_dialog.dart';
import 'package:boycott_subscription/Ui/downloads_page.dart';
import 'package:boycott_subscription/Ui/glass_surface.dart';
import 'package:boycott_subscription/Ui/lyric_page.dart';
import 'package:boycott_subscription/Ui/playlist_picker_dialog.dart';
import 'package:boycott_subscription/Ui/smart_queue_sheet.dart';
import 'package:boycott_subscription/app/di/injection.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_cubit.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_state.dart';
import 'package:boycott_subscription/features/downloads/cubit/downloads_cubit.dart';
import 'package:boycott_subscription/features/downloads/cubit/downloads_state.dart';
import 'package:boycott_subscription/features/library/cubit/library_cubit.dart';
import 'package:boycott_subscription/features/library/cubit/library_state.dart';
import 'package:boycott_subscription/features/lyrics/cubit/lyrics_cubit.dart';
import 'package:boycott_subscription/features/lyrics/cubit/lyrics_state.dart';
import 'package:boycott_subscription/features/playback/bloc/player_bloc.dart';
import 'package:boycott_subscription/features/playback/bloc/player_event.dart';
import 'package:boycott_subscription/features/playback/bloc/player_state.dart'
    as playback;
import 'package:boycott_subscription/features/playback/models/queue_item.dart';
import 'package:boycott_subscription/features/playlists/cubit/playlists_cubit.dart';
import 'package:boycott_subscription/features/recommendations/cubit/recommendations_cubit.dart';
import 'package:boycott_subscription/features/recommendations/models/recommendation_models.dart';
import 'package:boycott_subscription/features/settings/cubit/settings_cubit.dart';
import 'package:boycott_subscription/features/settings/cubit/settings_state.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:html_unescape/html_unescape.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';

class PlayerPage extends StatefulWidget {
  PlayerPage({super.key, required this.songdata, required this.player});
  final List<JioSaavnSong> songdata;
  final AudioPlayer player;
  final unescape = HtmlUnescape();

  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage> {
  String? _lastSyncedTrackKey;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _syncTrackDependencies();
      }
    });
  }

  T? _maybeRead<T extends Object>(BuildContext context) {
    try {
      return context.read<T>();
    } catch (_) {
      return null;
    }
  }

  String _to500(String url) {
    return url.replaceAll(RegExp(r'\d+x\d+'), '500x500');
  }

  String _formatTime(Duration d) {
    final safe = d < Duration.zero ? Duration.zero : d;
    final minutes = safe.inMinutes.remainder(60).toString().padLeft(2, '0');
    final second = safe.inSeconds.remainder(60).toString().padLeft(2, '0');
    return "$minutes:$second";
  }

  void _syncTrackDependencies({QueueItem? queueTrack, int? legacyIndex}) {
    final playerBloc = _maybeRead<PlayerBloc>(context);
    final activeQueueTrack = queueTrack ?? playerBloc?.state.currentTrack;

    if (activeQueueTrack != null) {
      final trackKey =
          '${activeQueueTrack.providerId}:${activeQueueTrack.title}';
      if (_lastSyncedTrackKey == trackKey) {
        return;
      }
      _lastSyncedTrackKey = trackKey;
      context.read<SongDownloads>().checkIfDownloaded(
        widget.unescape.convert(activeQueueTrack.title),
        providerId: activeQueueTrack.providerId,
      );
      context.read<Seeker>().isfav(activeQueueTrack.providerId);
      return;
    }

    final songs = widget.songdata.isNotEmpty ? widget.songdata : nowplayingdata;
    final idx = legacyIndex ?? context.read<PlayIndex>().state;
    if (idx < 0 || idx >= songs.length) {
      return;
    }
    final song = songs[idx];
    final trackKey = '${song.id}:${song.title}';
    if (_lastSyncedTrackKey == trackKey) {
      return;
    }
    _lastSyncedTrackKey = trackKey;
    context.read<SongDownloads>().checkIfDownloaded(
      widget.unescape.convert(song.title),
      providerId: song.id,
    );
    context.read<Seeker>().isfav(song.id);
  }

  JioSaavnSong? _resolveLegacySong(String providerId, int? index) {
    for (final song in widget.songdata) {
      if (song.id == providerId) return song;
    }
    for (final song in nowplayingdata) {
      if (song.id == providerId) return song;
    }
    if (index != null && index >= 0 && index < widget.songdata.length) {
      return widget.songdata[index];
    }
    if (index != null && index >= 0 && index < nowplayingdata.length) {
      return nowplayingdata[index];
    }
    return null;
  }

  JioSaavnSong _legacySongFromQueueItem(QueueItem item) {
    return JioSaavnSong(
      id: item.providerId,
      title: item.title,
      album: item.albumTitle ?? '',
      year: item.song.releaseYear ?? '',
      music: '',
      musicId: '',
      primaryArtists: item.artistDisplay,
      primaryArtistsId: '',
      featuredArtists: '',
      featuredArtistsId: '',
      singers: '',
      starring: '',
      image: item.artworkUrl ?? '',
      label: item.song.label ?? '',
      albumId: item.song.album?.id ?? '',
      language: item.language ?? '',
      origin: 'backend',
      playCount: '0',
      isDrm: 0,
      copyrightText: '',
      kbps320: item.song.supports320kbps ?? false,
      isDolbyContent: false,
      explicitContent: (item.song.explicit ?? false) ? 1 : 0,
      hasLyrics: item.song.hasLyrics ?? false,
      lyricsSnippet: '',
      encryptedDrmMediaUrl: '',
      encryptedMediaUrl: '',
      encryptedMediaPath: '',
      mediaPreviewUrl: '',
      permaUrl: item.song.permaUrl ?? '',
      albumUrl: '',
      duration: (item.song.durationSeconds ?? 0).toString(),
      rights: const <String, dynamic>{},
      webp: false,
      cacheState: '',
      starred: '',
      artistMap: const <String, String>{},
      releaseDate: item.song.releaseDate ?? '',
      vcode: '',
      vlink: '',
      trillerAvailable: false,
      labelUrl: '',
      labelId: '',
      decryptedMediaUrl: '',
      decryptedMediaUrl320kbps: '',
    );
  }

  NormalizedSong _normalizedSongFromLegacy(JioSaavnSong song) {
    final artists = song.primaryArtists
        .split(',')
        .map((name) => name.trim())
        .where((name) => name.isNotEmpty)
        .map((name) => SongArtistRef(id: '', name: name))
        .toList(growable: false);
    return NormalizedSong(
      id: song.id,
      provider: song.origin.isEmpty ? 'jiosaavn' : song.origin,
      providerId: song.id,
      title: widget.unescape.convert(song.title),
      artists: artists,
      album: song.album.isNotEmpty
          ? SongAlbumRef(id: song.albumId, title: song.album)
          : null,
      artworkUrl: song.image.isNotEmpty ? song.image : null,
      durationSeconds: int.tryParse(song.duration),
      language: song.language.isNotEmpty ? song.language : null,
      permaUrl: song.permaUrl.isNotEmpty ? song.permaUrl : null,
      releaseYear: song.year.isNotEmpty ? song.year : null,
      releaseDate: song.releaseDate.isNotEmpty ? song.releaseDate : null,
      hasLyrics: song.hasLyrics,
      supports320kbps: song.kbps320,
      explicit: song.explicitContent == 1,
    );
  }

  NormalizedSong? _resolveActiveNormalizedSong(BuildContext context) {
    final playerBloc = _maybeRead<PlayerBloc>(context);
    final track = playerBloc?.state.currentTrack;
    if (track != null) {
      return track.song;
    }
    final songs = widget.songdata.isNotEmpty ? widget.songdata : nowplayingdata;
    final idx = _maybeRead<PlayIndex>(context)?.state ?? -1;
    if (idx >= 0 && idx < songs.length) {
      return _normalizedSongFromLegacy(songs[idx]);
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final playerBloc = _maybeRead<PlayerBloc>(context);
    final lyricsCubit = _maybeRead<LyricsCubit>(context);
    final playlistsCubit =
        _maybeRead<PlaylistsCubit>(context) ??
        (sl.isRegistered<PlaylistsCubit>() ? sl<PlaylistsCubit>() : null);
    final authCubit =
        _maybeRead<AuthCubit>(context) ??
        (sl.isRegistered<AuthCubit>() ? sl<AuthCubit>() : null);
    final recommendationsCubit =
        _maybeRead<RecommendationsCubit>(context) ??
        (sl.isRegistered<RecommendationsCubit>()
            ? sl<RecommendationsCubit>()
            : null);

    return BlocBuilder<ActiveColor, int>(
      builder: (context, activeColor) {
        return BlocBuilder<Apptheam, bool>(
          builder: (context, isdark) {
            return Scaffold(
              backgroundColor: Colors.transparent,
              appBar: AppBar(
                backgroundColor: Colors.transparent,
                flexibleSpace: GlassAppBarBackground(isDark: isdark),
                centerTitle: true,
                title: Text(
                  "Now Playing",
                  style: TextStyle(
                    color: Color(activeColor),
                    fontWeight: FontWeight.bold,
                    fontSize: 22,
                  ),
                ),
                actions: [
                  if (playerBloc != null)
                    IconButton(
                      tooltip: 'Queue & Smart Queue',
                      onPressed: () => showSmartQueueSheet(
                        context,
                        player: widget.player,
                        playerBloc: playerBloc,
                        recommendationsCubit: recommendationsCubit,
                      ),
                      icon: Icon(Icons.queue_music, color: Color(activeColor)),
                    ),
                  if (playlistsCubit != null &&
                      authCubit?.state is AuthAuthenticated)
                    IconButton(
                      tooltip: 'Add to Playlist',
                      onPressed: () {
                        final activeSong = _resolveActiveNormalizedSong(
                          context,
                        );
                        if (activeSong != null) {
                          showAddToUserPlaylistDialog(
                            context,
                            song: activeSong,
                            playlistsCubit: playlistsCubit,
                          );
                        }
                      },
                      icon: Icon(Icons.playlist_add, color: Color(activeColor)),
                    ),
                  if (recommendationsCubit != null &&
                      authCubit?.state is AuthAuthenticated)
                    PopupMenuButton<String>(
                      tooltip: 'Track feedback options',
                      icon: Icon(Icons.more_vert, color: Color(activeColor)),
                      onSelected: (action) {
                        final activeSong = _resolveActiveNormalizedSong(
                          context,
                        );
                        if (activeSong == null) {
                          return;
                        }
                        if (action == 'more_like') {
                          recommendationsCubit.submitFeedback(
                            type: RecommendationFeedbackType.moreLike,
                            song: activeSong,
                          );
                        } else if (action == 'less_like') {
                          recommendationsCubit.submitFeedback(
                            type: RecommendationFeedbackType.lessLike,
                            song: activeSong,
                          );
                        } else if (action == 'dismiss') {
                          recommendationsCubit.submitFeedback(
                            type: RecommendationFeedbackType.dismiss,
                            song: activeSong,
                          );
                        } else if (action == 'similar') {
                          showSimilarTracksSheet(
                            context,
                            song: activeSong,
                            player: widget.player,
                            recommendationsCubit: recommendationsCubit,
                            playerBloc: playerBloc,
                          );
                        }
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(
                          value: 'similar',
                          child: Text('Find Similar Songs'),
                        ),
                        PopupMenuItem(
                          value: 'more_like',
                          child: Text('More like this'),
                        ),
                        PopupMenuItem(
                          value: 'less_like',
                          child: Text('Less like this'),
                        ),
                        PopupMenuItem(
                          value: 'dismiss',
                          child: Text('Dismiss recommendation'),
                        ),
                      ],
                    ),
                ],
              ),
              body: playerBloc != null
                  ? BlocConsumer<PlayerBloc, playback.PlayerState>(
                      listenWhen: (previous, current) =>
                          previous.currentTrack?.providerId !=
                              current.currentTrack?.providerId ||
                          previous.currentIndex != current.currentIndex,
                      listener: (context, state) {
                        _syncTrackDependencies(queueTrack: state.currentTrack);
                      },
                      builder: (context, playerState) {
                        final track = playerState.currentTrack;
                        if (track == null) {
                          return Center(
                            child: Text(
                              'No track selected',
                              style: TextStyle(
                                color: Color(activeColor),
                                fontSize: 18,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          );
                        }

                        final legacySong = _resolveLegacySong(
                          track.providerId,
                          playerState.currentIndex,
                        );
                        final title = widget.unescape.convert(track.title);
                        final artist = track.artistDisplay;
                        final artworkUrl = _to500(
                          track.artworkUrl ?? legacySong?.image ?? '',
                        );

                        return _buildPlayerBody(
                          context: context,
                          activeColor: activeColor,
                          isdark: isdark,
                          providerId: track.providerId,
                          title: title,
                          artist: artist,
                          artworkUrl: artworkUrl,
                          isPlaying: playerState.isPlaying,
                          isBuffering:
                              playerState.status ==
                                  playback.PlaybackStatus.loading ||
                              playerState.status ==
                                  playback.PlaybackStatus.buffering ||
                              playerState.isResolvingSource,
                          position: playerState.clampedPosition,
                          duration: playerState.duration,
                          onSeek: (pos) => playerBloc.add(SeekRequested(pos)),
                          onPrevious: () =>
                              playerBloc.add(const PreviousTrackRequested()),
                          onTogglePlayPause: () =>
                              playerBloc.add(const TogglePlayPauseRequested()),
                          onNext: () =>
                              playerBloc.add(const NextTrackRequested()),
                          shuffleEnabled: playerState.shuffleEnabled,
                          repeatMode: playerState.repeatMode,
                          volume: playerState.volume,
                          onToggleShuffle: () =>
                              playerBloc.add(const ShuffleToggled()),
                          onCycleRepeat: () =>
                              playerBloc.add(const RepeatModeCycled()),
                          onVolumeChanged: (vol) =>
                              playerBloc.add(VolumeChanged(vol)),
                          legacySong:
                              legacySong ?? _legacySongFromQueueItem(track),
                          queueTrack: track,
                          lyricsWidget: lyricsCubit != null
                              ? BlocBuilder<LyricsCubit, LyricsState>(
                                  builder: (context, lyricsState) {
                                    return _buildLyricsPreview(
                                      context: context,
                                      activeColor: activeColor,
                                      lyrics: lyricsState.toDisplayLines(),
                                      position: playerState.clampedPosition,
                                    );
                                  },
                                )
                              : BlocBuilder<Lyrices, List<LyricLine>>(
                                  builder: (context, lyrx) {
                                    return _buildLyricsPreview(
                                      context: context,
                                      activeColor: activeColor,
                                      lyrics: lyrx,
                                      position: playerState.clampedPosition,
                                    );
                                  },
                                ),
                        );
                      },
                    )
                  : BlocConsumer<PlayIndex, int>(
                      listener: (context, playindex) {
                        _syncTrackDependencies(legacyIndex: playindex);
                      },
                      builder: (context, playindex) {
                        final songs = widget.songdata.isNotEmpty
                            ? widget.songdata
                            : nowplayingdata;
                        if (playindex < 0 || playindex >= songs.length) {
                          return Center(
                            child: Text(
                              'No track selected',
                              style: TextStyle(
                                color: Color(activeColor),
                                fontSize: 18,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          );
                        }
                        final song = songs[playindex];
                        return BlocBuilder<Position, Duration>(
                          builder: (context, position) {
                            return BlocBuilder<SongDuration, Duration>(
                              builder: (context, duration) {
                                return _buildPlayerBody(
                                  context: context,
                                  activeColor: activeColor,
                                  isdark: isdark,
                                  providerId: song.id,
                                  title: widget.unescape.convert(song.title),
                                  artist: song.primaryArtists,
                                  artworkUrl: _to500(song.image),
                                  isPlaying: widget.player.playing,
                                  position: position,
                                  duration: duration,
                                  onSeek: (pos) => widget.player.seek(pos),
                                  onPrevious: () {
                                    widget.player.seekToPrevious();
                                    context.read<Lyrices>().empty();
                                    context.read<PlayIndex>().current(
                                      widget.player,
                                    );
                                  },
                                  onTogglePlayPause: () {
                                    if (widget.player.playing) {
                                      widget.player.pause();
                                    } else {
                                      widget.player.play();
                                    }
                                  },
                                  onNext: () {
                                    widget.player.seekToNext();
                                    context.read<Lyrices>().empty();
                                    context.read<PlayIndex>().current(
                                      widget.player,
                                    );
                                  },
                                  legacySong: song,
                                  lyricsWidget:
                                      BlocBuilder<Lyrices, List<LyricLine>>(
                                        builder: (context, lyrx) {
                                          return _buildLyricsPreview(
                                            context: context,
                                            activeColor: activeColor,
                                            lyrics: lyrx,
                                            position: position,
                                          );
                                        },
                                      ),
                                );
                              },
                            );
                          },
                        );
                      },
                    ),
            );
          },
        );
      },
    );
  }

  Widget _buildLyricsPreview({
    required BuildContext context,
    required int activeColor,
    required List<LyricLine> lyrics,
    required Duration position,
  }) {
    return SizedBox(
      height: 100,
      child: Semantics(
        button: true,
        label: 'Open full lyrics',
        child: GestureDetector(
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) =>
                    LyricPage(color: Color(activeColor), player: widget.player),
              ),
            );
          },
          child: CenterLyricsView(
            color: Color(activeColor),
            lyrics: lyrics,
            position: position,
          ),
        ),
      ),
    );
  }

  Widget _buildPlayerBody({
    required BuildContext context,
    required int activeColor,
    required bool isdark,
    required String providerId,
    required String title,
    required String artist,
    required String artworkUrl,
    required bool isPlaying,
    bool isBuffering = false,
    required Duration position,
    required Duration duration,
    required ValueChanged<Duration> onSeek,
    required VoidCallback onPrevious,
    required VoidCallback onTogglePlayPause,
    required VoidCallback onNext,
    bool shuffleEnabled = false,
    playback.RepeatMode repeatMode = playback.RepeatMode.off,
    double volume = 1.0,
    VoidCallback? onToggleShuffle,
    VoidCallback? onCycleRepeat,
    ValueChanged<double>? onVolumeChanged,
    required JioSaavnSong legacySong,
    required Widget lyricsWidget,
    QueueItem? queueTrack,
  }) {
    final maxSeconds = duration.inSeconds > 0
        ? duration.inSeconds.toDouble()
        : 1.0;
    final sliderValue = position.inSeconds.toDouble().clamp(0.0, maxSeconds);

    void triggerDownload() {
      final downloadsCubit = context.read<SongDownloads>();
      if (downloadsCubit.downloadCoordinator != null && queueTrack != null) {
        downloadsCubit.downloadBackendTrack(
          providerId: queueTrack.providerId,
          quality: queueTrack.selectedQuality,
          fallbackSong: queueTrack.song,
        );
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Sign in to download tracks from your backend library.',
          ),
        ),
      );
    }

    return GlassBackdrop(
      isDark: isdark,
      accentColor: Color(activeColor),
      child: Column(
        children: [
          Expanded(
            flex: 5,
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(28),
                      boxShadow: [
                        BoxShadow(
                          color: Color(
                            activeColor,
                          ).withValues(alpha: isdark ? 0.30 : 0.22),
                          blurRadius: 42,
                          offset: const Offset(0, 18),
                          spreadRadius: -10,
                        ),
                        BoxShadow(
                          color: Colors.black.withValues(
                            alpha: isdark ? 0.48 : 0.16,
                          ),
                          blurRadius: 28,
                          offset: const Offset(0, 14),
                          spreadRadius: -8,
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(28),
                      child: artworkUrl.trim().isNotEmpty
                          ? Image.network(
                              artworkUrl,
                              height: 350,
                              width: 350,
                              fit: BoxFit.cover,
                              errorBuilder: (context, error, stackTrace) =>
                                  _artworkPlaceholder(activeColor),
                            )
                          : _artworkPlaceholder(activeColor),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            flex: 6,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
              child: GlassSurface(
                isDark: isdark,
                borderRadius: 28,
                blur: 28,
                strongBorder: true,
                tint: Color(activeColor),
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 10,
                ),
                child: SingleChildScrollView(
                  physics: const ClampingScrollPhysics(),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Align(
                        alignment: AlignmentGeometry.topLeft,
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: GlassPalette.primaryText(isdark),
                            fontWeight: FontWeight.w800,
                            fontSize: 22,
                            letterSpacing: -0.4,
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Align(
                        alignment: AlignmentGeometry.topLeft,
                        child: Text(
                          artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: GlassPalette.secondaryText(isdark),
                            fontWeight: FontWeight.w500,
                            fontSize: 15,
                          ),
                        ),
                      ),
                      Builder(
                        builder: (context) {
                          final settingsCubit =
                              _maybeRead<SettingsCubit>(context) ??
                              (sl.isRegistered<SettingsCubit>()
                                  ? sl<SettingsCubit>()
                                  : null);
                          if (settingsCubit == null) {
                            return Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _PlaybackVisualizerBars(
                                  key: const ValueKey<String>(
                                    'player_audio_visualizer',
                                  ),
                                  isPlaying: isPlaying,
                                  color: Color(activeColor),
                                ),
                                lyricsWidget,
                              ],
                            );
                          }
                          return BlocBuilder<SettingsCubit, SettingsState>(
                            bloc: settingsCubit,
                            buildWhen: (prev, curr) =>
                                prev.showLyrics != curr.showLyrics ||
                                prev.showVisualizers != curr.showVisualizers,
                            builder: (context, settingsState) {
                              return Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (settingsState.showVisualizers)
                                    _PlaybackVisualizerBars(
                                      key: const ValueKey<String>(
                                        'player_audio_visualizer',
                                      ),
                                      isPlaying: isPlaying,
                                      color: Color(activeColor),
                                    ),
                                  if (settingsState.showLyrics) lyricsWidget,
                                ],
                              );
                            },
                          );
                        },
                      ),
                      Row(
                        children: [
                          Text(
                            _formatTime(position),
                            style: TextStyle(
                              color: isdark ? Color(activeColor) : null,
                            ),
                          ),
                          Expanded(
                            child: Semantics(
                              label: 'Seek position',
                              child: Slider(
                                thumbColor: Colors.transparent,
                                inactiveColor: isdark ? Colors.white38 : null,
                                activeColor: Color(activeColor),
                                min: 0,
                                max: maxSeconds,
                                value: sliderValue,
                                semanticFormatterCallback: (value) =>
                                    _formatTime(
                                      Duration(seconds: value.round()),
                                    ),
                                onChanged: duration > Duration.zero
                                    ? (value) => onSeek(
                                        Duration(seconds: value.toInt()),
                                      )
                                    : null,
                              ),
                            ),
                          ),
                          Text(
                            _formatTime(duration),
                            style: TextStyle(
                              color: isdark ? Color(activeColor) : null,
                            ),
                          ),
                        ],
                      ),
                      BlocBuilder<Seeker, bool>(
                        builder: (context, stat) {
                          final libraryCubit =
                              _maybeRead<LibraryCubit>(context) ??
                              (sl.isRegistered<LibraryCubit>()
                                  ? sl<LibraryCubit>()
                                  : null);
                          final authCubit =
                              _maybeRead<AuthCubit>(context) ??
                              (sl.isRegistered<AuthCubit>()
                                  ? sl<AuthCubit>()
                                  : null);
                          final useBackendLibrary =
                              libraryCubit != null &&
                              authCubit?.state is AuthAuthenticated;

                          Widget buildFavoriteButton() {
                            if (useBackendLibrary) {
                              return BlocBuilder<LibraryCubit, LibraryState>(
                                bloc: libraryCubit,
                                builder: (context, libraryState) {
                                  final isFav = libraryState.isFavoriteSong(
                                    providerId,
                                  );
                                  return IconButton(
                                    tooltip: isFav
                                        ? 'Remove from Favorites'
                                        : 'Add to Favorites',
                                    onPressed: () {
                                      final targetSong =
                                          queueTrack?.song ??
                                          _normalizedSongFromLegacy(legacySong);
                                      libraryCubit.toggleFavorite(targetSong);
                                    },
                                    icon: isFav
                                        ? const Icon(Icons.favorite)
                                        : const Icon(Icons.favorite_border),
                                    iconSize: 30,
                                    color: Color(activeColor),
                                  );
                                },
                              );
                            }
                            return IconButton(
                              tooltip: stat
                                  ? 'Remove from Favorites'
                                  : 'Add to Favorites',
                              onPressed: () {
                                if (stat) {
                                  removeFromFavorite(providerId);
                                } else {
                                  addfavorite(legacySong);
                                }
                                context.read<Seeker>().isfav(providerId);
                              },
                              icon: stat
                                  ? const Icon(Icons.favorite)
                                  : const Icon(Icons.favorite_border),
                              iconSize: 30,
                              color: Color(activeColor),
                            );
                          }

                          return Row(
                            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                            children: [
                              buildFavoriteButton(),
                              IconButton(
                                tooltip: 'Previous',
                                onPressed: onPrevious,
                                icon: const Icon(Icons.skip_previous_rounded),
                                iconSize: 50,
                                color: Color(activeColor),
                              ),
                              IconButton(
                                tooltip: isBuffering
                                    ? 'Loading'
                                    : (isPlaying ? 'Pause' : 'Play'),
                                onPressed: onTogglePlayPause,
                                icon: isBuffering
                                    ? SizedBox(
                                        width: 34,
                                        height: 34,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 3,
                                          color: Color(activeColor),
                                        ),
                                      )
                                    : Icon(
                                        isPlaying
                                            ? Icons.pause
                                            : Icons.play_arrow_rounded,
                                      ),
                                iconSize: 60,
                                color: Color(activeColor),
                              ),
                              IconButton(
                                tooltip: 'Next',
                                onPressed: onNext,
                                icon: const Icon(Icons.skip_next_rounded),
                                iconSize: 50,
                                color: Color(activeColor),
                              ),
                              Builder(
                                builder: (context) {
                                  final downloadsCubit =
                                      _maybeRead<DownloadsCubit>(context) ??
                                      (sl.isRegistered<DownloadsCubit>()
                                          ? sl<DownloadsCubit>()
                                          : null);
                                  if (downloadsCubit != null) {
                                    return BlocConsumer<
                                      DownloadsCubit,
                                      DownloadsState
                                    >(
                                      bloc: downloadsCubit,
                                      listenWhen: (prev, curr) =>
                                          (prev.mutationError !=
                                                  curr.mutationError &&
                                              curr.mutationError != null) ||
                                          (prev.lastExportMessage !=
                                                  curr.lastExportMessage &&
                                              curr.lastExportMessage != null) ||
                                          (prev.lastExportWarning !=
                                                  curr.lastExportWarning &&
                                              curr.lastExportWarning != null),
                                      listener: (context, downloadsState) {
                                        final err =
                                            downloadsState.mutationError;
                                        if (err != null) {
                                          ScaffoldMessenger.of(context)
                                            ..clearSnackBars()
                                            ..showSnackBar(
                                              SnackBar(
                                                content: Text(err.message),
                                              ),
                                            );
                                          downloadsCubit.clearMutationError();
                                          return;
                                        }
                                        final warning =
                                            downloadsState.lastExportWarning;
                                        final message =
                                            downloadsState.lastExportMessage;
                                        if (warning != null ||
                                            message != null) {
                                          final text = warning ?? message!;
                                          ScaffoldMessenger.of(context)
                                            ..clearSnackBars()
                                            ..showSnackBar(
                                              SnackBar(content: Text(text)),
                                            );
                                          downloadsCubit
                                              .clearLastExportFeedback();
                                        }
                                      },
                                      builder: (context, downloadsState) {
                                        final isDownloaded = downloadsState
                                            .isTrackDownloaded(providerId);
                                        final task = downloadsState
                                            .taskForTrack(providerId);
                                        if (isDownloaded) {
                                          return IconButton(
                                            tooltip:
                                                'Saved offline (View Library)',
                                            onPressed: () {
                                              Navigator.push(
                                                context,
                                                MaterialPageRoute(
                                                  builder: (_) => DownloadsPage(
                                                    player: widget.player,
                                                    downloadsCubit:
                                                        downloadsCubit,
                                                  ),
                                                ),
                                              );
                                            },
                                            icon: const Icon(
                                              Icons.download_done_rounded,
                                            ),
                                            iconSize: 30,
                                            color: Color(activeColor),
                                          );
                                        }
                                        if (task != null && task.isActive) {
                                          return IconButton(
                                            tooltip: 'Cancel Download',
                                            onPressed: () => downloadsCubit
                                                .cancelDownload(providerId),
                                            icon: SizedBox(
                                              width: 24,
                                              height: 24,
                                              child: CircularProgressIndicator(
                                                value: task.progress,
                                                strokeWidth: 2.5,
                                                color: Color(activeColor),
                                              ),
                                            ),
                                          );
                                        }
                                        if (task != null && task.isFailed) {
                                          return IconButton(
                                            tooltip: 'Retry Download',
                                            onPressed: () => downloadsCubit
                                                .retryDownload(providerId),
                                            icon: const Icon(
                                              Icons.refresh_rounded,
                                            ),
                                            iconSize: 30,
                                            color: Color(activeColor),
                                          );
                                        }
                                        return IconButton(
                                          tooltip: 'Download Offline',
                                          onPressed: () {
                                            final targetSong =
                                                queueTrack?.song ??
                                                _normalizedSongFromLegacy(
                                                  legacySong,
                                                );
                                            showDownloadQualityDialog(
                                              context,
                                              song: targetSong,
                                              downloadsCubit: downloadsCubit,
                                              initialQuality:
                                                  queueTrack?.selectedQuality,
                                            );
                                          },
                                          icon: const Icon(Icons.download),
                                          iconSize: 30,
                                          color: Color(activeColor),
                                        );
                                      },
                                    );
                                  }

                                  return BlocBuilder<
                                    SongDownloads,
                                    SongDownloadStatus
                                  >(
                                    builder: (context, state) {
                                      switch (state.status) {
                                        case DownloadState.downloaded:
                                          return Semantics(
                                            label: 'Saved offline',
                                            child: Icon(
                                              Icons.download_done_rounded,
                                              size: 30,
                                              color: Color(activeColor),
                                            ),
                                          );
                                        case DownloadState.downloading:
                                          return Semantics(
                                            label: 'Downloading track',
                                            child: const SizedBox(
                                              width: 20,
                                              height: 20,
                                              child:
                                                  CircularProgressIndicator(),
                                            ),
                                          );
                                        case DownloadState.failed:
                                          return IconButton(
                                            tooltip: 'Retry Download',
                                            onPressed: triggerDownload,
                                            icon: const Icon(
                                              Icons.refresh_rounded,
                                            ),
                                            iconSize: 30,
                                            color: Color(activeColor),
                                          );
                                        case DownloadState.notDownloaded:
                                          return IconButton(
                                            tooltip: 'Download Offline',
                                            onPressed: triggerDownload,
                                            icon: const Icon(Icons.download),
                                            iconSize: 30,
                                            color: Color(activeColor),
                                          );
                                      }
                                    },
                                  );
                                },
                              ),
                            ],
                          );
                        },
                      ),
                      if (onToggleShuffle != null ||
                          onCycleRepeat != null ||
                          onVolumeChanged != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 480),
                            child: Row(
                              children: [
                                if (onToggleShuffle != null)
                                  IconButton(
                                    tooltip: shuffleEnabled
                                        ? 'Shuffle On'
                                        : 'Shuffle Off',
                                    onPressed: onToggleShuffle,
                                    icon: Icon(
                                      Icons.shuffle_rounded,
                                      color: shuffleEnabled
                                          ? Color(activeColor)
                                          : (isdark
                                                ? Colors.white54
                                                : Colors.black45),
                                    ),
                                    iconSize: 22,
                                  ),
                                if (onCycleRepeat != null)
                                  IconButton(
                                    tooltip: switch (repeatMode) {
                                      playback.RepeatMode.one => 'Repeat One',
                                      playback.RepeatMode.all => 'Repeat All',
                                      playback.RepeatMode.off => 'Repeat Off',
                                    },
                                    onPressed: onCycleRepeat,
                                    icon: Icon(
                                      repeatMode == playback.RepeatMode.one
                                          ? Icons.repeat_one_rounded
                                          : Icons.repeat_rounded,
                                      color:
                                          repeatMode != playback.RepeatMode.off
                                          ? Color(activeColor)
                                          : (isdark
                                                ? Colors.white54
                                                : Colors.black45),
                                    ),
                                    iconSize: 22,
                                  ),
                                if (onVolumeChanged != null) ...[
                                  IconButton(
                                    tooltip: volume <= 0.01 ? 'Unmute' : 'Mute',
                                    onPressed: () => onVolumeChanged(
                                      volume <= 0.01 ? 1.0 : 0.0,
                                    ),
                                    icon: Icon(
                                      volume <= 0.01
                                          ? Icons.volume_off_rounded
                                          : volume < 0.5
                                          ? Icons.volume_down_rounded
                                          : Icons.volume_up_rounded,
                                      color: isdark
                                          ? Colors.white70
                                          : Colors.black54,
                                    ),
                                    iconSize: 22,
                                  ),
                                  Expanded(
                                    child: Semantics(
                                      label: 'Volume',
                                      child: Slider(
                                        min: 0.0,
                                        max: 1.0,
                                        value: volume.clamp(0.0, 1.0),
                                        activeColor: Color(activeColor),
                                        inactiveColor: isdark
                                            ? Colors.white24
                                            : Colors.black12,
                                        semanticFormatterCallback: (val) =>
                                            '${(val * 100).round()}%',
                                        onChanged: onVolumeChanged,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _artworkPlaceholder(int activeColor) {
    return ExcludeSemantics(
      child: Container(
        height: 350,
        width: 350,
        color: Colors.black12,
        child: Icon(
          Icons.music_note_rounded,
          size: 96,
          color: Color(activeColor),
        ),
      ),
    );
  }
}

class _PlaybackVisualizerBars extends StatefulWidget {
  const _PlaybackVisualizerBars({
    super.key,
    required this.isPlaying,
    required this.color,
  });

  final bool isPlaying;
  final Color color;

  @override
  State<_PlaybackVisualizerBars> createState() =>
      _PlaybackVisualizerBarsState();
}

class _PlaybackVisualizerBarsState extends State<_PlaybackVisualizerBars>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    if (widget.isPlaying) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void didUpdateWidget(covariant _PlaybackVisualizerBars oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isPlaying && !_controller.isAnimating) {
      _controller.repeat(reverse: true);
    } else if (!widget.isPlaying && _controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const baseHeights = <double>[6, 14, 20, 10, 18, 8, 16, 12];
    return ExcludeSemantics(
      child: Padding(
        padding: const EdgeInsets.only(top: 8, bottom: 4),
        child: SizedBox(
          height: 22,
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, _) {
              final t = widget.isPlaying ? _controller.value : 0.0;
              return Row(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: List<Widget>.generate(baseHeights.length, (i) {
                  final phase = ((i % 3) + 1) / 3.0;
                  final wave = widget.isPlaying
                      ? (0.45 + 0.55 * ((t + phase) % 1.0))
                      : 0.35;
                  final barHeight = (baseHeights[i] * wave).clamp(4.0, 22.0);
                  return Container(
                    width: 4,
                    height: barHeight,
                    margin: const EdgeInsets.symmetric(horizontal: 2.5),
                    decoration: BoxDecoration(
                      color: widget.color.withValues(
                        alpha: widget.isPlaying ? 0.85 : 0.4,
                      ),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  );
                }),
              );
            },
          ),
        ),
      ),
    );
  }
}
