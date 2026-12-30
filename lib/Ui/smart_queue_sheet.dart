import 'package:boycott_subscription/Bloc/bloc_model.dart';
import 'package:boycott_subscription/Song_Data/playingSong.dart';
import 'package:boycott_subscription/Ui/glass_surface.dart';
import 'package:boycott_subscription/Ui/player_page.dart';
import 'package:boycott_subscription/app/di/injection.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/features/catalog/utils/catalog_item_helpers.dart';
import 'package:boycott_subscription/features/playback/bloc/player_bloc.dart';
import 'package:boycott_subscription/features/playback/bloc/player_state.dart'
    as playback;
import 'package:boycott_subscription/features/playback/cubit/smart_queue_cubit.dart';
import 'package:boycott_subscription/features/playback/cubit/smart_queue_state.dart';
import 'package:boycott_subscription/features/recommendations/cubit/recommendations_cubit.dart';
import 'package:boycott_subscription/features/recommendations/cubit/recommendations_state.dart';
import 'package:boycott_subscription/features/recommendations/models/recommendation_models.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:html_unescape/html_unescape.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';

/// Opens the active Queue + Smart Queue + Similar Songs modal bottom sheet.
Future<void> showSmartQueueSheet(
  BuildContext context, {
  required AudioPlayer player,
  PlayerBloc? playerBloc,
  SmartQueueCubit? smartQueueCubit,
  RecommendationsCubit? recommendationsCubit,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => FractionallySizedBox(
      heightFactor: 0.85,
      child: SmartQueueSheet(
        player: player,
        playerBloc: playerBloc,
        smartQueueCubit: smartQueueCubit,
        recommendationsCubit: recommendationsCubit,
      ),
    ),
  );
}

/// Opens a bottom sheet showing similar tracks for a specific [song].
Future<void> showSimilarTracksSheet(
  BuildContext context, {
  required NormalizedSong song,
  required AudioPlayer player,
  RecommendationsCubit? recommendationsCubit,
  PlayerBloc? playerBloc,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => FractionallySizedBox(
      heightFactor: 0.78,
      child: SimilarTracksSheet(
        seedSong: song,
        player: player,
        recommendationsCubit: recommendationsCubit,
        playerBloc: playerBloc,
      ),
    ),
  );
}

/// Modal queue sheet managing [PlayerBloc] queue items, [SmartQueueCubit]
/// controls/generation, and [RecommendationsCubit] similar tracks.
class SmartQueueSheet extends StatefulWidget {
  const SmartQueueSheet({
    super.key,
    required this.player,
    this.playerBloc,
    this.smartQueueCubit,
    this.recommendationsCubit,
  });

  final AudioPlayer player;
  final PlayerBloc? playerBloc;
  final SmartQueueCubit? smartQueueCubit;
  final RecommendationsCubit? recommendationsCubit;

  @override
  State<SmartQueueSheet> createState() => _SmartQueueSheetState();
}

class _SmartQueueSheetState extends State<SmartQueueSheet> {
  final HtmlUnescape _unescape = HtmlUnescape();
  PlayerBloc? _playerBloc;
  SmartQueueCubit? _smartQueueCubit;
  RecommendationsCubit? _recommendationsCubit;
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
    if (_initialized) {
      return;
    }
    _initialized = true;
    _playerBloc =
        widget.playerBloc ??
        _maybeRead<PlayerBloc>(context) ??
        (sl.isRegistered<PlayerBloc>() ? sl<PlayerBloc>() : null);
    _smartQueueCubit =
        widget.smartQueueCubit ??
        _maybeRead<SmartQueueCubit>(context) ??
        (sl.isRegistered<SmartQueueCubit>() ? sl<SmartQueueCubit>() : null);
    _recommendationsCubit =
        widget.recommendationsCubit ??
        _maybeRead<RecommendationsCubit>(context) ??
        (sl.isRegistered<RecommendationsCubit>()
            ? sl<RecommendationsCubit>()
            : null);

