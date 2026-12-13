import 'package:boycott_subscription/Bloc/bloc_model.dart';
import 'package:boycott_subscription/Song_Data/playingSong.dart';
import 'package:boycott_subscription/Ui/player_page.dart';
import 'package:boycott_subscription/features/playback/bloc/player_bloc.dart';
import 'package:boycott_subscription/features/playback/bloc/player_event.dart';
import 'package:boycott_subscription/features/playback/bloc/player_state.dart'
    as playback;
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
              return _buildMiniplayerCard(
                context: context,
                isdark: isdark,
                title: unescape.convert(track.title),
                artist: track.artistDisplay,
                artworkUrl: track.artworkUrl ?? '',
                isPlaying: state.isPlaying,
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
    required VoidCallback onTogglePlayPause,
    required VoidCallback onNext,
  }) {
    return GestureDetector(
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) =>
                PlayerPage(songdata: nowplayingdata, player: player),
          ),
        );
      },
      child: AnimatedContainer(
        decoration: BoxDecoration(
          color: isdark ? Colors.black87 : Colors.purple[50],
          borderRadius: BorderRadius.circular(10),
          boxShadow: [
            BoxShadow(
              color: color,
              blurRadius: 30,
              spreadRadius: 1,
              blurStyle: BlurStyle.outer,
            ),
            BoxShadow(
              color: color,
              blurRadius: 0.5,
              spreadRadius: 0.4,
              blurStyle: BlurStyle.outer,
            ),
            BoxShadow(
              color: color,
              blurRadius: 0.5,
              spreadRadius: 0.4,
              blurStyle: BlurStyle.outer,
            ),
            BoxShadow(
              color: color,
              blurRadius: 0.5,
              spreadRadius: 0.4,
              blurStyle: BlurStyle.outer,
            ),
          ],
        ),
        duration: const Duration(seconds: 1),
        height: 60,
        width: 370,
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadiusGeometry.circular(8),
              child: artworkUrl.trim().isNotEmpty
                  ? Image.network(
                      artworkUrl,
                      height: 60,
                      width: 60,
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stackTrace) =>
                          _artworkPlaceholder(),
                    )
                  : _artworkPlaceholder(),
            ),
            SizedBox(
              height: 60,
              width: 212,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.start,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 8, left: 8),
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.fade,
                      style: TextStyle(
                        color: color,
                        fontWeight: FontWeight.bold,
                        fontSize: 18,
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 1, left: 8),
                    child: Text(
                      artist,
                      maxLines: 1,
                      overflow: TextOverflow.fade,
                      style: TextStyle(
                        color: color,
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              onPressed: onTogglePlayPause,
              icon: Icon(isPlaying ? Icons.pause : Icons.play_arrow_rounded),
              color: color,
            ),
            IconButton(
              onPressed: onNext,
              icon: const Icon(Icons.skip_next_rounded),
              color: color,
            ),
          ],
        ),
      ),
    );
  }

  Widget _artworkPlaceholder() {
    return SizedBox(
      height: 60,
      width: 60,
      child: Icon(Icons.music_note_rounded, color: color),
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
