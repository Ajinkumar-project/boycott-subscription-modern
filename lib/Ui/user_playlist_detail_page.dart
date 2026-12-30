import 'package:boycott_subscription/Bloc/bloc_model.dart';
import 'package:boycott_subscription/Song_Data/playingSong.dart';
import 'package:boycott_subscription/Ui/download_quality_dialog.dart';
import 'package:boycott_subscription/Ui/miniPlayer.dart';
import 'package:boycott_subscription/Ui/player_page.dart';
import 'package:boycott_subscription/Ui/playlist_picker_dialog.dart';
import 'package:boycott_subscription/Ui/glass_surface.dart';
import 'package:boycott_subscription/app/di/injection.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_cubit.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_state.dart';
import 'package:boycott_subscription/features/catalog/utils/catalog_item_helpers.dart';
import 'package:boycott_subscription/features/playlists/cubit/playlists_cubit.dart';
import 'package:boycott_subscription/features/playlists/cubit/playlists_state.dart';
import 'package:boycott_subscription/features/playlists/models/playlist_models.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:html_unescape/html_unescape.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';

/// User playlist detail screen supporting track playback via [PlayerBloc],
/// drag-and-drop track reordering with rollback, track removal, and
/// playlist metadata edit/delete actions.
class UserPlaylistDetailPage extends StatefulWidget {
  const UserPlaylistDetailPage({
    super.key,
    required this.playlistId,
    required this.player,
    this.initialPlaylist,
    this.playlistsCubit,
  });

  final int playlistId;
  final AudioPlayer player;
  final UserPlaylist? initialPlaylist;
  final PlaylistsCubit? playlistsCubit;

  @override
  State<UserPlaylistDetailPage> createState() => _UserPlaylistDetailPageState();
}

class _UserPlaylistDetailPageState extends State<UserPlaylistDetailPage> {
  final HtmlUnescape _unescape = HtmlUnescape();
  PlaylistsCubit? _playlistsCubit;
  bool _initialized = false;

