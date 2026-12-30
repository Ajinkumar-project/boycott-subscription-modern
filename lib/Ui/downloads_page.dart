import 'package:boycott_subscription/Bloc/bloc_model.dart';
import 'package:boycott_subscription/Song_Data/playingSong.dart';
import 'package:boycott_subscription/Ui/miniPlayer.dart';
import 'package:boycott_subscription/Ui/player_page.dart';
import 'package:boycott_subscription/Ui/glass_surface.dart';
import 'package:boycott_subscription/app/app.dart';
import 'package:boycott_subscription/app/di/injection.dart';
import 'package:boycott_subscription/core/storage/offline_media_storage.dart';
import 'package:boycott_subscription/features/catalog/utils/catalog_item_helpers.dart';
import 'package:boycott_subscription/features/downloads/cubit/downloads_cubit.dart';
import 'package:boycott_subscription/features/downloads/cubit/downloads_state.dart';
import 'package:boycott_subscription/features/playback/models/queue_item.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:html_unescape/html_unescape.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';

/// Offline Library & Device Downloads screen backed by [DownloadsCubit].
///
/// Manages queued/active/failed/cancelled device downloads, displays total local
/// storage usage, warns transparently about browser IndexedDB origin-scoped
/// storage when running on Web, and supports offline playback, queue dispatch,
/// renaming, and permanent media deletion.
class DownloadsPage extends StatefulWidget {
  const DownloadsPage({super.key, required this.player, this.downloadsCubit});

  final AudioPlayer player;
  final DownloadsCubit? downloadsCubit;

  @override
  State<DownloadsPage> createState() => _DownloadsPageState();
}

class _DownloadsPageState extends State<DownloadsPage> {
  final HtmlUnescape _unescape = HtmlUnescape();
  DownloadsCubit? _downloadsCubit;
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

