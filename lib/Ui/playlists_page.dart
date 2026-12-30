import 'package:boycott_subscription/Bloc/bloc_model.dart';
import 'package:boycott_subscription/Ui/miniPlayer.dart';
import 'package:boycott_subscription/Ui/playlist_picker_dialog.dart';
import 'package:boycott_subscription/Ui/user_playlist_detail_page.dart';
import 'package:boycott_subscription/Ui/glass_surface.dart';
import 'package:boycott_subscription/app/di/injection.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_cubit.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_state.dart';
import 'package:boycott_subscription/features/playlists/cubit/playlists_cubit.dart';
import 'package:boycott_subscription/features/playlists/cubit/playlists_state.dart';
import 'package:boycott_subscription/features/playlists/models/playlist_models.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';

/// User-created playlists management screen backed by [PlaylistsCubit].
class PlaylistsPage extends StatefulWidget {
  const PlaylistsPage({super.key, required this.player, this.playlistsCubit});

  final AudioPlayer player;
  final PlaylistsCubit? playlistsCubit;

  @override
  State<PlaylistsPage> createState() => _PlaylistsPageState();
}

class _PlaylistsPageState extends State<PlaylistsPage> {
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
      _playlistsCubit?.loadPlaylists();
    }
  }

  Future<void> _confirmDelete(
    BuildContext context,
    PlaylistsCubit cubit,
    UserPlaylist playlist,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete Playlist'),
        content: Text('Delete "${playlist.title}"?'),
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
      await cubit.deletePlaylist(playlist.id);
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
                title: Text(
                  'My Playlists',
                  style: TextStyle(
                    color: Color(activeColor),
                    fontWeight: FontWeight.bold,
                    fontSize: 22,
                  ),
                ),
                actions: [
                  if (cubit != null)
                    IconButton(
                      tooltip: 'Create Playlist',
                      onPressed: () => showCreateOrEditPlaylistDialog(
                        context,
                        playlistsCubit: cubit,
                      ),
                      icon: Icon(Icons.add, color: Color(activeColor)),
                    ),
                ],
              ),
              body: GlassBackdrop(
                isDark: isdark,
                accentColor: Color(activeColor),
                child: Stack(
                  children: [
                    if (cubit == null)
                      const Center(child: Text('Playlists service unavailable'))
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
                          if (state.status == PlaylistsStatus.unauthenticated) {
                            return Center(
                              child: Padding(
                                padding: const EdgeInsets.all(24),
                                child: Text(
                                  state.error?.message ??
                                      'Sign in to view and manage your playlists.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(color: Color(activeColor)),
                                ),
                              ),
                            );
                          }
                          if (state.isLoading && !state.hasPlaylists) {
                            return const Center(
                              child: CircularProgressIndicator(),
                            );
                          }
                          if (!state.hasPlaylists &&
                              (state.status == PlaylistsStatus.error ||
                                  state.status == PlaylistsStatus.offline)) {
                            return Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    state.error?.message ??
                                        'Unable to load playlists.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(color: Color(activeColor)),
                                  ),
                                  const SizedBox(height: 12),
                                  ElevatedButton(
                                    onPressed: () => cubit.refresh(),
                                    child: const Text('Retry'),
                                  ),
                                ],
                              ),
                            );
                          }
                          if (state.playlists.isEmpty) {
                            return Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Text('No playlists created yet'),
                                  const SizedBox(height: 12),
                                  ElevatedButton(
                                    onPressed: () =>
                                        showCreateOrEditPlaylistDialog(
                                          context,
                                          playlistsCubit: cubit,
                                        ),
                                    child: const Text('Create Playlist'),
                                  ),
                                ],
                              ),
                            );
                          }

                          return ListView.builder(
                            padding: const EdgeInsets.only(bottom: 90),
                            itemCount: state.playlists.length,
                            itemBuilder: (context, index) {
                              final playlist = state.playlists[index];
                              final trackCount =
                                  playlist.trackCount ??
                                  playlist.tracks?.length ??
                                  0;
                              final visibilityLabel =
                                  playlist.visibility ==
                                      PlaylistVisibility.public
                                  ? 'Public'
                                  : 'Private';
                              return Padding(
                                padding: const EdgeInsets.all(8),
                                child: Material(
                                  borderRadius: BorderRadius.circular(8),
                                  color: GlassPalette.subtleTint(isdark),
                                  child: ListTile(
                                    leading: Icon(
                                      Icons.queue_music,
                                      color: Color(activeColor),
                                      size: 34,
                                    ),
                                    title: Text(
                                      playlist.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: Color(activeColor),
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    subtitle: Text(
                                      '$trackCount tracks • $visibilityLabel',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    trailing: PopupMenuButton<String>(
                                      tooltip:
                                          'More options for ${playlist.title}',
                                      onSelected: (action) async {
                                        if (action == 'edit') {
                                          await showCreateOrEditPlaylistDialog(
                                            context,
                                            playlistsCubit: cubit,
                                            existingPlaylist: playlist,
                                          );
                                        } else if (action == 'delete') {
                                          await _confirmDelete(
                                            context,
                                            cubit,
                                            playlist,
                                          );
                                        }
                                      },
                                      itemBuilder: (_) => const [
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
                                    onTap: () {
                                      Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                          builder: (_) =>
                                              UserPlaylistDetailPage(
                                                playlistId: playlist.id,
                                                player: widget.player,
                                                initialPlaylist: playlist,
                                                playlistsCubit: cubit,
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
