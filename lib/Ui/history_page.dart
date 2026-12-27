import 'package:boycott_subscription/Bloc/bloc_model.dart';
import 'package:boycott_subscription/Song_Data/playingSong.dart';
import 'package:boycott_subscription/Ui/download_quality_dialog.dart';
import 'package:boycott_subscription/Ui/miniPlayer.dart';
import 'package:boycott_subscription/Ui/player_page.dart';
import 'package:boycott_subscription/Ui/playlist_picker_dialog.dart';
import 'package:boycott_subscription/app/app.dart';
import 'package:boycott_subscription/app/di/injection.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_cubit.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_state.dart';
import 'package:boycott_subscription/features/catalog/utils/catalog_item_helpers.dart';
import 'package:boycott_subscription/features/history/cubit/history_cubit.dart';
import 'package:boycott_subscription/features/history/cubit/history_state.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:html_unescape/html_unescape.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';

/// Qualified listening history screen backed by [HistoryCubit] and
/// [PlayerBloc].
class HistoryPage extends StatefulWidget {
  const HistoryPage({super.key, required this.player, this.historyCubit});

  final AudioPlayer player;
  final HistoryCubit? historyCubit;

  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  final HtmlUnescape _unescape = HtmlUnescape();
  HistoryCubit? _historyCubit;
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

    _historyCubit =
        widget.historyCubit ??
        _maybeRead<HistoryCubit>(context) ??
        (sl.isRegistered<HistoryCubit>() ? sl<HistoryCubit>() : null);
    final authCubit =
        _maybeRead<AuthCubit>(context) ??
        (sl.isRegistered<AuthCubit>() ? sl<AuthCubit>() : null);
    if (authCubit?.state is! AuthUnauthenticated) {
      _historyCubit?.loadHistory();
    }
  }

  Future<void> _confirmAndClear(
    BuildContext context,
    HistoryCubit cubit,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Clear Listening History'),
        content: const Text(
          'Remove all listening history entries from your account?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      final res = await cubit.clearHistory();
      if (res != null && res.cleared && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Listening history cleared')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cubit = _historyCubit;
    return BlocBuilder<ActiveColor, int>(
      builder: (context, activeColor) {
        return BlocBuilder<Apptheam, bool>(
          builder: (context, isdark) {
            return Scaffold(
              backgroundColor: isdark ? bgcolor : Colors.white,
              appBar: AppBar(
                backgroundColor: isdark ? bgcolor : Colors.white,
                title: Text(
                  'Listening History',
                  style: TextStyle(
                    color: Color(activeColor),
                    fontWeight: FontWeight.bold,
                    fontSize: 22,
                  ),
                ),
                actions: [
                  if (cubit != null)
                    BlocBuilder<HistoryCubit, HistoryState>(
                      bloc: cubit,
                      builder: (context, state) {
                        return Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'Refresh History',
                              onPressed: () => cubit.refresh(),
                              icon: Icon(
                                Icons.refresh,
                                color: Color(activeColor),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Clear History',
                              onPressed: state.hasEntries && !state.isClearing
                                  ? () => _confirmAndClear(context, cubit)
                                  : null,
                              icon: Icon(
                                Icons.delete_sweep_outlined,
                                color: Color(activeColor),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                ],
              ),
              body: Stack(
                children: [
                  if (cubit == null)
                    const Center(child: Text('History service unavailable'))
                  else
                    BlocConsumer<HistoryCubit, HistoryState>(
                      bloc: cubit,
                      listenWhen: (prev, curr) =>
                          prev.mutationError != curr.mutationError &&
                          curr.mutationError != null,
                      listener: (context, state) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(state.mutationError!.message)),
                        );
                        cubit.clearMutationError();
                      },
                      builder: (context, state) {
                        if (state.status == HistoryStatus.unauthenticated) {
                          return Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Text(
                                state.error?.message ??
                                    'Sign in to view your listening history.',
                                textAlign: TextAlign.center,
                                style: TextStyle(color: Color(activeColor)),
                              ),
                            ),
                          );
                        }
                        if (state.isLoading && !state.hasEntries) {
                          return const Center(
                            child: CircularProgressIndicator(),
                          );
                        }
                        if (!state.hasEntries &&
                            (state.status == HistoryStatus.error ||
                                state.status == HistoryStatus.offline)) {
                          return Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  state.error?.message ??
                                      'Unable to load listening history.',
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

                        return ListView(
                          padding: const EdgeInsets.only(bottom: 90),
                          children: [
                            if (state.isRecordingPaused)
                              Padding(
                                padding: const EdgeInsets.all(12),
                                child: Material(
                                  borderRadius: BorderRadius.circular(8),
                                  color: isdark
                                      ? Colors.white12
                                      : Colors.purple[50],
                                  child: Padding(
                                    padding: const EdgeInsets.all(12),
                                    child: Row(
                                      children: [
                                        Icon(
                                          Icons.visibility_off_outlined,
                                          color: Color(activeColor),
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Text(
                                            state.privateListeningMode == true
                                                ? 'Private listening mode is enabled. New plays will not be recorded.'
                                                : 'Listening history recording is currently paused by your account settings.',
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            if (state.entries.isEmpty)
                              const Padding(
                                padding: EdgeInsets.symmetric(vertical: 48),
                                child: Center(
                                  child: Text('No recently played tracks yet'),
                                ),
                              )
                            else
                              ...List.generate(state.entries.length, (index) {
                                final entry = state.entries[index];
                                final song = entry.song;
                                final artists = song.artists
                                    .map((a) => a.name)
                                    .where((n) => n.isNotEmpty)
                                    .join(', ');
                                return Padding(
                                  padding: const EdgeInsets.all(8),
                                  child: Material(
                                    borderRadius: BorderRadius.circular(8),
                                    color: isdark
                                        ? Colors.white10
                                        : Colors.purple[50],
                                    child: ListTile(
                                      leading: Icon(
                                        Icons.history,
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
                                            cubit.addToQueue(song);
                                          } else if (action == 'playlist') {
                                            showAddToUserPlaylistDialog(
                                              context,
                                              song: song,
                                            );
                                          } else if (action == 'download') {
                                            handleTrackDownloadAction(
                                              context,
                                              song: song,
                                            );
                                          }
                                        },
                                        itemBuilder: (_) => const [
                                          PopupMenuItem(
                                            value: 'queue',
                                            child: Text('Add to Queue'),
                                          ),
                                          PopupMenuItem(
                                            value: 'playlist',
                                            child: Text('Add to Playlist'),
                                          ),
                                          PopupMenuItem(
                                            value: 'download',
                                            child: Text('Download Offline'),
                                          ),
                                        ],
                                      ),
                                      onTap: () {
                                        nowplayingdata = state.entries
                                            .map(
                                              (e) =>
                                                  CatalogItemHelpers.toLegacySong(
                                                    e.song,
                                                  ),
                                            )
                                            .toList(growable: false);
                                        _maybeRead<PlayIndex>(
                                          context,
                                        )?.playindex(index);
                                        cubit.playAllFrom(index);
                                        Navigator.push(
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
                              }),
                          ],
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
            );
          },
        );
      },
    );
  }
}