    _downloadsCubit =
        widget.downloadsCubit ??
        _maybeRead<DownloadsCubit>(context) ??
        (sl.isRegistered<DownloadsCubit>() ? sl<DownloadsCubit>() : null);
    _downloadsCubit?.loadOfflineLibrary(forceRefresh: true);
  }

  static String formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  static String? formatDuration(int? seconds) {
    if (seconds == null || seconds <= 0) return null;
    final mins = seconds ~/ 60;
    final secs = (seconds % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  Future<void> _showRenameDialog(
    BuildContext context,
    DownloadsCubit cubit,
    OfflineTrackRecord record,
    Color activeColor,
    bool isDark,
  ) async {
    final renamed = await showDialog<bool>(
      context: context,
      builder: (_) => _RenameTrackDialog(
        cubit: cubit,
        record: record,
        activeColor: activeColor,
        isDark: isDark,
      ),
    );

    if (renamed == true && context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Offline track renamed')));
    }
  }

  Future<void> _confirmAndDelete(
    BuildContext context,
    DownloadsCubit cubit,
    OfflineTrackRecord record,
    Color activeColor,
    bool isDark,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: isDark ? bgcolor : Colors.white,
        title: Text(
          'Delete Offline Track',
          style: TextStyle(color: activeColor, fontWeight: FontWeight.bold),
        ),
        content: Text(
          'Remove "${_unescape.convert(record.title)}" (${formatBytes(record.fileSizeBytes)}) and its local lyrics from device storage?',
        ),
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
      final deleted = await cubit.deleteOfflineTrack(record.providerId);
      if (deleted && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Deleted "${_unescape.convert(record.title)}" from offline storage',
            ),
          ),
        );
      }
    }
  }

  Widget _buildTrackArtwork(String? url, Color activeColor) {
    final trimmed = url?.trim() ?? '';
    if (trimmed.isEmpty) {
      return Container(
        width: 52,
        height: 52,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          color: activeColor.withValues(alpha: 0.15),
        ),
        child: Icon(Icons.music_note, color: activeColor),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadiusGeometry.circular(8),
      child: Image.network(
        trimmed,
        width: 52,
        height: 52,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => Container(
          width: 52,
          height: 52,
          color: activeColor.withValues(alpha: 0.15),
          child: Icon(Icons.music_note, color: activeColor),
        ),
      ),
    );
  }

  static bool _hasExportableLrc(OfflineTrackRecord record) {
    final location = record.lyricsLocation?.trim() ?? '';
    if (location.isEmpty) {
      return false;
    }
    return record.lyricsFormat == OfflineLyricsFormat.lrc ||
        location.toLowerCase().endsWith('.lrc');
  }

  Future<void> _exportSingleTrack(
    BuildContext context,
    DownloadsCubit cubit,
    OfflineTrackRecord record,
  ) async {
    final result = await cubit.exportOfflineTrack(record);
    if (!context.mounted || result == null) {
      return;
    }
    final message = result.alreadyExported
        ? 'Already exported to ${result.audioRelativePath}/${result.audioFilename}'
        : result.lyricsExported
        ? 'Exported ${result.audioFilename} and ${result.lyricsFilename} to ${result.audioRelativePath}'
        : 'Exported ${result.audioFilename} to ${result.audioRelativePath}';
    final suffix = result.lyricsWarning != null
        ? ' (${result.lyricsWarning})'
        : '';
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('$message$suffix')));
  }

  Future<void> _exportTrackToUserFolder(
    BuildContext context,
    DownloadsCubit cubit,
    OfflineTrackRecord record,
  ) async {
    final result = await cubit.exportOfflineTrackToUserFolder(record);
    if (!context.mounted || result == null) {
      return;
    }
    if (result.cancelled) {
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(const SnackBar(content: Text('Export cancelled.')));
      return;
    }
    final destination = result.audioRelativePath;
    final message = result.alreadyExported
        ? result.lyricsExported
              ? 'Already saved in $destination: ${result.audioFilename} (lyrics: ${result.lyricsFilename})'
              : 'Already saved in $destination: ${result.audioFilename}'
        : result.lyricsExported
        ? 'Saved ${result.audioFilename} and ${result.lyricsFilename} to $destination'
        : 'Saved ${result.audioFilename} to $destination';
    final suffix = result.lyricsWarning != null
        ? ' (${result.lyricsWarning})'
        : '';
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text('$message$suffix')));
  }

  Future<void> _exportLyricsToUserFolder(
    BuildContext context,
    DownloadsCubit cubit,
    OfflineTrackRecord record,
  ) async {
    final result = await cubit.exportOfflineLyricsToUserFolder(record);
    if (!context.mounted || result == null) {
      return;
    }
    if (result.cancelled) {
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          const SnackBar(content: Text('Lyrics export cancelled.')),
        );
      return;
    }
    final lyricsName = result.lyricsFilename ?? 'lyrics.lrc';
    final destination = result.lyricsRelativePath ?? result.audioRelativePath;
    final message = result.alreadyExported
        ? 'Already saved in $destination: $lyricsName'
        : 'Saved $lyricsName to $destination';
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _exportAllTracks(
    BuildContext context,
    DownloadsCubit cubit,
  ) async {
    final summary = await cubit.exportAllOfflineTracks();
    if (!context.mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Export complete: ${summary.exported} exported, '
          '${summary.skipped} already present, ${summary.failed} failed',
        ),
      ),
    );
  }

  void _openPlayerForTrack(
    BuildContext context,
    DownloadsCubit cubit,
    List<OfflineTrackRecord> allTracks,
    int index,
  ) {
    final record = allTracks[index];
    nowplayingdata = allTracks
        .map(
          (item) => CatalogItemHelpers.toLegacySong(
            QueueItem.fromOfflineRecord(item).song,
          ),
        )
        .toList(growable: false);
    _maybeRead<PlayIndex>(context)?.playindex(index);
    cubit.playTrack(record, tracks: allTracks, index: index);
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) =>
            PlayerPage(songdata: nowplayingdata, player: widget.player),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cubit = _downloadsCubit;
    return BlocBuilder<ActiveColor, int>(
      builder: (context, activeColor) {
        final color = Color(activeColor);
        return BlocBuilder<Apptheam, bool>(
          builder: (context, isDark) {
            return Scaffold(
              backgroundColor: Colors.transparent,
              appBar: AppBar(
                backgroundColor: Colors.transparent,
                flexibleSpace: GlassAppBarBackground(isDark: isDark),
                title: Text(
                  'Offline Library',
                  style: TextStyle(
                    color: color,
                    fontWeight: FontWeight.bold,
                    fontSize: 22,
                  ),
                ),
                actions: [
                  if (cubit != null)
                    BlocBuilder<DownloadsCubit, DownloadsState>(
                      bloc: cubit,
                      builder: (context, state) {
                        return Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (state.supportsPublicExport &&
                                state.hasOfflineTracks)
                              IconButton(
                                tooltip: 'Export All to Music/Boycott Sub',
                                onPressed: () =>
                                    _exportAllTracks(context, cubit),
                                icon: Icon(
                                  Icons.drive_file_move_outlined,
                                  color: color,
                                ),
                              ),
                            if (state.hasOfflineTracks)
                              IconButton(
                                tooltip: 'Play All Offline',
                                onPressed: () {
                                  nowplayingdata = state.offlineTracks
                                      .map(
                                        (item) =>
                                            CatalogItemHelpers.toLegacySong(
                                              QueueItem.fromOfflineRecord(
                                                item,
                                              ).song,
                                            ),
                                      )
                                      .toList(growable: false);
                                  _maybeRead<PlayIndex>(context)?.playindex(0);
                                  cubit.playAll();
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
                                icon: Icon(
                                  Icons.play_arrow_rounded,
                                  color: color,
                                ),
                              ),
                            IconButton(
                              tooltip: 'Refresh Offline Library',
                              onPressed: () =>
                                  cubit.loadOfflineLibrary(forceRefresh: true),
                              icon: Icon(Icons.refresh, color: color),
                            ),
                          ],
                        );
                      },
                    ),
                ],
              ),
              body: GlassBackdrop(
                isDark: isDark,
                accentColor: color,
                child: Stack(
                  children: [
                    if (cubit == null)
                      const Center(
                        child: Text('Offline library service unavailable'),
                      )
                    else
                      BlocConsumer<DownloadsCubit, DownloadsState>(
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
                          if (!state.isSupported) {
                            return Center(
                              child: Padding(
                                padding: const EdgeInsets.all(24),
                                child: Text(
                                  'Offline downloads are not supported on this platform.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(color: color),
                                ),
                              ),
                            );
                          }

                          if (state.isLoading && !state.hasOfflineTracks) {
                            return const Center(
                              child: CircularProgressIndicator(),
                            );
                          }

                          if (state.status == DownloadsLibraryStatus.error &&
                              !state.hasOfflineTracks) {
                            return Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    state.error?.message ??
                                        'Unable to read offline storage.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(color: color),
                                  ),
                                  const SizedBox(height: 12),
                                  ElevatedButton(
                                    onPressed: () => cubit.loadOfflineLibrary(
                                      forceRefresh: true,
                                    ),
                                    child: const Text('Retry'),
                                  ),
                                ],
                              ),
                            );
                          }

                          final transfers = state.transferTasks;
                          final tracks = state.offlineTracks;

                          return ListView(
                            padding: const EdgeInsets.only(bottom: 96),
                            children: [
                              if (!state.hasNativeFilesystemGuarantees)
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    12,
                                    10,
                                    12,
                                    4,
                                  ),
                                  child: Material(
                                    borderRadius: BorderRadius.circular(8),
                                    color: GlassPalette.subtleTint(isDark),
                                    child: Padding(
                                      padding: const EdgeInsets.all(12),
                                      child: Row(
                                        children: [
                                          Icon(
                                            Icons.info_outline,
                                            color: color,
                                          ),
                                          const SizedBox(width: 12),
                                          const Expanded(
                                            child: Text(
                                              'Browser IndexedDB offline storage is origin-scoped and subject to browser quota or eviction policies.',
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  12,
                                  10,
                                  12,
                                  8,
                                ),
                                child: Material(
                                  borderRadius: BorderRadius.circular(8),
                                  color: GlassPalette.subtleTint(isDark),
                                  child: Padding(
                                    padding: const EdgeInsets.all(14),
                                    child: Row(
                                      children: [
                                        Icon(
                                          Icons.download_for_offline_rounded,
                                          color: color,
                                          size: 30,
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                '${tracks.length} ${tracks.length == 1 ? 'track' : 'tracks'} saved',
                                                style: TextStyle(
                                                  color: color,
                                                  fontWeight: FontWeight.bold,
                                                  fontSize: 16,
                                                ),
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                'Storage used: ${formatBytes(state.totalSizeBytes)}'
                                                '${state.hasActiveTasks ? ' • ${state.activeTasks.length} active' : ''}',
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              if (transfers.isNotEmpty) ...[
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    16,
                                    12,
                                    16,
                                    4,
                                  ),
                                  child: Text(
                                    'Downloads Queue',
                                    style: TextStyle(
                                      color: color,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 18,
                                    ),
                                  ),
                                ),
                                ...transfers.map(
                                  (task) => _buildTransferTile(
                                    context,
                                    cubit,
                                    task,
                                    color,
                                    isDark,
                                  ),
                                ),
                              ],
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  12,
                                  16,
                                  4,
                                ),
                                child: Text(
                                  'Saved Offline Tracks',
                                  style: TextStyle(
                                    color: color,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 18,
                                  ),
                                ),
                              ),
                              if (tracks.isEmpty)
                                const Padding(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: 24,
                                    vertical: 40,
                                  ),
                                  child: Column(
                                    children: [
                                      Icon(
                                        Icons.download_for_offline_outlined,
                                        size: 48,
                                      ),
                                      SizedBox(height: 12),
                                      Text(
                                        'No offline tracks saved yet',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w600,
                                          fontSize: 16,
                                        ),
                                      ),
                                      SizedBox(height: 6),
                                      Text(
                                        'Use Download on any track to save audio and synced lyrics for offline playback.',
                                        textAlign: TextAlign.center,
                                      ),
                                    ],
                                  ),
                                )
                              else
                                ...List.generate(tracks.length, (index) {
                                  final record = tracks[index];
                                  final isBusy =
                                      state.isStorageBusy(record.providerId) ||
                                      state.isExportBusy(record.providerId);
                                  final subtitleParts = <String>[
                                    if (record.artist != null &&
                                        record.artist!.trim().isNotEmpty)
                                      record.artist!.trim(),
                                    if (formatDuration(
                                          record.durationSeconds,
                                        ) !=
                                        null)
                                      formatDuration(record.durationSeconds)!,
                                    formatBytes(record.fileSizeBytes),
                                    if (record.quality != null &&
                                        record.quality!.trim().isNotEmpty)
                                      '${record.quality} kbps',
                                    if (record.lyricsLocation != null)
                                      _hasExportableLrc(record)
                                          ? 'Lyrics (.lrc)'
                                          : 'Lyrics',
                                    if (record.isExportedToPublicStorage)
                                      'Exported',
                                    if (state.activeUserId != null &&
                                        record.ownerUserId != null &&
                                        record.ownerUserId!.isNotEmpty &&
                                        record.ownerUserId !=
                                            state.activeUserId)
                                      'Other account',
                                  ];

                                  return Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 5,
                                    ),
                                    child: Material(
                                      borderRadius: BorderRadius.circular(8),
                                      color: GlassPalette.subtleTint(isDark),
                                      child: ListTile(
                                        leading: _buildTrackArtwork(
                                          record.artworkUrl,
                                          color,
                                        ),
                                        title: Text(
                                          _unescape.convert(record.title),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: color,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                        subtitle: Text(
                                          subtitleParts.join(' • '),
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        trailing: isBusy
                                            ? const SizedBox(
                                                width: 24,
                                                height: 24,
                                                child:
                                                    CircularProgressIndicator(
                                                      strokeWidth: 2,
                                                    ),
                                              )
                                            : PopupMenuButton<String>(
                                                tooltip:
                                                    'More options for ${_unescape.convert(record.title)}',
                                                onSelected: (action) {
                                                  if (action == 'play') {
                                                    _openPlayerForTrack(
                                                      context,
                                                      cubit,
                                                      tracks,
                                                      index,
                                                    );
                                                  } else if (action ==
                                                      'queue') {
                                                    cubit.addToQueue(record);
                                                    ScaffoldMessenger.of(
                                                      context,
                                                    ).showSnackBar(
                                                      SnackBar(
                                                        content: Text(
                                                          'Added "${_unescape.convert(record.title)}" to queue',
                                                        ),
                                                      ),
                                                    );
                                                  } else if (action ==
                                                      'export') {
                                                    _exportSingleTrack(
                                                      context,
                                                      cubit,
                                                      record,
                                                    );
                                                  } else if (action ==
                                                      'export_saf') {
                                                    _exportTrackToUserFolder(
                                                      context,
                                                      cubit,
                                                      record,
                                                    );
                                                  } else if (action ==
                                                      'export_lyrics') {
                                                    _exportLyricsToUserFolder(
                                                      context,
                                                      cubit,
                                                      record,
                                                    );
                                                  } else if (action ==
                                                      'rename') {
                                                    _showRenameDialog(
                                                      context,
                                                      cubit,
                                                      record,
                                                      color,
                                                      isDark,
                                                    );
                                                  } else if (action ==
                                                      'delete') {
                                                    _confirmAndDelete(
                                                      context,
                                                      cubit,
                                                      record,
                                                      color,
                                                      isDark,
                                                    );
                                                  }
                                                },
                                                itemBuilder: (_) {
                                                  final hasLrc =
                                                      _hasExportableLrc(record);
                                                  return [
                                                    const PopupMenuItem(
                                                      value: 'play',
                                                      child: Text('Play'),
                                                    ),
                                                    const PopupMenuItem(
                                                      value: 'queue',
                                                      child: Text(
                                                        'Add to Queue',
                                                      ),
                                                    ),
                                                    if (state
                                                        .supportsPublicExport)
                                                      PopupMenuItem(
                                                        value: 'export',
                                                        child: Text(
                                                          record.isExportedToPublicStorage
                                                              ? 'Verify Music/Boycott Sub Export'
                                                              : hasLrc
                                                              ? 'Export to Music/Boycott Sub (+ .lrc)'
                                                              : 'Export to Music/Boycott Sub',
                                                        ),
                                                      ),
                                                    if (state
                                                        .supportsCustomExportPicker)
                                                      PopupMenuItem(
                                                        value: 'export_saf',
                                                        child: Text(
                                                          hasLrc
                                                              ? 'Save to Folder (+ .lrc)'
                                                              : 'Save to Folder (Choose Location)',
                                                        ),
                                                      ),
                                                    if (state
                                                        .supportsCustomExportPicker)
                                                      PopupMenuItem(
                                                        value: 'export_lyrics',
                                                        enabled: hasLrc,
                                                        child: Text(
                                                          hasLrc
                                                              ? 'Export Lyrics (.lrc)'
                                                              : 'No .lrc Lyrics Available',
                                                        ),
                                                      ),
                                                    const PopupMenuItem(
                                                      value: 'rename',
                                                      child: Text('Rename'),
                                                    ),
                                                    const PopupMenuItem(
                                                      value: 'delete',
                                                      child: Text('Delete'),
                                                    ),
                                                  ];
                                                },
                                              ),
                                        onTap: isBusy
                                            ? null
                                            : () => _openPlayerForTrack(
                                                context,
                                                cubit,
                                                tracks,
                                                index,
                                              ),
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
                      child: Miniplayer(player: widget.player, color: color),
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

  Widget _buildTransferTile(
    BuildContext context,
    DownloadsCubit cubit,
    DownloadTask task,
    Color color,
    bool isDark,
  ) {
    final String statusLabel;
    switch (task.status) {
      case DownloadTaskStatus.queued:
        statusLabel = 'Queued';
      case DownloadTaskStatus.downloading:
        statusLabel = task.progress != null
            ? 'Downloading ${(task.progress! * 100).round()}%'
            : 'Downloading...';
      case DownloadTaskStatus.failed:
        statusLabel = task.error?.message ?? 'Download failed';
      case DownloadTaskStatus.cancelled:
        statusLabel = 'Cancelled';
      case DownloadTaskStatus.completed:
        statusLabel = 'Downloaded';
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      child: Material(
        borderRadius: BorderRadius.circular(8),
        color: GlassPalette.subtleTint(isDark),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: _buildTrackArtwork(task.artworkUrl, color),
                title: Text(
                  _unescape.convert(task.title),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: color, fontWeight: FontWeight.bold),
                ),
                subtitle: Text(
                  task.artistDisplay.isNotEmpty
                      ? '${task.artistDisplay} • $statusLabel'
                      : statusLabel,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: task.isActive
                    ? IconButton(
                        tooltip: 'Cancel download',
                        onPressed: () => cubit.cancelDownload(task.providerId),
                        icon: const Icon(Icons.close),
                      )
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'Retry download',
                            onPressed: () =>
                                cubit.retryDownload(task.providerId),
                            icon: Icon(Icons.refresh, color: color),
                          ),
                          IconButton(
                            tooltip: 'Dismiss',
                            onPressed: () => cubit.dismissTask(task.providerId),
                            icon: const Icon(Icons.clear),
                          ),
                        ],
                      ),
              ),
              if (task.isDownloading)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: LinearProgressIndicator(
                    value: task.progress,
                    color: color,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RenameTrackDialog extends StatefulWidget {
  const _RenameTrackDialog({
    required this.cubit,
    required this.record,
    required this.activeColor,
    required this.isDark,
  });

  final DownloadsCubit cubit;
  final OfflineTrackRecord record;
  final Color activeColor;
  final bool isDark;

  @override
  State<_RenameTrackDialog> createState() => _RenameTrackDialogState();
}

class _RenameTrackDialogState extends State<_RenameTrackDialog> {
  late final TextEditingController _controller;
  bool _isSaving = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(
      text: HtmlUnescape().convert(widget.record.title),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isSaving) {
      return;
    }
    final nextTitle = _controller.text.trim();
    if (nextTitle.isEmpty) {
      setState(() {
        _errorText = 'Track title must not be empty.';
      });
      return;
    }

    setState(() {
      _isSaving = true;
      _errorText = null;
    });

    final ok = await widget.cubit.renameOfflineTrack(
      widget.record.providerId,
      nextTitle,
    );
    if (!mounted) {
      return;
    }
    if (ok) {
      Navigator.of(context).pop(true);
    } else {
      setState(() {
        _isSaving = false;
        _errorText =
            widget.cubit.state.mutationError?.message ??
            'Unable to rename offline track.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: widget.isDark ? bgcolor : Colors.white,
      title: Text(
        'Rename Offline Track',
        style: TextStyle(
          color: widget.activeColor,
          fontWeight: FontWeight.bold,
        ),
      ),
      content: TextField(
        controller: _controller,
        autofocus: true,
        enabled: !_isSaving,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _submit(),
        decoration: InputDecoration(
          labelText: 'Track title',
          errorText: _errorText,
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: _isSaving ? null : _submit,
          child: _isSaving
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Save'),
        ),
      ],
    );
  }
}
