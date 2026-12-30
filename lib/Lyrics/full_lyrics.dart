import 'package:boycott_subscription/Bloc/bloc_model.dart';
import 'package:boycott_subscription/Lyrics/id&lrc_convertor.dart';
import 'package:boycott_subscription/Song_Data/playingSong.dart';
import 'package:boycott_subscription/features/lyrics/cubit/lyrics_cubit.dart';
import 'package:boycott_subscription/features/lyrics/cubit/lyrics_state.dart';
import 'package:boycott_subscription/features/playback/bloc/player_bloc.dart';
import 'package:boycott_subscription/features/playback/bloc/player_event.dart';
import 'package:boycott_subscription/features/playback/bloc/player_state.dart'
    as playback;
import 'package:boycott_subscription/Ui/glass_components.dart';
import 'package:boycott_subscription/main.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:html_unescape/html_unescape.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';

class Fulllyx extends StatefulWidget {
  final List<LyricLine> lyrics;
  final Duration position;
  final Color activeColor;
  final AudioPlayer player;
  const Fulllyx({
    super.key,
    required this.lyrics,
    required this.position,
    required this.activeColor,
    required this.player,
  });

  @override
  State<Fulllyx> createState() => _FulllyxState();
}

class _FulllyxState extends State<Fulllyx> {
  final ScrollController _scrollController = ScrollController();
  static const double _lineHeight = 100;
  int _activeIndex = 0;
  bool _userScrolling = false;

  int _getActiveIndex(Duration position) {
    if (widget.lyrics.isEmpty) {
      return 0;
    }
    if (position >= widget.lyrics.last.timestamp) {
      return widget.lyrics.length - 1;
    }
    for (int i = 0; i < widget.lyrics.length - 1; i++) {
      if (position >= widget.lyrics[i].timestamp &&
          position < widget.lyrics[i + 1].timestamp) {
        return i;
      }
    }
    return 0;
  }

  void _scrollToActive() {
    if (!mounted || !_scrollController.hasClients || _userScrolling) return;
    final targetOffset = _activeIndex * _lineHeight;
    _scrollController.animateTo(
      targetOffset.clamp(0.0, _scrollController.position.maxScrollExtent),
      duration: const Duration(milliseconds: 800),
      curve: Curves.fastOutSlowIn,
    );
  }

