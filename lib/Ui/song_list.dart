import 'package:boycott_subscription/API_Calls/playlist&song_fetcher.dart';
import 'package:boycott_subscription/Bloc/bloc_model.dart';
import 'package:boycott_subscription/Models/song_model.dart';
import 'package:boycott_subscription/Song_Data/playingSong.dart';
import 'package:boycott_subscription/Ui/miniPlayer.dart';
import 'package:boycott_subscription/Ui/player_page.dart';
import 'package:boycott_subscription/features/playback/bloc/player_bloc.dart';
import 'package:boycott_subscription/features/playback/bloc/player_event.dart';
import 'package:boycott_subscription/features/playback/models/queue_item.dart';
import 'package:boycott_subscription/main.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:html_unescape/html_unescape.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';

class SongListView extends StatelessWidget {
  const SongListView({
    super.key,
    required this.playlistid,
    required this.playlistTitle,
    required this.player,
    required this.searchdata,
  });
  final AudioPlayer player;
  final String playlistid;
  final String playlistTitle;
  final List<JioSaavnSong> searchdata;

  Future<void> _playQueueFromSongs(
    BuildContext context,
    List<JioSaavnSong> songs,
    int index, {
    required String sourceContext,
  }) async {
    if (songs.isEmpty || index < 0 || index >= songs.length) {
      return;
    }

    nowplayingdata = songs;
    context.read<PlayIndex>().playindex(index);

    PlayerBloc? playerBloc;
    try {
      playerBloc = context.read<PlayerBloc>();
    } catch (_) {
      playerBloc = null;
    }

    if (playerBloc != null) {
      final queueItems = songs
          .map(
            (song) =>
                QueueItem.fromLegacySong(song, sourceContext: sourceContext),
          )
          .toList(growable: false);
      playerBloc.add(
        SetQueueRequested(
          queue: queueItems,
          initialIndex: index,
          autoPlay: true,
          sourceContext: sourceContext,
        ),
      );
      return;
    }

    context.read<Position>().position(player);
    context.read<SongDuration>().duration(player);
    await player.stop();
    if (!context.mounted) {
      return;
    }
    context.read<Isplaying>().isplaying(true);
    final fallbackUrl = songs[index].decryptedMediaUrl.trim();
    if (fallbackUrl.isNotEmpty) {
      await player.setAudioSource(
        AudioSource.uri(Uri.parse(fallbackUrl)),
        preload: false,
        initialPosition: Duration.zero,
      );
      await player.play();
    }
  }

