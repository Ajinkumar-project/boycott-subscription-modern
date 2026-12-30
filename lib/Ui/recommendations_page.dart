import 'package:boycott_subscription/Bloc/bloc_model.dart';
import 'package:boycott_subscription/Song_Data/playingSong.dart';
import 'package:boycott_subscription/Ui/download_quality_dialog.dart';
import 'package:boycott_subscription/Ui/miniPlayer.dart';
import 'package:boycott_subscription/Ui/player_page.dart';
import 'package:boycott_subscription/Ui/playlist_picker_dialog.dart';
import 'package:boycott_subscription/Ui/smart_queue_sheet.dart';
import 'package:boycott_subscription/Ui/song_list.dart';
import 'package:boycott_subscription/Ui/glass_surface.dart';
import 'package:boycott_subscription/app/di/injection.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_cubit.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_state.dart';
import 'package:boycott_subscription/features/catalog/utils/catalog_item_helpers.dart';
import 'package:boycott_subscription/features/home/cubit/home_cubit.dart';
import 'package:boycott_subscription/features/home/models/home_models.dart';
import 'package:boycott_subscription/features/recommendations/cubit/recommendations_cubit.dart';
import 'package:boycott_subscription/features/recommendations/cubit/recommendations_state.dart';
import 'package:boycott_subscription/features/recommendations/models/recommendation_models.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:html_unescape/html_unescape.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';

/// Dedicated Recommendations, Curated Mixes, and Feedback Management screen
/// backed by [RecommendationsCubit].
class RecommendationsPage extends StatefulWidget {
  const RecommendationsPage({
    super.key,
    required this.player,
    this.recommendationsCubit,
  });

  final AudioPlayer player;
  final RecommendationsCubit? recommendationsCubit;

  @override
  State<RecommendationsPage> createState() => _RecommendationsPageState();
}

