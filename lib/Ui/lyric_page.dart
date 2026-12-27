import 'package:boycott_subscription/Bloc/bloc_model.dart';
import 'package:boycott_subscription/Lyrics/full_lyrics.dart';
import 'package:boycott_subscription/Lyrics/id&lrc_convertor.dart';
import 'package:boycott_subscription/app/app.dart';
import 'package:boycott_subscription/features/lyrics/cubit/lyrics_cubit.dart';
import 'package:boycott_subscription/features/lyrics/cubit/lyrics_state.dart';
import 'package:boycott_subscription/features/playback/bloc/player_bloc.dart';
import 'package:boycott_subscription/features/playback/bloc/player_state.dart'
    as playback;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';

class LyricPage extends StatelessWidget {
  const LyricPage({super.key, required this.color, required this.player});
  final Color color;
  final AudioPlayer player;

  @override
  Widget build(BuildContext context) {
    final playerBloc = _maybeRead<PlayerBloc>(context);
    final lyricsCubit = _maybeRead<LyricsCubit>(context);

    Widget buildBody(Duration position, List<LyricLine> lyrics) {
      return Fulllyx(
        lyrics: lyrics,
        position: position,
        activeColor: color,
        player: player,
      );
    }

    return BlocBuilder<Apptheam, bool>(
      builder: (context, isDark) {
        final bg = isDark ? bgcolor : Colors.white;
        if (playerBloc != null && lyricsCubit != null) {
          return Scaffold(
            backgroundColor: bg,
            body: BlocBuilder<PlayerBloc, playback.PlayerState>(
              builder: (context, playerState) {
                return BlocBuilder<LyricsCubit, LyricsState>(
                  builder: (context, lyricsState) {
                    return buildBody(
                      playerState.clampedPosition,
                      lyricsState.toDisplayLines(),
                    );
                  },
                );
              },
            ),
          );
        }

        return Scaffold(
          backgroundColor: bg,
          body: BlocBuilder<Position, Duration>(
            builder: (context, position) {
              return BlocBuilder<Lyrices, List<LyricLine>>(
                builder: (context, lyrics) {
                  return buildBody(position, lyrics);
                },
              );
            },
          ),
        );
      },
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