  @override
  Widget build(BuildContext context) {
    final unescape = HtmlUnescape();
    List<JioSaavnSong> songdata = [];
    Future<void> songFinder() async {
      final songs = await PlaylistSongAPI.fetchSongs(playlistid);
      songdata = songs;
    }

    if (playlistid == "FAV") {
      return BlocBuilder<ActiveColor, int>(
        builder: (context, activeColor) {
          return BlocBuilder<Apptheam, bool>(
            builder: (context, isdark) {
              return Scaffold(
                backgroundColor: isdark ? bgcolor : Colors.white,
                appBar: AppBar(
                  backgroundColor: isdark ? bgcolor : Colors.white,
                  title: Text(
                    playlistTitle,
                    style: TextStyle(
                      color: Color(activeColor),
                      fontWeight: FontWeight.bold,
                      fontSize: 22,
                    ),
                  ),
                ),
                body: FutureBuilder(
                  future: Future(loadFavoriteSongs),
                  builder: (context, snapshot) {
                    if (favoriteSongs.isEmpty) {
                      return const Center(child: Text("No song found"));
                    } else {
                      return BlocBuilder<PlayIndex, int>(
                        builder: (context, playIndex) {
                          return Stack(
                            children: [
                              ListView.builder(
                                itemCount: favoriteSongs.length,
                                itemBuilder: (context, int index) {
                                  return Container(
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(8),
                                      color: isdark
                                          ? Colors.white10
                                          : Colors.purple[50],
                                    ),
                                    margin: const EdgeInsets.all(8),
                                    padding: const EdgeInsets.all(8),
                                    child: ListTile(
                                      title: Text(
                                        unescape.convert(
                                          favoriteSongs[index].title,
                                        ),
                                        maxLines: 1,
                                        style: TextStyle(
                                          color: Color(activeColor),
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      subtitle: Text(
                                        favoriteSongs[index].primaryArtists,
                                        maxLines: 2,
                                      ),
                                      leading: ClipRRect(
                                        borderRadius:
                                            BorderRadiusGeometry.circular(8),
                                        child: Image.network(
                                          favoriteSongs[index].image,
                                          fit: BoxFit.cover,
                                        ),
                                      ),
                                      onTap: () async {
                                        await _playQueueFromSongs(
                                          context,
                                          favoriteSongs,
                                          index,
                                          sourceContext: 'favorites',
                                        );
                                        if (!context.mounted) return;
                                        Navigator.push(
                                          context,
                                          MaterialPageRoute(
                                            builder: (context) => PlayerPage(
                                              songdata: nowplayingdata,
                                              player: player,
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                                  );
                                },
                              ),
                              Align(
                                alignment: const Alignment(0.0, 0.95),
                                child: Miniplayer(
                                  player: player,
                                  color: Color(activeColor),
                                ),
                              ),
                            ],
                          );
                        },
                      );
                    }
                  },
                ),
              );
            },
          );
        },
      );
    }

    if (playlistid == "Search") {
      return BlocBuilder<ActiveColor, int>(
        builder: (context, activeColor) {
          return BlocBuilder<Apptheam, bool>(
            builder: (context, isdark) {
              return ListView.builder(
                itemCount: searchdata.length,
                itemBuilder: (context, int index) {
                  return Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      color: isdark ? Colors.white10 : Colors.purple[50],
                    ),
                    margin: const EdgeInsets.all(8),
                    padding: const EdgeInsets.all(8),
                    child: ListTile(
                      title: Text(
                        unescape.convert(searchdata[index].title),
                        maxLines: 1,
                        style: TextStyle(
                          color: Color(activeColor),
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      subtitle: Text(
                        searchdata[index].primaryArtists,
                        maxLines: 2,
                      ),
                      leading: ClipRRect(
                        borderRadius: BorderRadiusGeometry.circular(8),
                        child: Image.network(
                          searchdata[index].image,
                          fit: BoxFit.cover,
                        ),
                      ),
                      onTap: () async {
                        await _playQueueFromSongs(
                          context,
                          searchdata,
                          index,
                          sourceContext: 'search',
                        );
                        if (!context.mounted) return;
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => PlayerPage(
                              songdata: nowplayingdata,
                              player: player,
                            ),
                          ),
                        );
                      },
                    ),
                  );
                },
              );
            },
          );
        },
      );
    } else {
      return BlocBuilder<ActiveColor, int>(
        builder: (context, activeColor) {
          return BlocBuilder<Apptheam, bool>(
            builder: (context, isdark) {
              return Scaffold(
                backgroundColor: isdark ? bgcolor : Colors.white,
                appBar: AppBar(
                  backgroundColor: isdark ? bgcolor : Colors.white,
                  title: Text(
                    playlistTitle,
                    style: TextStyle(
                      color: Color(activeColor),
                      fontWeight: FontWeight.bold,
                      fontSize: 22,
                    ),
                  ),
                ),
                body: Stack(
                  children: [
                    FutureBuilder(
                      future: Future(songFinder),
                      builder: (context, snapshot) {
                        return BlocBuilder<PlayIndex, int>(
                          builder: (context, playIndex) {
                            return ListView.builder(
                              itemCount: songdata.length,
                              itemBuilder: (context, int index) {
                                return Container(
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(8),
                                    color: isdark
                                        ? Colors.white10
                                        : Colors.purple[50],
                                  ),
                                  margin: const EdgeInsets.all(8),
                                  padding: const EdgeInsets.all(8),
                                  child: ListTile(
                                    title: Text(
                                      unescape.convert(songdata[index].title),
                                      maxLines: 1,
                                      style: TextStyle(
                                        color: Color(activeColor),
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    subtitle: Text(
                                      songdata[index].primaryArtists,
                                      maxLines: 2,
                                    ),
                                    leading: ClipRRect(
                                      borderRadius:
                                          BorderRadiusGeometry.circular(8),
                                      child: Image.network(
                                        songdata[index].image,
                                        fit: BoxFit.cover,
                                      ),
                                    ),
                                    onTap: () async {
                                      await _playQueueFromSongs(
                                        context,
                                        songdata,
                                        index,
                                        sourceContext: 'playlist:$playlistid',
                                      );
                                      if (!context.mounted) return;
                                      Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                          builder: (context) => PlayerPage(
                                            songdata: nowplayingdata,
                                            player: player,
                                          ),
                                        ),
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
                    Align(
                      alignment: const Alignment(0.0, 0.95),
                      child: Miniplayer(
                        player: player,
                        color: Color(activeColor),
                      ),
                    ),
                  ],
                ),
              );
            },
          );
        },
      );
    }
  }
}