  static T? _maybeRead<T extends Object>(BuildContext context) {
    try {
      return context.read<T>();
    } catch (_) {
      return null;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;

    _playlistsCubit =
        widget.playlistsCubit ??
        _maybeRead<PlaylistsCubit>(context) ??
        (sl.isRegistered<PlaylistsCubit>() ? sl<PlaylistsCubit>() : null);
    final authCubit =
        _maybeRead<AuthCubit>(context) ??
        (sl.isRegistered<AuthCubit>() ? sl<AuthCubit>() : null);
    if (authCubit?.state is! AuthUnauthenticated) {
      _playlistsCubit?.loadPlaylistDetail(widget.playlistId);
    }
  }

  Future<void> _confirmAndDelete(
    BuildContext context,
    PlaylistsCubit cubit,
    UserPlaylist playlist,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete Playlist'),
        content: Text('Delete "${playlist.title}" permanently?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      final deleted = await cubit.deletePlaylist(playlist.id);
      if (deleted && context.mounted) {
        Navigator.of(context).pop();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cubit = _playlistsCubit;
    return BlocBuilder<ActiveColor, int>(
      builder: (context, activeColor) {
        return BlocBuilder<Apptheam, bool>(
          builder: (context, isdark) {
            return Scaffold(
              backgroundColor: Colors.transparent,
              appBar: AppBar(
                backgroundColor: Colors.transparent,
                flexibleSpace: GlassAppBarBackground(isDark: isdark),
                title: cubit == null
                    ? Text(
                        widget.initialPlaylist?.title ?? 'Playlist',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Color(activeColor),
                          fontWeight: FontWeight.bold,
                          fontSize: 22,
                        ),
                      )
                    : BlocBuilder<PlaylistsCubit, PlaylistsState>(
                        bloc: cubit,
                        builder: (context, state) {
                          final active =
                              state.selectedPlaylist?.id == widget.playlistId
                              ? state.selectedPlaylist
                              : (state.findPlaylistById(widget.playlistId) ??
                                    widget.initialPlaylist);
                          return Text(
                            active?.title ?? 'Playlist',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Color(activeColor),
                              fontWeight: FontWeight.bold,
                              fontSize: 22,
                            ),
                          );
                        },
                      ),
                actions: [
                  if (cubit != null)
                    BlocBuilder<PlaylistsCubit, PlaylistsState>(
                      bloc: cubit,
                      builder: (context, state) {
                        final active =
                            state.selectedPlaylist?.id == widget.playlistId
                            ? state.selectedPlaylist
                            : (state.findPlaylistById(widget.playlistId) ??
                                  widget.initialPlaylist);
                        final tracks =
                            active?.tracks ?? const <UserPlaylistTrack>[];
                        return Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (tracks.isNotEmpty)
                              IconButton(
                                tooltip: 'Play Playlist',
                                onPressed: () async {
                                  nowplayingdata = tracks
                                      .map(
                                        (t) => CatalogItemHelpers.toLegacySong(
                                          t.song,
                                        ),
                                      )
                                      .toList(growable: false);
                                  _maybeRead<PlayIndex>(context)?.playindex(0);
                                  await cubit.playPlaylist(playlist: active);
                                  if (!context.mounted) return;
                                  await Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => PlayerPage(
                                        songdata: nowplayingdata,
                                        player: widget.player,
                                      ),
                                    ),
                                  );
                                },
                                icon: Icon(
                                  Icons.play_arrow_rounded,
                                  color: Color(activeColor),
                                ),
                              ),
                            if (active != null)
                              PopupMenuButton<String>(
                                tooltip: 'Playlist options',
                                icon: Icon(
                                  Icons.more_vert,
                                  color: Color(activeColor),
                                ),
                                onSelected: (action) async {
                                  if (action == 'queue') {
                                    await cubit.addPlaylistToQueue(
                                      playlist: active,
                                    );
                                  } else if (action == 'edit') {
                                    await showCreateOrEditPlaylistDialog(
                                      context,
                                      playlistsCubit: cubit,
                                      existingPlaylist: active,
                                    );
                                  } else if (action == 'delete') {
                                    await _confirmAndDelete(
                                      context,
                                      cubit,
                                      active,
                                    );
                                  }
                                },
                                itemBuilder: (_) => const [
                                  PopupMenuItem(
                                    value: 'queue',
                                    child: Text('Add All to Queue'),
                                  ),
                                  PopupMenuItem(
                                    value: 'edit',
                                    child: Text('Edit Details'),
                                  ),
                                  PopupMenuItem(
                                    value: 'delete',
                                    child: Text('Delete Playlist'),
                                  ),
                                ],
                              ),
                          ],
                        );
                      },
                    ),
                ],
              ),
              body: GlassBackdrop(
                isDark: isdark,
                accentColor: Color(activeColor),
                child: Stack(
                  children: [
                    if (cubit == null)
                      const Center(child: Text('Playlists unavailable'))
                    else
                      BlocConsumer<PlaylistsCubit, PlaylistsState>(
                        bloc: cubit,
                        listenWhen: (prev, curr) =>
                            prev.mutationError != curr.mutationError &&
                            curr.mutationError != null,
                        listener: (context, state) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(state.mutationError!.message),
                            ),
                          );
                          cubit.clearMutationError();
                        },
                        builder: (context, state) {
                          if (state.isDetailLoading &&
                              state.selectedTracks.isEmpty) {
                            return const Center(
                              child: CircularProgressIndicator(),
                            );
                          }
                          if (state.detailStatus ==
                              PlaylistDetailStatus.unauthenticated) {
                            return Center(
                              child: Text(
                                state.detailError?.message ??
                                    'Sign in to view playlist tracks.',
                                style: TextStyle(color: Color(activeColor)),
                              ),
                            );
                          }
                          final active =
                              state.selectedPlaylist?.id == widget.playlistId
                              ? state.selectedPlaylist
                              : state.findPlaylistById(widget.playlistId);
                          final tracks =
                              active?.tracks ?? const <UserPlaylistTrack>[];
                          if (tracks.isEmpty &&
                              (state.detailStatus ==
                                      PlaylistDetailStatus.error ||
                                  state.detailStatus ==
                                      PlaylistDetailStatus.offline)) {
                            return Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    state.detailError?.message ??
                                        'Unable to load playlist.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(color: Color(activeColor)),
                                  ),
                                  const SizedBox(height: 12),
                                  ElevatedButton(
                                    onPressed: () => cubit.loadPlaylistDetail(
                                      widget.playlistId,
                                      forceRefresh: true,
                                    ),
                                    child: const Text('Retry'),
                                  ),
                                ],
                              ),
                            );
                          }
                          if (tracks.isEmpty) {
                            return const Center(
                              child: Text('This playlist has no tracks yet.'),
                            );
                          }

                          return ReorderableListView.builder(
                            padding: const EdgeInsets.only(bottom: 90),
                            itemCount: tracks.length,
                            onReorderItem: (oldIndex, newIndex) {
                              final ids = tracks.map((t) => t.trackId).toList();
                              final moved = ids.removeAt(oldIndex);
                              ids.insert(newIndex, moved);
                              cubit.reorderTrackIds(widget.playlistId, ids);
                            },
                            itemBuilder: (context, index) {
                              final track = tracks[index];
                              final song = track.song;
                              final artists = song.artists
                                  .map((a) => a.name)
                                  .where((n) => n.isNotEmpty)
                                  .join(', ');
                              return Padding(
                                key: ValueKey(
                                  'playlist_track_${track.trackId}',
                                ),
                                padding: const EdgeInsets.all(8),
                                child: Material(
                                  borderRadius: BorderRadius.circular(8),
                                  color: GlassPalette.subtleTint(isdark),
                                  child: ListTile(
                                    leading: Icon(
                                      Icons.drag_handle,
                                      color: Color(activeColor),
                                    ),
                                    title: Text(
                                      _unescape.convert(song.title),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: Color(activeColor),
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    subtitle: Text(
                                      artists.isEmpty
                                          ? (song.album?.title ?? '')
                                          : artists,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    trailing: PopupMenuButton<String>(
                                      tooltip:
                                          'More options for ${_unescape.convert(song.title)}',
                                      onSelected: (action) {
                                        if (action == 'queue') {
                                          cubit.addTrackToQueue(
                                            song,
                                            playlistId: widget.playlistId,
                                          );
                                        } else if (action == 'download') {
                                          handleTrackDownloadAction(
                                            context,
                                            song: song,
                                          );
                                        } else if (action == 'remove') {
                                          cubit.removeTrack(
                                            widget.playlistId,
                                            track.trackId,
                                          );
                                        }
                                      },
                                      itemBuilder: (_) => const [
                                        PopupMenuItem(
                                          value: 'queue',
                                          child: Text('Add to Queue'),
                                        ),
                                        PopupMenuItem(
                                          value: 'download',
                                          child: Text('Download Offline'),
                                        ),
                                        PopupMenuItem(
                                          value: 'remove',
                                          child: Text('Remove from Playlist'),
                                        ),
                                      ],
                                    ),
                                    onTap: () async {
                                      nowplayingdata = tracks
                                          .map(
                                            (t) =>
                                                CatalogItemHelpers.toLegacySong(
                                                  t.song,
                                                ),
                                          )
                                          .toList(growable: false);
                                      _maybeRead<PlayIndex>(
                                        context,
                                      )?.playindex(index);
                                      await cubit.playPlaylist(
                                        playlist: active,
                                        startIndex: index,
                                      );
                                      if (!context.mounted) return;
                                      await Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                          builder: (_) => PlayerPage(
                                            songdata: nowplayingdata,
                                            player: widget.player,
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                ),
                              );
                            },
                          );
                        },
                      ),
                    Align(
                      alignment: const Alignment(0.0, 0.95),
                      child: Miniplayer(
                        player: widget.player,
                        color: Color(activeColor),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}