  @override
  void didUpdateWidget(covariant Fulllyx oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.lyrics.isEmpty) return;
    final newIndex = _getActiveIndex(widget.position);
    if (newIndex != _activeIndex) {
      _activeIndex = newIndex;
      _scrollToActive();
      setState(() {});
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  T? _maybeRead<T extends Object>(BuildContext context) {
    try {
      return context.read<T>();
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final unescape = HtmlUnescape();
    final playerBloc = _maybeRead<PlayerBloc>(context);
    final lyricsCubit = _maybeRead<LyricsCubit>(context);

    return NotificationListener<UserScrollNotification>(
      onNotification: (notification) {
        if (notification.direction != ScrollDirection.idle) {
          _userScrolling = true;
        } else {
          Future.delayed(const Duration(milliseconds: 900), () {
            if (mounted) {
              _userScrolling = false;
            }
          });
        }
        return false;
      },
      child: BlocBuilder<Apptheam, bool>(
        builder: (context, isdark) {
          if (playerBloc != null) {
            return BlocBuilder<PlayerBloc, playback.PlayerState>(
              builder: (context, playerState) {
                final track = playerState.currentTrack;
                final title = track != null
                    ? unescape.convert(track.title)
                    : 'No track selected';
                final artist = track?.artistDisplay ?? '';
                final imageUrl = track?.artworkUrl ?? '';

                return _buildScaffold(
                  context: context,
                  isdark: isdark,
                  title: title,
                  artist: artist,
                  imageUrl: imageUrl,
                  position: playerState.clampedPosition,
                  duration: playerState.duration,
                  isPlaying: playerState.isPlaying,
                  lyricsStatus: lyricsCubit?.state.status,
                  onSeek: (target) => playerBloc.add(SeekRequested(target)),
                  onPrevious: () =>
                      playerBloc.add(const PreviousTrackRequested()),
                  onTogglePlayPause: () =>
                      playerBloc.add(const TogglePlayPauseRequested()),
                  onNext: () => playerBloc.add(const NextTrackRequested()),
                );
              },
            );
          }

          return BlocBuilder<PlayIndex, int>(
            builder: (context, currint) {
              final hasSong = currint >= 0 && currint < nowplayingdata.length;
              final title = hasSong
                  ? unescape.convert(nowplayingdata[currint].title)
                  : 'No track selected';
              final artist = hasSong
                  ? unescape.convert(nowplayingdata[currint].primaryArtists)
                  : '';
              final imageUrl = hasSong ? nowplayingdata[currint].image : '';

              return BlocBuilder<Position, Duration>(
                builder: (context, position) {
                  return BlocBuilder<SongDuration, Duration>(
                    builder: (context, duration) {
                      return _buildScaffold(
                        context: context,
                        isdark: isdark,
                        title: title,
                        artist: artist,
                        imageUrl: imageUrl,
                        position: position,
                        duration: duration,
                        isPlaying: widget.player.playing,
                        lyricsStatus: lyricsCubit?.state.status,
                        onSeek: (target) => widget.player.seek(target),
                        onPrevious: () {
                          widget.player.seekToPrevious();
                          context.read<Lyrices>().empty();
                          context.read<PlayIndex>().current(widget.player);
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
                          context.read<PlayIndex>().current(widget.player);
                        },
                      );
                    },
                  );
                },
              );
            },
          );
        },
      ),
    );
  }

  Widget _buildScaffold({
    required BuildContext context,
    required bool isdark,
    required String title,
    required String artist,
    required String imageUrl,
    required Duration position,
    required Duration duration,
    required bool isPlaying,
    required LyricsStatus? lyricsStatus,
    required ValueChanged<Duration> onSeek,
    required VoidCallback onPrevious,
    required VoidCallback onTogglePlayPause,
    required VoidCallback onNext,
  }) {
    String formatTime(Duration d) {
      final safe = d < Duration.zero ? Duration.zero : d;
      final minutes = safe.inMinutes.remainder(60).toString().padLeft(2, '0');
      final second = safe.inSeconds.remainder(60).toString().padLeft(2, '0');
      return "$minutes:$second";
    }

    final maxSeconds = duration.inSeconds > 0
        ? duration.inSeconds.toDouble()
        : 1.0;
    final sliderValue = position.inSeconds.toDouble().clamp(0.0, maxSeconds);
    final isSynced =
        lyricsStatus == null || lyricsStatus == LyricsStatus.synced;

    return Scaffold(
      backgroundColor: isdark ? bgcolor : Colors.white,
      body: Column(
        children: [
          const SizedBox(height: 20),
          Expanded(
            flex: 2 * 10,
            child: Center(
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Back',
                    onPressed: () {
                      Navigator.pop(context);
                    },
                    icon: const Icon(Icons.arrow_back),
                    color: widget.activeColor,
                  ),
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Padding(
                            padding: EdgeInsetsGeometry.only(right: 10),
                            child: Material(
                              elevation: 5,
                              shadowColor: isdark
                                  ? widget.activeColor
                                  : Colors.black54,
                              child: ClipRRect(
                                borderRadius: BorderRadiusGeometry.circular(8),
                                child: imageUrl.trim().isNotEmpty
                                    ? Image.network(
                                        imageUrl,
                                        height: 100,
                                        width: 100,
                                        fit: BoxFit.cover,
                                        errorBuilder:
                                            (context, error, stackTrace) =>
                                                _artworkPlaceholder(),
                                      )
                                    : _artworkPlaceholder(),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: Padding(
                      padding: const EdgeInsets.only(right: 12),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: widget.activeColor,
                              fontWeight: FontWeight.bold,
                              fontSize: 20,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  artist,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(color: widget.activeColor),
                                ),
                              ),
                              if (isSynced && widget.lyrics.isNotEmpty) ...[
                                const SizedBox(width: 8),
                                GlassMonoBadge(
                                  label: 'SYNCED',
                                  accentColor: widget.activeColor,
                                  isDark: isdark,
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            flex: 8 * 10,
            child: widget.lyrics.isEmpty
                ? Center(
                    child: Text(
                      lyricsStatus == LyricsStatus.instrumental
                          ? 'Instrumental'
                          : 'No Lyrics Available',
                      style: TextStyle(
                        color: widget.activeColor,
                        fontWeight: FontWeight.bold,
                        fontSize: 20,
                      ),
                    ),
                  )
                : ListView.builder(
                    controller: _scrollController,
                    itemCount: widget.lyrics.length,
                    itemBuilder: (context, index) {
                      final isActive = isSynced && index == _activeIndex;
                      return Semantics(
                        button: isSynced,
                        selected: isActive,
                        hint: isSynced ? 'Seek to this lyric line' : null,
                        child: GestureDetector(
                          onTap: isSynced
                              ? () => onSeek(widget.lyrics[index].timestamp)
                              : null,
                          child: SizedBox(
                            height: _lineHeight,
                            child: Container(
                              margin: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 8,
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 10,
                              ),
                              decoration: isActive
                                  ? BoxDecoration(
                                      color: widget.activeColor.withValues(
                                        alpha: isdark ? 0.14 : 0.10,
                                      ),
                                      borderRadius: BorderRadius.circular(18),
                                      border: Border.all(
                                        color: widget.activeColor.withValues(
                                          alpha: 0.28,
                                        ),
                                        width: 0.8,
                                      ),
                                    )
                                  : null,
                              child: Center(
                                child: AnimatedDefaultTextStyle(
                                  curve: Curves.fastOutSlowIn,
                                  duration: Duration(
                                    milliseconds:
                                        (MediaQuery.maybeOf(
                                              context,
                                            )?.disableAnimations ??
                                            false)
                                        ? 0
                                        : 380,
                                  ),
                                  style: TextStyle(
                                    fontSize: isActive ? 26 : 22,
                                    letterSpacing: isActive ? -0.3 : 0,
                                    color: isActive || !isSynced
                                        ? widget.activeColor
                                        : (isdark
                                              ? Colors.white.withValues(
                                                  alpha: 0.42,
                                                )
                                              : Colors.grey.shade500),
                                    fontWeight: isActive
                                        ? FontWeight.w800
                                        : FontWeight.w500,
                                  ),
                                  child: Text(
                                    widget.lyrics[index].text,
                                    textAlign: TextAlign.center,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
          Expanded(
            flex: 2 * 10,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8.0),
                  child: Row(
                    children: [
                      Text(
                        formatTime(position),
                        style: TextStyle(
                          color: isdark ? widget.activeColor : null,
                        ),
                      ),
                      Expanded(
                        child: Semantics(
                          label: 'Seek position',
                          child: Slider(
                            thumbColor: Colors.transparent,
                            inactiveColor: isdark ? Colors.white38 : null,
                            activeColor: widget.activeColor,
                            min: 0,
                            max: maxSeconds,
                            value: sliderValue,
                            semanticFormatterCallback: (value) =>
                                formatTime(Duration(seconds: value.round())),
                            onChanged: duration > Duration.zero
                                ? (value) =>
                                      onSeek(Duration(seconds: value.toInt()))
                                : null,
                          ),
                        ),
                      ),
                      Text(
                        formatTime(duration),
                        style: TextStyle(
                          color: isdark ? widget.activeColor : null,
                        ),
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        IconButton(
                          tooltip: 'Previous',
                          onPressed: onPrevious,
                          icon: const Icon(Icons.skip_previous_rounded),
                          iconSize: 50,
                          color: widget.activeColor,
                        ),
                        IconButton(
                          tooltip: isPlaying ? 'Pause' : 'Play',
                          onPressed: onTogglePlayPause,
                          icon: Icon(
                            isPlaying ? Icons.pause : Icons.play_arrow_rounded,
                          ),
                          iconSize: 60,
                          color: widget.activeColor,
                        ),
                        IconButton(
                          tooltip: 'Next',
                          onPressed: onNext,
                          icon: const Icon(Icons.skip_next_rounded),
                          iconSize: 50,
                          color: widget.activeColor,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _artworkPlaceholder() {
    return ExcludeSemantics(
      child: Container(
        height: 100,
        width: 100,
        color: Colors.black12,
        child: Icon(Icons.music_note_rounded, color: widget.activeColor),
      ),
    );
  }
}