class _RecommendationsPageState extends State<RecommendationsPage> {
  final HtmlUnescape _unescape = HtmlUnescape();
  RecommendationsCubit? _cubit;
  HomeCubit? _homeCubit;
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
    _homeCubit =
        _maybeRead<HomeCubit>(context) ??
        (sl.isRegistered<HomeCubit>() ? sl<HomeCubit>() : null);
    final authCubit =
        _maybeRead<AuthCubit>(context) ??
        (sl.isRegistered<AuthCubit>() ? sl<AuthCubit>() : null);
    if (authCubit?.state is! AuthUnauthenticated) {
      _cubit?.loadFeed();
    }
  }

  Future<void> _submitFeedback(
    BuildContext context,
    RecommendationsCubit cubit,
    RecommendationFeedbackType type,
    NormalizedSong song,
  ) async {
    final summary = await cubit.submitFeedback(type: type, song: song);
    if (summary == null || !context.mounted) {
      return;
    }
    final label = switch (type) {
      RecommendationFeedbackType.dismiss => 'Track dismissed',
      RecommendationFeedbackType.moreLike => 'Marked: More like this',
      RecommendationFeedbackType.lessLike => 'Marked: Less like this',
    };
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(label),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () {
              cubit.removeFeedback(song.effectiveProviderId);
            },
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final cubit = _cubit;
    final supportedLanguages =
        _homeCubit?.state.supportedLanguages ?? const <SupportedLanguage>[];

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
                  'Recommendations & Mixes',
                  style: TextStyle(
                    color: Color(activeColor),
                    fontWeight: FontWeight.bold,
                    fontSize: 20,
                  ),
                ),
                actions: [
                  if (cubit != null)
                    IconButton(
                      tooltip: 'Refresh Recommendations',
                      onPressed: () => cubit.loadFeed(
                        language: cubit.state.selectedLanguage,
                        forceRefresh: true,
                      ),
                      icon: Icon(Icons.refresh, color: Color(activeColor)),
                    ),
                ],
              ),
              body: GlassBackdrop(
                isDark: isdark,
                accentColor: Color(activeColor),
                child: Stack(
                  children: [
                    if (cubit == null)
                      const Center(
                        child: Text('Recommendations service unavailable'),
                      )
                    else
                      BlocConsumer<RecommendationsCubit, RecommendationsState>(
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
                          if (state.status ==
                              RecommendationsStatus.unauthenticated) {
                            return Center(
                              child: Padding(
                                padding: const EdgeInsets.all(24),
                                child: Text(
                                  state.error?.message ??
                                      'Sign in to load personalized recommendations.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(color: Color(activeColor)),
                                ),
                              ),
                            );
                          }

                          if (state.isLoading && !state.hasAnyContent) {
                            return const Center(
                              child: CircularProgressIndicator(),
                            );
                          }

                          if (!state.hasAnyContent &&
                              (state.status == RecommendationsStatus.error ||
                                  state.status ==
                                      RecommendationsStatus.offline)) {
                            return Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    state.error?.message ??
                                        'Unable to load recommendations.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(color: Color(activeColor)),
                                  ),
                                  const SizedBox(height: 12),
                                  ElevatedButton(
                                    onPressed: () => cubit.loadFeed(
                                      language: state.selectedLanguage,
                                      forceRefresh: true,
                                    ),
                                    child: const Text('Retry'),
                                  ),
                                ],
                              ),
                            );
                          }

                          final visible = state.visibleTracks;
                          return ListView(
                            padding: const EdgeInsets.only(bottom: 96),
                            children: [
                              if (state.isFromCache ||
                                  state.status == RecommendationsStatus.offline)
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    12,
                                    8,
                                    12,
                                    4,
                                  ),
                                  child: Material(
                                    borderRadius: BorderRadius.circular(8),
                                    color: GlassPalette.subtleTint(isdark),
                                    child: Padding(
                                      padding: const EdgeInsets.all(10),
                                      child: Row(
                                        children: [
                                          Icon(
                                            Icons.cloud_off_outlined,
                                            color: Color(activeColor),
                                          ),
                                          const SizedBox(width: 10),
                                          const Expanded(
                                            child: Text(
                                              'Showing cached recommendations while offline.',
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              if (supportedLanguages.isNotEmpty)
                                SizedBox(
                                  height: 48,
                                  child: ListView(
                                    scrollDirection: Axis.horizontal,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 4,
                                    ),
                                    children: [
                                      Padding(
                                        padding: const EdgeInsets.only(
                                          right: 8,
                                        ),
                                        child: ChoiceChip(
                                          label: const Text('All'),
                                          selected:
                                              state.selectedLanguage == null,
                                          onSelected: (_) =>
                                              cubit.selectLanguage(null),
                                        ),
                                      ),
                                      for (final lang in supportedLanguages)
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            right: 8,
                                          ),
                                          child: ChoiceChip(
                                            label: Text(lang.label),
                                            selected:
                                                state.selectedLanguage ==
                                                lang.code,
                                            onSelected: (_) =>
                                                cubit.selectLanguage(lang.code),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              if (state.mixes.isNotEmpty) ...[
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    16,
                                    12,
                                    16,
                                    8,
                                  ),
                                  child: Text(
                                    'Curated Mixes',
                                    style: TextStyle(
                                      color: Color(activeColor),
                                      fontWeight: FontWeight.w900,
                                      fontSize: 22,
                                    ),
                                  ),
                                ),
                                SizedBox(
                                  height: 248,
                                  child: ListView.builder(
                                    scrollDirection: Axis.horizontal,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                    ),
                                    itemCount: state.mixes.length,
                                    itemBuilder: (context, index) {
                                      final mix = state.mixes[index];
                                      return SizedBox(
                                        width: 220,
                                        child: Card(
                                          color: GlassPalette.subtleTint(
                                            isdark,
                                          ),
                                          child: InkWell(
                                            onTap: () {
                                              Navigator.push(
                                                context,
                                                MaterialPageRoute(
                                                  builder: (_) => SongListView(
                                                    playlistid: 'Search',
                                                    playlistTitle: mix.title,
                                                    player: widget.player,
                                                    searchdata: mix.songs
                                                        .map(
                                                          CatalogItemHelpers
                                                              .toLegacySong,
                                                        )
                                                        .toList(
                                                          growable: false,
                                                        ),
                                                    normalizedSongs: mix.songs,
                                                  ),
                                                ),
                                              );
                                            },
                                            child: Padding(
                                              padding: const EdgeInsets.all(12),
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    mix.title,
                                                    maxLines: 2,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      color: Color(activeColor),
                                                      fontWeight:
                                                          FontWeight.bold,
                                                      fontSize: 16,
                                                    ),
                                                  ),
                                                  if (mix.subtitle != null &&
                                                      mix.subtitle!
                                                          .trim()
                                                          .isNotEmpty) ...[
                                                    const SizedBox(height: 6),
                                                    Text(
                                                      mix.subtitle!,
                                                      maxLines: 2,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                    ),
                                                  ],
                                                  const Spacer(),
                                                  Text(
                                                    '${mix.songs.length} tracks',
                                                    style: const TextStyle(
                                                      fontSize: 12,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 8),
                                                  Wrap(
                                                    spacing: 4,
                                                    runSpacing: 4,
                                                    crossAxisAlignment:
                                                        WrapCrossAlignment
                                                            .center,
                                                    children: [
                                                      ElevatedButton.icon(
                                                        onPressed:
                                                            mix.songs.isEmpty
                                                            ? null
                                                            : () {
                                                                nowplayingdata = mix
                                                                    .songs
                                                                    .map(
                                                                      CatalogItemHelpers
                                                                          .toLegacySong,
                                                                    )
                                                                    .toList(
                                                                      growable:
                                                                          false,
                                                                    );
                                                                _maybeRead<
                                                                      PlayIndex
                                                                    >(context)
                                                                    ?.playindex(
                                                                      0,
                                                                    );
                                                                cubit.playMix(
                                                                  mix,
                                                                );
                                                                Navigator.push(
                                                                  context,
                                                                  MaterialPageRoute(
                                                                    builder: (_) => PlayerPage(
                                                                      songdata:
                                                                          nowplayingdata,
                                                                      player: widget
                                                                          .player,
                                                                    ),
                                                                  ),
                                                                );
                                                              },
                                                        icon: const Icon(
                                                          Icons.play_arrow,
                                                          size: 18,
                                                        ),
                                                        label: const Text(
                                                          'Play',
                                                        ),
                                                      ),
                                                      IconButton(
                                                        tooltip:
                                                            'Queue Mix Tracks',
                                                        onPressed:
                                                            mix.songs.isEmpty
                                                            ? null
                                                            : () => cubit
                                                                  .addMixToQueue(
                                                                    mix,
                                                                  ),
                                                        icon: Icon(
                                                          Icons.queue_music,
                                                          color: Color(
                                                            activeColor,
                                                          ),
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                ),
                              ],
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  12,
                                  16,
                                  6,
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        state.label?.trim().isNotEmpty == true
                                            ? state.label!
                                            : 'Recommended For You',
                                        style: TextStyle(
                                          color: Color(activeColor),
                                          fontWeight: FontWeight.w900,
                                          fontSize: 22,
                                        ),
                                      ),
                                    ),
                                    if (state.coldStart == true)
                                      const Text(
                                        'Starter Picks',
                                        style: TextStyle(fontSize: 12),
                                      ),
                                  ],
                                ),
                              ),
                              if (visible.isEmpty)
                                const Padding(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 28,
                                  ),
                                  child: Center(
                                    child: Text(
                                      'No recommendations right now. Play a few tracks or refresh.',
                                      textAlign: TextAlign.center,
                                    ),
                                  ),
                                )
                              else
                                ...visible.map((rec) {
                                  final song = rec.song;
                                  final providerId = song.effectiveProviderId;
                                  final artists = song.artists
                                      .map((a) => a.name)
                                      .where((n) => n.isNotEmpty)
                                      .join(', ');
                                  final currentFeedback = state.feedbackFor(
                                    providerId,
                                  );
                                  final isPending = state.isFeedbackPending(
                                    providerId,
                                  );
                                  return Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 4,
                                    ),
                                    child: Material(
                                      borderRadius: BorderRadius.circular(8),
                                      color: GlassPalette.subtleTint(isdark),
                                      child: ListTile(
                                        title: Text(
                                          _unescape.convert(song.title),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: Color(activeColor),
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                        subtitle: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            if (artists.isNotEmpty)
                                              Text(
                                                artists,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            if (rec.reason != null &&
                                                rec.reason!.trim().isNotEmpty)
                                              Text(
                                                rec.reason!,
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  color: Color(activeColor),
                                                ),
                                              ),
                                          ],
                                        ),
                                        trailing: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            IconButton(
                                              tooltip: 'More like this',
                                              onPressed: isPending
                                                  ? null
                                                  : () => _submitFeedback(
                                                      context,
                                                      cubit,
                                                      RecommendationFeedbackType
                                                          .moreLike,
                                                      song,
                                                    ),
                                              icon: Icon(
                                                currentFeedback ==
                                                        RecommendationFeedbackType
                                                            .moreLike
                                                    ? Icons.thumb_up
                                                    : Icons.thumb_up_outlined,
                                                color: Color(activeColor),
                                              ),
                                            ),
                                            IconButton(
                                              tooltip: 'Less like this',
                                              onPressed: isPending
                                                  ? null
                                                  : () => _submitFeedback(
                                                      context,
                                                      cubit,
                                                      RecommendationFeedbackType
                                                          .lessLike,
                                                      song,
                                                    ),
                                              icon: Icon(
                                                currentFeedback ==
                                                        RecommendationFeedbackType
                                                            .lessLike
                                                    ? Icons.thumb_down
                                                    : Icons.thumb_down_outlined,
                                                color: Color(activeColor),
                                              ),
                                            ),
                                            PopupMenuButton<String>(
                                              tooltip:
                                                  'More options for ${_unescape.convert(song.title)}',
                                              onSelected: (action) {
                                                if (action == 'dismiss') {
                                                  _submitFeedback(
                                                    context,
                                                    cubit,
                                                    RecommendationFeedbackType
                                                        .dismiss,
                                                    song,
                                                  );
                                                } else if (action == 'queue') {
                                                  cubit.addToQueue(song);
                                                } else if (action ==
                                                    'similar') {
                                                  showSimilarTracksSheet(
                                                    context,
                                                    song: song,
                                                    player: widget.player,
                                                  );
                                                } else if (action ==
                                                    'playlist') {
                                                  showAddToUserPlaylistDialog(
                                                    context,
                                                    song: song,
                                                  );
                                                } else if (action ==
                                                    'download') {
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
                                                  value: 'similar',
                                                  child: Text('Find Similar'),
                                                ),
                                                PopupMenuItem(
                                                  value: 'playlist',
                                                  child: Text(
                                                    'Add to Playlist',
                                                  ),
                                                ),
                                                PopupMenuItem(
                                                  value: 'download',
                                                  child: Text(
                                                    'Download Offline',
                                                  ),
                                                ),
                                                PopupMenuItem(
                                                  value: 'dismiss',
                                                  child: Text('Dismiss'),
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),
                                        onTap: () {
                                          nowplayingdata = visible
                                              .map(
                                                (t) =>
                                                    CatalogItemHelpers.toLegacySong(
                                                      t.song,
                                                    ),
                                              )
                                              .toList(growable: false);
                                          final idx = visible.indexOf(rec);
                                          _maybeRead<PlayIndex>(
                                            context,
                                          )?.playindex(idx >= 0 ? idx : 0);
                                          cubit.playRecommendedTrack(
                                            rec,
                                            contextTracks: visible,
                                          );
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
                              if (state.feedbackSummary.items.isNotEmpty) ...[
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    16,
                                    18,
                                    16,
                                    8,
                                  ),
                                  child: Text(
                                    'Recommendation Feedback',
                                    style: TextStyle(
                                      color: Color(activeColor),
                                      fontWeight: FontWeight.w900,
                                      fontSize: 20,
                                    ),
                                  ),
                                ),
                                ...state.feedbackSummary.items.map((item) {
                                  final isPending = state.isFeedbackPending(
                                    item.providerId,
                                  );
                                  final label = switch (item.feedbackType) {
                                    RecommendationFeedbackType.dismiss =>
                                      'Dismissed',
                                    RecommendationFeedbackType.moreLike =>
                                      'More like this',
                                    RecommendationFeedbackType.lessLike =>
                                      'Less like this',
                                    null => item.feedbackTypeRaw ?? 'Feedback',
                                  };
                                  return ListTile(
                                    title: Text(
                                      item.title?.trim().isNotEmpty == true
                                          ? _unescape.convert(item.title!)
                                          : item.providerId,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    subtitle: Text(label),
                                    trailing: TextButton(
                                      onPressed: isPending
                                          ? null
                                          : () => cubit.removeFeedback(
                                              item.providerId,
                                            ),
                                      child: const Text('Remove'),
                                    ),
                                  );
                                }),
                              ],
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
              ),
            );
          },
        );
      },
    );
  }
}
