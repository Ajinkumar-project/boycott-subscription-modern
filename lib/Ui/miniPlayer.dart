import 'package:boycott_subscription/Bloc/bloc_model.dart';
import 'package:boycott_subscription/Song_Data/playingSong.dart';
import 'package:boycott_subscription/Ui/glass_surface.dart';
import 'package:boycott_subscription/Ui/player_page.dart';
import 'package:boycott_subscription/features/playback/bloc/player_bloc.dart';
import 'package:boycott_subscription/features/playback/bloc/player_event.dart';
import 'package:boycott_subscription/features/playback/bloc/player_state.dart'
    as playback;
import 'package:boycott_subscription/features/settings/models/glass_appearance.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:html_unescape/html_unescape.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';

class Miniplayer extends StatelessWidget {
  Miniplayer({super.key, required this.player, required this.color});
  final AudioPlayer player;
  final unescape = HtmlUnescape();
  final Color color;

  @override
  Widget build(BuildContext context) {
    final playerBloc = _maybeRead<PlayerBloc>(context);

    return BlocBuilder<Apptheam, bool>(
      builder: (context, isdark) {
        if (playerBloc != null) {
          return BlocBuilder<PlayerBloc, playback.PlayerState>(
            builder: (context, state) {
              final track = state.currentTrack;
              if (track == null ||
                  state.status == playback.PlaybackStatus.idle) {
                return const SizedBox.shrink();
              }
              final isBuffering =
                  state.status == playback.PlaybackStatus.loading ||
                  state.status == playback.PlaybackStatus.buffering ||
                  state.isResolvingSource;
              return _buildMiniplayerCard(
                context: context,
                isdark: isdark,
                title: unescape.convert(track.title),
                artist: track.artistDisplay,
                artworkUrl: track.artworkUrl ?? '',
                isPlaying: state.isPlaying,
                isBuffering: isBuffering,
                onTogglePlayPause: () {
                  playerBloc.add(const TogglePlayPauseRequested());
                },
                onNext: () {
                  playerBloc.add(const NextTrackRequested());
                },
              );
            },
          );
        }

        return BlocBuilder<Isplaying, bool>(
          builder: (context, status) {
            if (!status) {
              return const SizedBox.shrink();
            }
            return BlocBuilder<PlayIndex, int>(
              builder: (context, currentint) {
                if (currentint < 0 || currentint >= nowplayingdata.length) {
                  return const SizedBox.shrink();
                }
                final song = nowplayingdata[currentint];
                return _buildMiniplayerCard(
                  context: context,
                  isdark: isdark,
                  title: unescape.convert(song.title),
                  artist: song.primaryArtists,
                  artworkUrl: song.image,
                  isPlaying: player.playing,
                  onTogglePlayPause: () {
                    if (player.playing) {
                      player.pause();
                    } else {
                      player.play();
                    }
                  },
                  onNext: () {
                    player.seekToNext();
                    context.read<Lyrices>().empty();
                    context.read<PlayIndex>().current(player);
                  },
                );
              },
            );
          },
        );
      },
    );
  }

  Widget _buildMiniplayerCard({
    required BuildContext context,
    required bool isdark,
    required String title,
    required String artist,
    required String artworkUrl,
    required bool isPlaying,
    bool isBuffering = false,
    required VoidCallback onTogglePlayPause,
    required VoidCallback onNext,
  }) {
    final primaryText = GlassPalette.primaryText(isdark);
    final secondaryText = GlassPalette.secondaryText(isdark);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: GlassSurface(
          isDark: isdark,
          role: GlassSurfaceRole.player,
          borderRadius: 22,
          blur: 28,
          strongBorder: true,
          tint: color,
          height: 64,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) =>
                    PlayerPage(songdata: nowplayingdata, player: player),
              ),
            );
          },
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  button: true,
                  excludeSemantics: true,
                  label: artist.trim().isNotEmpty
                      ? 'Open player for $title by $artist'
                      : 'Open player for $title',
                  child: Row(
                    children: [
                      DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(
                                alpha: isdark ? 0.35 : 0.14,
                              ),
                              blurRadius: 10,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: artworkUrl.trim().isNotEmpty
                              ? Image.network(
                                  artworkUrl,
                                  height: 48,
                                  width: 48,
                                  fit: BoxFit.cover,
                                  errorBuilder: (context, error, stackTrace) =>
                                      _artworkPlaceholder(),
                                )
                              : _artworkPlaceholder(),
                        ),
                      ),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: primaryText,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 15,
                                  letterSpacing: -0.2,
                                ),
                              ),
                              const SizedBox(height: 1),
                              Text(
                                isBuffering ? 'Loading...' : artist,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: secondaryText,
                                  fontWeight: FontWeight.w500,
                                  fontSize: 12.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              IconButton(
                tooltip: isBuffering
                    ? 'Loading'
                    : (isPlaying ? 'Pause' : 'Play'),
                onPressed: onTogglePlayPause,
                icon: isBuffering
                    ? SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.2,
                          color: color,
                        ),
                      )
                    : Icon(
                        isPlaying ? Icons.pause : Icons.play_arrow_rounded,
                        size: 28,
                      ),
                color: primaryText,
              ),
              IconButton(
                tooltip: 'Next',
                onPressed: onNext,
                icon: const Icon(Icons.skip_next_rounded, size: 26),
                color: primaryText,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _artworkPlaceholder() {
    return ExcludeSemantics(
      child: Container(
        height: 48,
        width: 48,
        color: color.withValues(alpha: 0.16),
        child: Icon(Icons.music_note_rounded, color: color),
      ),
    );
  }

  T? _maybeRead<T extends Object>(BuildContext context) {
    try {
      return context.read<T>();
    } catch (_) {
      return null;
    }
  }
}
