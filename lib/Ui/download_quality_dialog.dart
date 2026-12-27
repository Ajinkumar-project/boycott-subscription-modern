import 'package:boycott_subscription/Bloc/bloc_model.dart';
import 'package:boycott_subscription/app/app.dart';
import 'package:boycott_subscription/app/di/injection.dart';
import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/features/account/models/user_preferences.dart';
import 'package:boycott_subscription/features/downloads/cubit/downloads_cubit.dart';
import 'package:boycott_subscription/features/downloads/cubit/downloads_state.dart';
import 'package:boycott_subscription/features/downloads/models/download_models.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:html_unescape/html_unescape.dart';
import 'package:material_ui/material_ui.dart';

T? _maybeRead<T extends Object>(BuildContext context) {
  try {
    return context.read<T>();
  } catch (_) {
    return null;
  }
}

/// Formats a [PlaybackQuality] option cleanly for user selection.
String formatDownloadQualityLabel(
  PlaybackQuality quality, {
  PlaybackQuality? recommended,
}) {
  final base = switch (quality) {
    PlaybackQuality.auto => 'Auto (Recommended)',
    PlaybackQuality.kbps96 => '96 kbps (Data Saver)',
    PlaybackQuality.kbps160 => '160 kbps (Balanced)',
    PlaybackQuality.kbps320 => '320 kbps (High Quality)',
  };
  if (recommended != null &&
      recommended == quality &&
      quality != PlaybackQuality.auto) {
    return '$base • Best match';
  }
  return base;
}

/// Handles a "Download" trigger on any normalized song row: checks whether the
/// track is already saved or active in [DownloadsCubit] and otherwise opens
/// [showDownloadQualityDialog].
Future<void> handleTrackDownloadAction(
  BuildContext context, {
  required NormalizedSong song,
  DownloadsCubit? downloadsCubit,
}) async {
  final cubit =
      downloadsCubit ??
      _maybeRead<DownloadsCubit>(context) ??
      (sl.isRegistered<DownloadsCubit>() ? sl<DownloadsCubit>() : null);
  if (cubit == null) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Offline downloads are unavailable.')),
      );
    }
    return;
  }

  final providerId = song.effectiveProviderId;
  if (cubit.state.isTrackDownloaded(providerId)) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Track is already saved for offline playback.'),
        ),
      );
    }
    return;
  }

  final existingTask = cubit.state.taskForTrack(providerId);
  if (existingTask != null && existingTask.isActive) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Download is already in progress.')),
      );
    }
    return;
  }

  await showDownloadQualityDialog(context, song: song, downloadsCubit: cubit);
}

/// Shows a dialog resolving backend download permissions / available qualities
/// via `POST /api/downloads/resolve/` and allowing the user to pick an audio
/// quality before starting the offline download.
Future<void> showDownloadQualityDialog(
  BuildContext context, {
  required NormalizedSong song,
  DownloadsCubit? downloadsCubit,
  PlaybackQuality? initialQuality,
}) async {
  final cubit =
      downloadsCubit ??
      _maybeRead<DownloadsCubit>(context) ??
      (sl.isRegistered<DownloadsCubit>() ? sl<DownloadsCubit>() : null);
  if (cubit == null) {
    return;
  }

  final isdark = _maybeRead<Apptheam>(context)?.state ?? false;
  final activeColor = Color(
    _maybeRead<ActiveColor>(context)?.state ?? Colors.pinkAccent.toARGB32(),
  );
  final unescape = HtmlUnescape();
  final displayTitle = unescape.convert(song.title);

  await showDialog<void>(
    context: context,
    builder: (dialogContext) {
      return _DownloadQualityDialogContent(
        song: song,
        displayTitle: displayTitle,
        cubit: cubit,
        initialQuality: initialQuality,
        isDark: isdark,
        activeColor: activeColor,
      );
    },
  );
}

class _DownloadQualityDialogContent extends StatefulWidget {
  const _DownloadQualityDialogContent({
    required this.song,
    required this.displayTitle,
    required this.cubit,
    required this.initialQuality,
    required this.isDark,
    required this.activeColor,
  });

