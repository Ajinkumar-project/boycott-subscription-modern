import 'package:boycott_subscription/Bloc/bloc_model.dart';
import 'package:boycott_subscription/app/app.dart';
import 'package:boycott_subscription/app/di/injection.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/features/playlists/cubit/playlists_cubit.dart';
import 'package:boycott_subscription/features/playlists/cubit/playlists_state.dart';
import 'package:boycott_subscription/features/playlists/models/playlist_models.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

T? _maybeRead<T extends Object>(BuildContext context) {
  try {
    return context.read<T>();
  } catch (_) {
    return null;
  }
}

/// Opens a create or edit dialog for a user-created playlist.
Future<UserPlaylist?> showCreateOrEditPlaylistDialog(
  BuildContext context, {
  PlaylistsCubit? playlistsCubit,
  UserPlaylist? existingPlaylist,
}) async {
  final cubit =
      playlistsCubit ??
      _maybeRead<PlaylistsCubit>(context) ??
      (sl.isRegistered<PlaylistsCubit>() ? sl<PlaylistsCubit>() : null);
  if (cubit == null) {
    return null;
  }

  final isdark = _maybeRead<Apptheam>(context)?.state ?? false;
  final activeColor = Color(
    _maybeRead<ActiveColor>(context)?.state ?? Colors.pinkAccent.toARGB32(),
  );

  final titleController = TextEditingController(
    text: existingPlaylist?.title ?? '',
  );
  final descriptionController = TextEditingController(
    text: existingPlaylist?.description ?? '',
  );
  var selectedVisibility =
      existingPlaylist?.visibility ?? PlaylistVisibility.private;
  String? validationError;

  final result = await showDialog<UserPlaylist>(
    context: context,
    builder: (dialogContext) {
      return StatefulBuilder(
        builder: (context, setModalState) {
          var isSubmitting = false;
          return AlertDialog(
            backgroundColor: isdark ? bgcolor : Colors.white,
            title: Text(
              existingPlaylist == null ? 'Create Playlist' : 'Edit Playlist',
              style: TextStyle(color: activeColor, fontWeight: FontWeight.bold),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: titleController,
                    autofocus: true,
                    decoration: InputDecoration(
                      labelText: 'Title',
                      errorText: validationError,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: descriptionController,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Description (optional)',
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<PlaylistVisibility>(
                    initialValue: selectedVisibility,
                    dropdownColor: isdark ? Colors.black : Colors.white,
                    decoration: const InputDecoration(labelText: 'Visibility'),
                    items: const [
                      DropdownMenuItem(
                        value: PlaylistVisibility.private,
                        child: Text('Private'),
                      ),
                      DropdownMenuItem(
                        value: PlaylistVisibility.public,
                        child: Text('Public'),
                      ),
                    ],
                    onChanged: (value) {
                      if (value != null) {
                        setModalState(() {
                          selectedVisibility = value;
                        });
                      }
                    },
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: isSubmitting
                    ? null
                    : () async {
                        final title = titleController.text.trim();
                        if (title.isEmpty) {
                          setModalState(() {
                            validationError = 'Playlist title cannot be empty.';
                          });
                          return;
                        }
                        setModalState(() {
                          isSubmitting = true;
                          validationError = null;
                        });
                        final UserPlaylist? saved;
                        if (existingPlaylist == null) {
                          saved = await cubit.createPlaylist(
                            title: title,
                            description: descriptionController.text,
                            visibility: selectedVisibility,
                          );
                        } else {
                          saved = await cubit.updatePlaylist(
                            playlistId: existingPlaylist.id,
                            title: title,
                            description: descriptionController.text.trim(),
                            visibility: selectedVisibility,
                          );
                        }
                        if (!dialogContext.mounted) return;
                        if (saved != null) {
                          Navigator.of(dialogContext).pop(saved);
                        } else {
                          setModalState(() {
                            isSubmitting = false;
                            validationError =
                                cubit.state.mutationError?.message ??
                                'Unable to save playlist.';
                          });
                        }
                      },
                child: Text(existingPlaylist == null ? 'Create' : 'Save'),
              ),
            ],
          );
        },
      );
    },
  );

  titleController.dispose();
  descriptionController.dispose();
  return result;
}

/// Opens a picker dialog allowing the user to add [song] to any existing
/// user-created playlist or create a new one inline.
Future<void> showAddToUserPlaylistDialog(
  BuildContext context, {
  required NormalizedSong song,
  PlaylistsCubit? playlistsCubit,
}) async {
  final cubit =
      playlistsCubit ??
      _maybeRead<PlaylistsCubit>(context) ??
      (sl.isRegistered<PlaylistsCubit>() ? sl<PlaylistsCubit>() : null);
  if (cubit == null) {
    return;
  }

  if (cubit.state.status == PlaylistsStatus.initial) {
    cubit.loadPlaylists();
  }

  final isdark = _maybeRead<Apptheam>(context)?.state ?? false;
  final activeColor = Color(
    _maybeRead<ActiveColor>(context)?.state ?? Colors.pinkAccent.toARGB32(),
  );

  await showDialog<void>(
    context: context,
    builder: (dialogContext) {
      return AlertDialog(
        backgroundColor: isdark ? bgcolor : Colors.white,
        title: Text(
          'Add to Playlist',
          style: TextStyle(color: activeColor, fontWeight: FontWeight.bold),
        ),
        content: SizedBox(
          width: double.maxFinite,
          child: BlocBuilder<PlaylistsCubit, PlaylistsState>(
            bloc: cubit,
            builder: (context, state) {
              if (state.isLoading && !state.hasPlaylists) {
                return const SizedBox(
                  height: 120,
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              if (state.status == PlaylistsStatus.unauthenticated) {
                return const Text('Sign in to add tracks to your playlists.');
              }
              if (state.playlists.isEmpty) {
                return const Text(
                  'No playlists yet. Create one below to add this track.',
                );
              }
              return ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 280),
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: state.playlists.length,
                  itemBuilder: (context, index) {
                    final playlist = state.playlists[index];
                    return ListTile(
                      leading: Icon(Icons.queue_music, color: activeColor),
                      title: Text(
                        playlist.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        '${playlist.trackCount ?? playlist.tracks?.length ?? 0} tracks',
                      ),
                      onTap: () async {
                        final added = await cubit.addTrack(playlist.id, song);
                        if (!dialogContext.mounted) return;
                        Navigator.of(dialogContext).pop();
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                added
                                    ? 'Added to ${playlist.title}'
                                    : (cubit.state.mutationError?.message ??
                                          'Could not add track.'),
                              ),
                            ),
                          );
                        }
                      },
                    );
                  },
                ),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              final created = await showCreateOrEditPlaylistDialog(
                dialogContext,
                playlistsCubit: cubit,
              );
              if (created == null) {
                return;
              }
              final added = await cubit.addTrack(created.id, song);
              if (!dialogContext.mounted) return;
              Navigator.of(dialogContext).pop();
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      added
                          ? 'Added to ${created.title}'
                          : (cubit.state.mutationError?.message ??
                                'Could not add track.'),
                    ),
                  ),
                );
              }
            },
            child: const Text('New Playlist'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Close'),
          ),
        ],
      );
    },
  );
}