    final currentTrack = _playerBloc?.state.currentTrack;
    if (currentTrack != null && _recommendationsCubit != null) {
      _recommendationsCubit!.loadSimilarTracks(currentTrack.providerId);
    }
  }

  @override
  Widget build(BuildContext context) {
    final playerBloc = _playerBloc;
    final smartQueueCubit = _smartQueueCubit;
    final recommendationsCubit = _recommendationsCubit;

    return BlocBuilder<ActiveColor, int>(
      builder: (context, activeColor) {
        return BlocBuilder<Apptheam, bool>(
          builder: (context, isdark) {
            return ClipRRect(
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(28),
              ),
              child: GlassSurface(
                isDark: isdark,
                borderRadius: 28,
                blur: 30,
                strongBorder: true,
                enableShadow: false,
                child: SafeArea(
                  child: Column(
                    children: [
                      const SizedBox(height: 8),
                      Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: isdark ? Colors.white30 : Colors.black26,
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 10, 8, 8),
                        child: Row(
                          children: [
                            Icon(Icons.queue_music, color: Color(activeColor)),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Queue & Smart Queue',
                                style: TextStyle(
                                  color: Color(activeColor),
                                  fontWeight: FontWeight.bold,
                                  fontSize: 18,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Close',
                              onPressed: () => Navigator.of(context).pop(),
                              icon: const Icon(Icons.close),
                            ),
                          ],
                        ),
                      ),
                      if (smartQueueCubit != null)
                        BlocBuilder<SmartQueueCubit, SmartQueueState>(
                          bloc: smartQueueCubit,
                          builder: (context, sqState) {
                            return Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 4,
                              ),
                              child: GlassSurface(
                                isDark: isdark,
                                borderRadius: 18,
                                blur: 18,
                                tint: Color(activeColor),
                                padding: const EdgeInsets.all(10),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    SizedBox(
                                      width: double.infinity,
                                      child: Wrap(
                                        spacing: 8,
                                        runSpacing: 6,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        alignment: WrapAlignment.spaceBetween,
                                        children: [
                                          Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text(
                                                'Smart Queue',
                                                style: TextStyle(
                                                  color: Color(activeColor),
                                                  fontWeight: FontWeight.bold,
                                                ),
                                              ),
                                              const SizedBox(width: 4),
                                              Semantics(
                                                label: 'Smart Queue',
                                                child: Switch(
                                                  value:
                                                      sqState.smartQueueEnabled,
                                                  onChanged: smartQueueCubit
                                                      .setSmartQueueEnabled,
                                                ),
                                              ),
                                            ],
                                          ),
                                          ElevatedButton.icon(
                                            onPressed: sqState.isGenerating
                                                ? null
                                                : () => smartQueueCubit
                                                      .generateForCurrentTrack(),
                                            icon: sqState.isGenerating
                                                ? const SizedBox(
                                                    width: 14,
                                                    height: 14,
                                                    child:
                                                        CircularProgressIndicator(
                                                          strokeWidth: 2,
                                                        ),
                                                  )
                                                : const Icon(
                                                    Icons.auto_awesome,
                                                    size: 16,
                                                  ),
                                            label: const Text('Fill Queue'),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Row(
                                      children: [
                                        const Text(
                                          'Discovery',
                                          style: TextStyle(fontSize: 12),
                                        ),
                                        Expanded(
                                          child: Semantics(
                                            label: 'Discovery balance',
                                            child: Slider(
                                              min: 0,
                                              max: 100,
                                              divisions: 4,
                                              value: sqState.discoveryBalance
                                                  .toDouble(),
                                              activeColor: Color(activeColor),
                                              semanticFormatterCallback:
                                                  (value) =>
                                                      '${value.round()}%',
                                              onChanged: (value) =>
                                                  smartQueueCubit
                                                      .setDiscoveryBalance(
                                                        value.round(),
                                                      ),
                                            ),
                                          ),
                                        ),
                                        Text(
                                          '${sqState.discoveryBalance}%',
                                          style: const TextStyle(fontSize: 12),
                                        ),
                                      ],
                                    ),
                                    if (sqState.error != null)
                                      Text(
                                        sqState.error!.message,
                                        style: const TextStyle(
                                          color: Colors.redAccent,
                                          fontSize: 12,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      Expanded(
                        child: playerBloc == null
                            ? const Center(child: Text('Queue unavailable'))
                            : BlocBuilder<PlayerBloc, playback.PlayerState>(
                                bloc: playerBloc,
                                builder: (context, playerState) {
                                  final sqState = smartQueueCubit?.state;
                                  return ListView(
                                    padding: const EdgeInsets.all(12),
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              'Up Next (${playerState.queue.length})',
                                              style: TextStyle(
                                                color: Color(activeColor),
                                                fontWeight: FontWeight.bold,
                                                fontSize: 16,
                                              ),
                                            ),
                                          ),
                                          if (playerState.queue.isNotEmpty)
                                            TextButton(
                                              onPressed: () {
                                                if (smartQueueCubit != null) {
                                                  smartQueueCubit.clearQueue();
                                                }
                                              },
                                              child: const Text('Clear'),
                                            ),
                                        ],
                                      ),
                                      if (playerState.queue.isEmpty)
                                        const Padding(
                                          padding: EdgeInsets.symmetric(
                                            vertical: 20,
                                          ),
                                          child: Center(
                                            child: Text('Queue is empty'),
                                          ),
                                        )
                                      else
                                        ...List.generate(playerState.queue.length, (
                                          index,
                                        ) {
                                          final item = playerState.queue[index];
                                          final isCurrent =
                                              index == playerState.currentIndex;
                                          final isSmart =
                                              item.sourceContext ==
                                              'smart_queue';
                                          final reason = sqState?.reasonFor(
                                            item.providerId,
                                          );
                                          return ListTile(
                                            selected: isCurrent,
                                            leading: Icon(
                                              isCurrent
                                                  ? Icons.equalizer
                                                  : (isSmart
                                                        ? Icons.auto_awesome
                                                        : Icons.music_note),
                                              color: Color(activeColor),
                                            ),
                                            title: Text(
                                              _unescape.convert(item.title),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontWeight: isCurrent
                                                    ? FontWeight.bold
                                                    : FontWeight.normal,
                                                color: isCurrent
                                                    ? Color(activeColor)
                                                    : null,
                                              ),
                                            ),
                                            subtitle: Text(
                                              [
                                                if (item
                                                    .artistDisplay
                                                    .isNotEmpty)
                                                  item.artistDisplay,
                                                if (isSmart)
                                                  reason ?? 'Smart Queue',
                                              ].join(' • '),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                            trailing: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                if (index > 0)
                                                  IconButton(
                                                    tooltip:
                                                        'Move ${_unescape.convert(item.title)} up',
                                                    icon: const Icon(
                                                      Icons.arrow_upward,
                                                      size: 18,
                                                    ),
                                                    onPressed: () =>
                                                        smartQueueCubit
                                                            ?.reorderQueueItem(
                                                              index,
                                                              index - 1,
                                                            ),
                                                  ),
                                                IconButton(
                                                  tooltip:
                                                      'Remove ${_unescape.convert(item.title)} from queue',
                                                  icon: const Icon(
                                                    Icons.close,
                                                    size: 18,
                                                  ),
                                                  onPressed: () =>
                                                      smartQueueCubit
                                                          ?.removeQueueItem(
                                                            index,
                                                          ),
                                                ),
                                              ],
                                            ),
                                            onTap: () => smartQueueCubit
                                                ?.playQueueIndex(index),
                                          );
                                        }),
                                      if (recommendationsCubit != null &&
                                          playerState.currentTrack != null) ...[
                                        const Divider(height: 24),
                                        Text(
                                          'Similar to ${_unescape.convert(playerState.currentTrack!.title)}',
                                          style: TextStyle(
                                            color: Color(activeColor),
                                            fontWeight: FontWeight.bold,
                                            fontSize: 16,
                                          ),
                                        ),
                                        const SizedBox(height: 8),
                                        BlocBuilder<
                                          RecommendationsCubit,
                                          RecommendationsState
                                        >(
                                          bloc: recommendationsCubit,
                                          builder: (context, recState) {
                                            if (recState.similarStatus ==
                                                RecommendationsStatus.loading) {
                                              return const Padding(
                                                padding: EdgeInsets.all(16),
                                                child: Center(
                                                  child:
                                                      CircularProgressIndicator(),
                                                ),
                                              );
                                            }
                                            if (recState.similarError != null &&
                                                recState
                                                    .visibleSimilarTracks
                                                    .isEmpty) {
                                              return Text(
                                                recState.similarError!.message,
                                              );
                                            }
                                            final tracks =
                                                recState.visibleSimilarTracks;
                                            if (tracks.isEmpty) {
                                              return const Text(
                                                'No similar songs available for this track.',
                                              );
                                            }
                                            return Column(
                                              children: tracks
                                                  .map((rec) {
                                                    final song = rec.song;
                                                    final id = song
                                                        .effectiveProviderId;
                                                    final artists = song.artists
                                                        .map((a) => a.name)
                                                        .where(
                                                          (n) => n.isNotEmpty,
                                                        )
                                                        .join(', ');
                                                    final fb = recState
                                                        .feedbackFor(id);
                                                    return ListTile(
                                                      title: Text(
                                                        _unescape.convert(
                                                          song.title,
                                                        ),
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                      ),
                                                      subtitle: Text(
                                                        [
                                                          if (artists
                                                              .isNotEmpty)
                                                            artists,
                                                          if (rec.reason !=
                                                                  null &&
                                                              rec.reason!
                                                                  .trim()
                                                                  .isNotEmpty)
                                                            rec.reason!,
                                                        ].join(' • '),
                                                        maxLines: 2,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                      ),
                                                      trailing: Row(
                                                        mainAxisSize:
                                                            MainAxisSize.min,
                                                        children: [
                                                          IconButton(
                                                            tooltip:
                                                                'More like this',
                                                            icon: Icon(
                                                              fb ==
                                                                      RecommendationFeedbackType
                                                                          .moreLike
                                                                  ? Icons
                                                                        .thumb_up
                                                                  : Icons
                                                                        .thumb_up_outlined,
                                                              color: Color(
                                                                activeColor,
                                                              ),
                                                            ),
                                                            onPressed: () =>
                                                                recommendationsCubit
                                                                    .submitFeedback(
                                                                      type: RecommendationFeedbackType
                                                                          .moreLike,
                                                                      song:
                                                                          song,
                                                                    ),
                                                          ),
                                                          IconButton(
                                                            tooltip:
                                                                'Add to Queue',
                                                            icon: Icon(
                                                              Icons
                                                                  .add_to_queue_rounded,
                                                              color: Color(
                                                                activeColor,
                                                              ),
                                                            ),
                                                            onPressed: () =>
                                                                recommendationsCubit
                                                                    .addToQueue(
                                                                      song,
                                                                      sourceContext:
                                                                          'similar_tracks',
                                                                    ),
                                                          ),
                                                        ],
                                                      ),
                                                      onTap: () => recommendationsCubit
                                                          .playRecommendedTrack(
                                                            rec,
                                                            contextTracks:
                                                                tracks,
                                                            sourceContext:
                                                                'similar_tracks',
                                                          ),
                                                    );
                                                  })
                                                  .toList(growable: false),
                                            );
                                          },
                                        ),
                                      ],
                                    ],
                                  );
                                },
                              ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

/// Focused sheet showing similar songs for a single seed [NormalizedSong].
class SimilarTracksSheet extends StatefulWidget {
  const SimilarTracksSheet({
    super.key,
    required this.seedSong,
    required this.player,
    this.recommendationsCubit,
    this.playerBloc,
  });

  final NormalizedSong seedSong;
  final AudioPlayer player;
  final RecommendationsCubit? recommendationsCubit;
  final PlayerBloc? playerBloc;

  @override
  State<SimilarTracksSheet> createState() => _SimilarTracksSheetState();
}

class _SimilarTracksSheetState extends State<SimilarTracksSheet> {
  final HtmlUnescape _unescape = HtmlUnescape();
  RecommendationsCubit? _cubit;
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
    if (_initialized) {
      return;
    }
    _initialized = true;
    _cubit =
        widget.recommendationsCubit ??
        _maybeRead<RecommendationsCubit>(context) ??
        (sl.isRegistered<RecommendationsCubit>()
            ? sl<RecommendationsCubit>()
            : null);
    _cubit?.loadSimilarTracks(
      widget.seedSong.effectiveProviderId,
      forceRefresh: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    final cubit = _cubit;
    return BlocBuilder<ActiveColor, int>(
      builder: (context, activeColor) {
        return BlocBuilder<Apptheam, bool>(
          builder: (context, isdark) {
            return ClipRRect(
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(28),
              ),
              child: GlassSurface(
                isDark: isdark,
                borderRadius: 28,
                blur: 30,
                strongBorder: true,
                enableShadow: false,
                child: SafeArea(
                  child: Column(
                    children: [
                      const SizedBox(height: 8),
                      Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: isdark ? Colors.white30 : Colors.black26,
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 10, 8, 8),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Similar to ${_unescape.convert(widget.seedSong.title)}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: Color(activeColor),
                                  fontWeight: FontWeight.bold,
                                  fontSize: 18,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Close',
                              onPressed: () => Navigator.of(context).pop(),
                              icon: const Icon(Icons.close),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: cubit == null
                            ? const Center(
                                child: Text('Similar tracks unavailable'),
                              )
                            : BlocBuilder<
                                RecommendationsCubit,
                                RecommendationsState
                              >(
                                bloc: cubit,
                                builder: (context, state) {
                                  if (state.similarStatus ==
                                      RecommendationsStatus.loading) {
                                    return const Center(
                                      child: CircularProgressIndicator(),
                                    );
                                  }
                                  if (state.similarError != null &&
                                      state.visibleSimilarTracks.isEmpty) {
                                    return Center(
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(state.similarError!.message),
                                          const SizedBox(height: 12),
                                          ElevatedButton(
                                            onPressed: () =>
                                                cubit.loadSimilarTracks(
                                                  widget
                                                      .seedSong
                                                      .effectiveProviderId,
                                                  forceRefresh: true,
                                                ),
                                            child: const Text('Retry'),
                                          ),
                                        ],
                                      ),
                                    );
                                  }
                                  final tracks = state.visibleSimilarTracks;
                                  if (tracks.isEmpty) {
                                    return const Center(
                                      child: Text('No similar tracks found.'),
                                    );
                                  }
                                  return ListView.builder(
                                    itemCount: tracks.length,
                                    itemBuilder: (context, index) {
                                      final rec = tracks[index];
                                      final song = rec.song;
                                      final artists = song.artists
                                          .map((a) => a.name)
                                          .where((n) => n.isNotEmpty)
                                          .join(', ');
                                      return ListTile(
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
                                          [
                                            if (artists.isNotEmpty) artists,
                                            if (rec.reason != null &&
                                                rec.reason!.trim().isNotEmpty)
                                              rec.reason!,
                                          ].join(' • '),
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        trailing: IconButton(
                                          tooltip: 'Add to Queue',
                                          icon: Icon(
                                            Icons.add_to_queue_rounded,
                                            color: Color(activeColor),
                                          ),
                                          onPressed: () => cubit.addToQueue(
                                            song,
                                            sourceContext: 'similar_tracks',
                                          ),
                                        ),
                                        onTap: () {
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
                                          cubit.playRecommendedTrack(
                                            rec,
                                            contextTracks: tracks,
                                            sourceContext: 'similar_tracks',
                                          );
                                          Navigator.of(context).pop();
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
                                      );
                                    },
                                  );
                                },
                              ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}