  final NormalizedSong song;
  final String displayTitle;
  final DownloadsCubit cubit;
  final PlaybackQuality? initialQuality;
  final bool isDark;
  final Color activeColor;

  @override
  State<_DownloadQualityDialogContent> createState() =>
      _DownloadQualityDialogContentState();
}

class _DownloadQualityDialogContentState
    extends State<_DownloadQualityDialogContent> {
  static const List<PlaybackQuality> _defaultQualities = <PlaybackQuality>[
    PlaybackQuality.auto,
    PlaybackQuality.kbps320,
    PlaybackQuality.kbps160,
    PlaybackQuality.kbps96,
  ];

  bool _loading = true;
  bool _permitted = true;
  String? _blockedMessage;
  List<PlaybackQuality> _options = _defaultQualities;
  PlaybackQuality? _recommendedQuality;
  PlaybackQuality _selectedQuality = PlaybackQuality.auto;
  NormalizedSong? _resolvedSong;

  @override
  void initState() {
    super.initState();
    _selectedQuality = widget.initialQuality ?? PlaybackQuality.auto;
    _resolveOptions();
  }

  Future<void> _resolveOptions() async {
    try {
      final response = await widget.cubit.resolveDownloadOptions(
        widget.song.effectiveProviderId,
        quality: widget.initialQuality,
      );
      if (!mounted) return;
      final parsedOptions = _buildOptions(response);
      final recommended =
          PlaybackQuality.tryFromWire(response.recommendedQuality) ??
          PlaybackQuality.tryFromWire(response.selectedQuality);
      final preferredInitial =
          widget.initialQuality ??
          PlaybackQuality.tryFromWire(response.selectedQuality) ??
          recommended ??
          parsedOptions.first;

      setState(() {
        _loading = false;
        _permitted = response.permitted;
        _blockedMessage = response.permitted
            ? null
            : 'Downloading is not permitted for this account or track.';
        _options = parsedOptions;
        _recommendedQuality = recommended;
        _selectedQuality = parsedOptions.contains(preferredInitial)
            ? preferredInitial
            : parsedOptions.first;
        _resolvedSong = response.song;
      });
    } on AuthorizationFailure catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _permitted = false;
        _blockedMessage = error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _permitted = true;
        _options = _defaultQualities;
      });
    }
  }

  List<PlaybackQuality> _buildOptions(DownloadResolveResponse response) {
    final parsed = parseAvailableDownloadQualities(response);
    if (parsed.isEmpty) {
      return _defaultQualities;
    }
    return <PlaybackQuality>[
      if (!parsed.contains(PlaybackQuality.auto)) PlaybackQuality.auto,
      ...parsed,
    ];
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: widget.isDark ? bgcolor : Colors.white,
      title: Text(
        'Download Track',
        style: TextStyle(
          color: widget.activeColor,
          fontWeight: FontWeight.bold,
        ),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.displayTitle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 12),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (!_permitted)
              Text(
                _blockedMessage ??
                    'Downloading is not permitted for this track.',
                style: const TextStyle(color: Colors.redAccent),
              )
            else ...[
              const Text(
                'Select audio quality:',
                style: TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<PlaybackQuality>(
                initialValue: _selectedQuality,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Audio quality'),
                dropdownColor: widget.isDark ? Colors.black : Colors.white,
                items: _options
                    .map(
                      (quality) => DropdownMenuItem<PlaybackQuality>(
                        value: quality,
                        child: Text(
                          formatDownloadQualityLabel(
                            quality,
                            recommended: _recommendedQuality,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    )
                    .toList(growable: false),
                onChanged: (value) {
                  if (value != null) {
                    setState(() {
                      _selectedQuality = value;
                    });
                  }
                },
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        if (!_loading && _permitted)
          ElevatedButton(
            onPressed: () {
              final targetSong = _resolvedSong ?? widget.song;
              widget.cubit.enqueueDownload(
                targetSong,
                quality: _selectedQuality,
              );
              Navigator.of(context).pop();
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('Queued "${widget.displayTitle}" for download'),
                ),
              );
            },
            child: const Text('Download'),
          ),
      ],
    );
  }
}
