import 'package:boycott_subscription/Bloc/bloc_model.dart';
import 'package:boycott_subscription/Song_Data/playingSong.dart';
import 'package:boycott_subscription/Ui/account_page.dart';
import 'package:boycott_subscription/Ui/adaptive_shell.dart';
import 'package:boycott_subscription/Ui/analytics_page.dart';
import 'package:boycott_subscription/Ui/catalog_detail_pages.dart';
import 'package:boycott_subscription/Ui/download_quality_dialog.dart';
import 'package:boycott_subscription/Ui/downloads_page.dart';
import 'package:boycott_subscription/Ui/genre_detail_page.dart';
import 'package:boycott_subscription/Ui/glass_components.dart';
import 'package:boycott_subscription/Ui/glass_surface.dart';
import 'package:boycott_subscription/Ui/settings_page.dart';
import 'package:boycott_subscription/Ui/history_page.dart';
import 'package:boycott_subscription/Ui/library_page.dart';
import 'package:boycott_subscription/Ui/miniPlayer.dart';
import 'package:boycott_subscription/Ui/player_page.dart';
import 'package:boycott_subscription/Ui/playlists_page.dart';
import 'package:boycott_subscription/Ui/recommendations_page.dart';
import 'package:boycott_subscription/Ui/search.dart';
import 'package:boycott_subscription/Ui/search_page.dart';
import 'package:boycott_subscription/Ui/server_connection_page.dart';
import 'package:boycott_subscription/Ui/smart_queue_sheet.dart';
import 'package:boycott_subscription/Ui/user_playlist_detail_page.dart';
import 'package:boycott_subscription/features/health/repositories/health_repository.dart';
import 'package:boycott_subscription/features/settings/models/glass_appearance.dart';
import 'package:boycott_subscription/app/di/injection.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_cubit.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_state.dart';
import 'package:boycott_subscription/features/catalog/repositories/catalog_repository.dart';
import 'package:boycott_subscription/features/catalog/utils/catalog_item_helpers.dart';
import 'package:boycott_subscription/features/home/cubit/home_cubit.dart';
import 'package:boycott_subscription/features/home/cubit/home_state.dart';
import 'package:boycott_subscription/features/library/cubit/library_cubit.dart';
import 'package:boycott_subscription/features/library/cubit/library_state.dart';
import 'package:boycott_subscription/features/playlists/cubit/playlists_cubit.dart';
import 'package:boycott_subscription/features/recommendations/cubit/recommendations_cubit.dart';
import 'package:boycott_subscription/features/recommendations/cubit/recommendations_state.dart';
import 'package:boycott_subscription/features/recommendations/models/recommendation_models.dart';
import 'package:boycott_subscription/features/search/cubit/search_cubit.dart';
import 'package:boycott_subscription/features/settings/models/accent_color_mapper.dart';
import 'package:boycott_subscription/Ui/login_page.dart';
import 'package:boycott_subscription/Ui/register_page.dart';
import 'package:boycott_subscription/main.dart';
import 'package:boycott_subscription/Ui/song_list.dart';
import 'package:html_unescape/html_unescape.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:just_audio/just_audio.dart';

class Home extends StatefulWidget {
  const Home({super.key, required this.player});
  final AudioPlayer player;

  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  final HtmlUnescape _unescape = HtmlUnescape();
  bool _initialized = false;
  bool _sidebarCollapsed = false;
  HomeCubit? _homeCubit;
  AuthCubit? _authCubit;
  LibraryCubit? _libraryCubit;
  PlaylistsCubit? _playlistsCubit;
  RecommendationsCubit? _recommendationsCubit;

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
    _homeCubit =
        _maybeRead<HomeCubit>(context) ??
        (sl.isRegistered<HomeCubit>() ? sl<HomeCubit>() : null);
    _authCubit =
        _maybeRead<AuthCubit>(context) ??
        (sl.isRegistered<AuthCubit>() ? sl<AuthCubit>() : null);
    _libraryCubit =
        _maybeRead<LibraryCubit>(context) ??
        (sl.isRegistered<LibraryCubit>() ? sl<LibraryCubit>() : null);
    _playlistsCubit =
        _maybeRead<PlaylistsCubit>(context) ??
        (sl.isRegistered<PlaylistsCubit>() ? sl<PlaylistsCubit>() : null);
    _recommendationsCubit =
        _maybeRead<RecommendationsCubit>(context) ??
        (sl.isRegistered<RecommendationsCubit>()
            ? sl<RecommendationsCubit>()
            : null);

    if (_authCubit?.state is AuthAuthenticated) {
      _homeCubit?.loadInitial();
      _libraryCubit?.loadLibrary();
      _playlistsCubit?.loadPlaylists();
      _recommendationsCubit?.loadFeed();
    }
  }

  Future<void> _openBrowseItem(
    BuildContext context,
    NormalizedBrowseItem item, {
    String fallbackType = 'playlist',
  }) async {
    final itemType = (item.type ?? fallbackType).trim().toLowerCase();
    final repo =
        _maybeRead<CatalogRepository>(context) ??
        (sl.isRegistered<CatalogRepository>() ? sl<CatalogRepository>() : null);
    final homeCubit = _homeCubit;
    final title = _unescape.convert(item.displayTitle);

    if (itemType == 'song') {
      final songId = CatalogItemHelpers.effectiveBrowseItemId(item);
      if (repo != null && songId.isNotEmpty) {
        try {
          final song = await repo.getSongDetail(songId);
          if (!context.mounted) return;
          nowplayingdata = [CatalogItemHelpers.toLegacySong(song)];
          _maybeRead<PlayIndex>(context)?.playindex(0);
          homeCubit?.playSong(song, sourceContext: 'home_browse');
          await Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) =>
                  PlayerPage(songdata: nowplayingdata, player: widget.player),
            ),
          );
          return;
        } catch (_) {}
      }
      return;
    }

    if (itemType == 'album') {
      final albumId = CatalogItemHelpers.effectiveBrowseItemId(item);
      if (albumId.isNotEmpty && context.mounted) {
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => AlbumDetailPage(
              albumId: albumId,
              initialTitle: title,
              player: widget.player,
            ),
          ),
        );
        return;
      }
      return;
    }

    final playlistToken = CatalogItemHelpers.effectiveBrowsePlaylistToken(item);
    if (playlistToken.isEmpty || !context.mounted) {
      return;
    }
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => SongListView(
          playlistid: playlistToken,
          playlistTitle: title,
          player: widget.player,
          searchdata: const [],
        ),
      ),
    );
  }

  Widget _buildSectionTitle(String title, int activeColor, {String? eyebrow}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = Color(activeColor);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (eyebrow != null) ...[
            GlassEyebrowLabel(text: eyebrow, color: accent),
            const SizedBox(height: 2),
          ],
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: GlassPalette.primaryText(isDark),
              fontWeight: FontWeight.w800,
              fontSize: 22,
              letterSpacing: -0.5,
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildBackendShelves(
    BuildContext context,
    HomeState homeState,
    int activeColor,
  ) {
    final widgets = <Widget>[];

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = Color(activeColor);

    if (homeState.recentlyPlayed.isNotEmpty) {
      widgets.add(
        _buildSectionTitle(
          'Recently Played',
          activeColor,
          eyebrow: 'Jump Back In',
        ),
      );
      widgets.add(
        SizedBox(
          height: 228,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: homeState.recentlyPlayed.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (context, index) {
              final entry = homeState.recentlyPlayed[index];
              final title = _unescape.convert(entry.song.title);
              final artist = entry.song.artists
                  .map((a) => a.name)
                  .where((n) => n.isNotEmpty)
                  .join(', ');
              return Semantics(
                button: true,
                label: 'Play $title',
                excludeSemantics: true,
                child: GlassMediaCard(
                  title: title,
                  subtitle: artist.isEmpty ? null : artist,
                  artworkUrl: entry.song.artworkUrl,
                  accentColor: accent,
                  isDark: isDark,
                  width: 162,
                  artworkHeight: 140,
                  onTap: () {
                    nowplayingdata = homeState.recentlyPlayed
                        .map((e) => CatalogItemHelpers.toLegacySong(e.song))
                        .toList(growable: false);
                    _maybeRead<PlayIndex>(context)?.playindex(index);
                    _homeCubit?.playRecentlyPlayed(entry);
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => PlayerPage(
                          songdata: nowplayingdata,
                          player: widget.player,
                        ),
                      ),
                    );
                  },
                ),
              );
            },
          ),
        ),
      );
    }

    if (homeState.recommendedTracks.isNotEmpty) {
      final recCubit = _recommendationsCubit;
      final dismissed = recCubit?.state.dismissedIds ?? const <String>{};
      final visibleRecommended = homeState.recommendedTracks
          .where((track) => !dismissed.contains(track.song.effectiveProviderId))
          .toList(growable: false);
      if (visibleRecommended.isNotEmpty) {
        widgets.add(
          _buildSectionTitle(
            'Recommended For You',
            activeColor,
            eyebrow: 'Personalized',
          ),
        );
        widgets.add(
          SizedBox(
            height: 236,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: visibleRecommended.length,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (context, index) {
                final track = visibleRecommended[index];
                final title = _unescape.convert(track.song.title);
                return GlassMediaCard(
                  title: title,
                  subtitle: track.reason?.trim().isNotEmpty == true
                      ? track.reason
                      : track.song.artists
                            .map((a) => a.name)
                            .where((n) => n.isNotEmpty)
                            .join(', '),
                  artworkUrl: track.song.artworkUrl,
                  accentColor: accent,
                  isDark: isDark,
                  width: 166,
                  artworkHeight: 140,
                  badge: recCubit != null
                      ? Material(
                          color: Colors.black.withValues(alpha: 0.45),
                          shape: const CircleBorder(),
                          child: PopupMenuButton<String>(
                            tooltip: 'More options for $title',
                            icon: const Icon(
                              Icons.more_horiz_rounded,
                              color: Colors.white,
                              size: 18,
                            ),
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 32,
                              minHeight: 32,
                            ),
                            onSelected: (action) {
                              if (action == 'more_like') {
                                recCubit.submitFeedback(
                                  type: RecommendationFeedbackType.moreLike,
                                  song: track.song,
                                );
                              } else if (action == 'less_like') {
                                recCubit.submitFeedback(
                                  type: RecommendationFeedbackType.lessLike,
                                  song: track.song,
                                );
                              } else if (action == 'dismiss') {
                                recCubit.submitFeedback(
                                  type: RecommendationFeedbackType.dismiss,
                                  song: track.song,
                                );
                              } else if (action == 'similar') {
                                showSimilarTracksSheet(
                                  context,
                                  song: track.song,
                                  player: widget.player,
                                );
                              } else if (action == 'queue') {
                                _homeCubit?.addSongToQueue(
                                  track.song,
                                  sourceContext: 'home_recommended',
                                );
                              } else if (action == 'download') {
                                handleTrackDownloadAction(
                                  context,
                                  song: track.song,
                                );
                              }
                            },
                            itemBuilder: (_) => const [
                              PopupMenuItem(
                                value: 'more_like',
                                child: Text('More like this'),
                              ),
                              PopupMenuItem(
                                value: 'less_like',
                                child: Text('Less like this'),
                              ),
                              PopupMenuItem(
                                value: 'similar',
                                child: Text('Find Similar'),
                              ),
                              PopupMenuItem(
                                value: 'queue',
                                child: Text('Add to Queue'),
                              ),
                              PopupMenuItem(
                                value: 'download',
                                child: Text('Download Offline'),
                              ),
                              PopupMenuItem(
                                value: 'dismiss',
                                child: Text('Dismiss'),
                              ),
                            ],
                          ),
                        )
                      : null,
                  onTap: () {
                    nowplayingdata = visibleRecommended
                        .map((e) => CatalogItemHelpers.toLegacySong(e.song))
                        .toList(growable: false);
                    _maybeRead<PlayIndex>(context)?.playindex(index);
                    _homeCubit?.playRecommendedTrack(
                      track,
                      contextTracks: visibleRecommended,
                    );
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => PlayerPage(
                          songdata: nowplayingdata,
                          player: widget.player,
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        );
      }
    }

    if (_recommendationsCubit != null &&
        _recommendationsCubit!.state.mixes.isNotEmpty) {
      final mixes = _recommendationsCubit!.state.mixes;
      widgets.add(
        _buildSectionTitle(
          'Curated Mixes',
          activeColor,
          eyebrow: 'Made For You',
        ),
      );
      widgets.add(
        SizedBox(
          height: 228,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: mixes.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (context, index) {
              final mix = mixes[index];
              return Semantics(
                button: true,
                label: 'Play mix ${mix.title}',
                excludeSemantics: true,
                child: GlassMediaCard(
                  title: mix.title,
                  subtitle: mix.subtitle,
                  artworkUrl: mix.artworkUrl,
                  fallbackIcon: Icons.auto_awesome_rounded,
                  accentColor: accent,
                  isDark: isDark,
                  width: 162,
                  artworkHeight: 140,
                  onTap: () {
                    if (mix.songs.isEmpty) return;
                    nowplayingdata = mix.songs
                        .map(CatalogItemHelpers.toLegacySong)
                        .toList(growable: false);
                    _maybeRead<PlayIndex>(context)?.playindex(0);
                    _recommendationsCubit?.playMix(mix);
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => PlayerPage(
                          songdata: nowplayingdata,
                          player: widget.player,
                        ),
                      ),
                    );
                  },
                ),
              );
            },
          ),
        ),
      );
    }

    final browseShelves =
        <(String, String, List<NormalizedBrowseItem>, String)>[
          (
            'Discover Playlists',
            'Trending',
            homeState.browse.topPlaylists,
            'playlist',
          ),
          ('Charts', 'Top Ranked', homeState.browse.charts, 'playlist'),
          ('New Albums', 'Fresh Drops', homeState.browse.newAlbums, 'album'),
        ];
    for (final shelf in browseShelves) {
      if (shelf.$3.isEmpty) continue;
      widgets.add(_buildSectionTitle(shelf.$1, activeColor, eyebrow: shelf.$2));
      widgets.add(
        SizedBox(
          height: 228,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: shelf.$3.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (context, index) {
              final item = shelf.$3[index];
              final displayTitle = _unescape.convert(item.displayTitle);
              final isCharts = shelf.$1 == 'Charts';
              return Semantics(
                button: true,
                label: 'Open ${shelf.$4} $displayTitle',
                excludeSemantics: true,
                child: GlassMediaCard(
                  title: displayTitle,
                  subtitle: item.subtitle?.trim().isNotEmpty == true
                      ? _unescape.convert(item.subtitle!)
                      : null,
                  artworkUrl: item.artworkUrl,
                  fallbackIcon: shelf.$4 == 'album'
                      ? Icons.album_rounded
                      : Icons.queue_music_rounded,
                  accentColor: accent,
                  isDark: isDark,
                  width: 162,
                  artworkHeight: 140,
                  badge: isCharts
                      ? GlassMonoBadge(
                          label: '#${(index + 1).toString().padLeft(2, '0')}',
                          accentColor: accent,
                          isDark: isDark,
                        )
                      : null,
                  onTap: () =>
                      _openBrowseItem(context, item, fallbackType: shelf.$4),
                ),
              );
            },
          ),
        ),
      );
    }

    if (homeState.userPlaylists.isNotEmpty) {
      widgets.add(
        _buildSectionTitle(
          'Your Playlists',
          activeColor,
          eyebrow: 'Collection',
        ),
      );
      widgets.add(
        SizedBox(
          height: 228,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: homeState.userPlaylists.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (context, index) {
              final playlist = homeState.userPlaylists[index];
              return Semantics(
                button: true,
                label: 'Open playlist ${playlist.title}',
                excludeSemantics: true,
                child: GlassMediaCard(
                  title: playlist.title,
                  artworkUrl: playlist.coverImage,
                  fallbackIcon: Icons.playlist_play_rounded,
                  accentColor: accent,
                  isDark: isDark,
                  width: 162,
                  artworkHeight: 140,
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => UserPlaylistDetailPage(
                          playlistId: playlist.id,
                          player: widget.player,
                          initialPlaylist: playlist,
                        ),
                      ),
                    );
                  },
                ),
              );
            },
          ),
        ),
      );
    }

    return widgets;
  }

  @override
  Widget build(BuildContext context) {
    final scaffold = BlocBuilder<ActiveColor, int>(
      builder: (context, activeColor) {
        return BlocBuilder<Apptheam, bool>(
          builder: (context, isdark) {
            return Scaffold(
              backgroundColor: Colors.transparent,
              drawer: Drawer(
                backgroundColor: Colors.transparent,
                elevation: 0,
                child: GlassSurface(
                  isDark: isdark,
                  borderRadius: 28,
                  blur: 30,
                  strongBorder: true,
                  enableShadow: false,
                  child: BlocBuilder<Apptheam, bool>(
                    builder: (context, isdark1) {
                      return ListView(
                        padding: const EdgeInsets.only(bottom: 16),
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
                            child: Row(
                              children: [
                                Container(
                                  width: 36,
                                  height: 36,
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(12),
                                    gradient: LinearGradient(
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                      colors: [
                                        Color(activeColor),
                                        Color.lerp(
                                          Color(activeColor),
                                          const Color(0xFF4F8DFF),
                                          0.55,
                                        )!,
                                      ],
                                    ),
                                  ),
                                  child: const Icon(
                                    Icons.graphic_eq_rounded,
                                    color: Colors.white,
                                    size: 20,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Boycott Sub',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: GlassPalette.primaryText(
                                            isdark,
                                          ),
                                          fontSize: 17,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: -0.3,
                                        ),
                                      ),
                                      Text(
                                        'Liquid Glass Edition',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: GlassPalette.mutedText(isdark),
                                          fontSize: 11.5,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Divider(height: 12),
                          if (_authCubit != null)
                            BlocBuilder<AuthCubit, AuthState>(
                              bloc: _authCubit,
                              builder: (context, authState) {
                                final user = authState.user;
                                if (authState is AuthAuthenticated &&
                                    user != null) {
                                  return ListTile(
                                    leading: CircleAvatar(
                                      backgroundColor: Color(
                                        activeColor,
                                      ).withValues(alpha: 0.2),
                                      child: Icon(
                                        Icons.person,
                                        color: Color(activeColor),
                                      ),
                                    ),
                                    title: Text(
                                      user.displayName ?? 'Signed In',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: Color(activeColor),
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    subtitle: Text(
                                      user.email,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    onTap: () {
                                      Navigator.pop(context);
                                      Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                          builder: (_) => const AccountPage(),
                                        ),
                                      );
                                    },
                                  );
                                }
                                return Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    12,
                                    8,
                                    12,
                                    4,
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: ElevatedButton(
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: Color(activeColor),
                                            foregroundColor: Colors.white,
                                            padding: const EdgeInsets.symmetric(
                                              vertical: 10,
                                            ),
                                          ),
                                          onPressed: () {
                                            Navigator.pop(context);
                                            Navigator.push(
                                              context,
                                              MaterialPageRoute(
                                                builder: (_) => LoginPage(
                                                  authCubit: _authCubit,
                                                ),
                                              ),
                                            );
                                          },
                                          child: const Text('Sign In'),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: OutlinedButton(
                                          style: OutlinedButton.styleFrom(
                                            foregroundColor: Color(activeColor),
                                            side: BorderSide(
                                              color: Color(activeColor),
                                            ),
                                            padding: const EdgeInsets.symmetric(
                                              vertical: 10,
                                            ),
                                          ),
                                          onPressed: () {
                                            Navigator.pop(context);
                                            Navigator.push(
                                              context,
                                              MaterialPageRoute(
                                                builder: (_) => RegisterPage(
                                                  authCubit: _authCubit,
                                                ),
                                              ),
                                            );
                                          },
                                          child: const Text('Register'),
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                          SwitchListTile(
                            activeThumbColor: Color(activeColor),
                            activeTrackColor: Colors.white38,
                            value: isdark,
                            onChanged: (newbool) {
                              context.read<Apptheam>().darkmode(newbool);
                            },
                            title: Text(
                              "Dark Mode",
                              style: TextStyle(color: Color(activeColor)),
                            ),
                          ),
                          ListTile(
                            title: Text(
                              "Active Color",
                              style: TextStyle(color: Color(activeColor)),
                            ),
                            trailing: SizedBox(
                              width: 150,
                              child: Builder(
                                builder: (context) {
                                  final colorOptions =
                                      AccentColorMapper.uniqueArgbOptions;
                                  final safeActiveColor =
                                      AccentColorMapper.resolveSafeArgb(
                                        activeColor,
                                      );
                                  return DropdownButton<int>(
                                    isExpanded: true,
                                    dropdownColor:
                                        GlassPalette.elevatedMenuColor(isdark),
                                    underline: Container(
                                      height: 0,
                                      color: Color(activeColor),
                                    ),
                                    value: safeActiveColor,
                                    items: colorOptions
                                        .map(
                                          (option) => DropdownMenuItem<int>(
                                            value: option.argb,
                                            child: Text(
                                              option.label,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: Color(option.argb),
                                              ),
                                            ),
                                          ),
                                        )
                                        .toList(growable: false),
                                    onChanged: (n) {
                                      if (n != null) {
                                        context.read<ActiveColor>().activeColor(
                                          n,
                                        );
                                      }
                                    },
                                  );
                                },
                              ),
                            ),
                          ),
                          const Divider(),
                          ListTile(
                            leading: Icon(
                              Icons.library_music,
                              color: Color(activeColor),
                            ),
                            title: Text(
                              'Personal Library',
                              style: TextStyle(color: Color(activeColor)),
                            ),
                            onTap: () {
                              Navigator.pop(context);
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) =>
                                      LibraryPage(player: widget.player),
                                ),
                              );
                            },
                          ),
                          ListTile(
                            leading: Icon(
                              Icons.queue_music,
                              color: Color(activeColor),
                            ),
                            title: Text(
                              'My Playlists',
                              style: TextStyle(color: Color(activeColor)),
                            ),
                            onTap: () {
                              Navigator.pop(context);
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) =>
                                      PlaylistsPage(player: widget.player),
                                ),
                              );
                            },
                          ),
                          ListTile(
                            leading: Icon(
                              Icons.history,
                              color: Color(activeColor),
                            ),
                            title: Text(
                              'Listening History',
                              style: TextStyle(color: Color(activeColor)),
                            ),
                            onTap: () {
                              Navigator.pop(context);
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) =>
                                      HistoryPage(player: widget.player),
                                ),
                              );
                            },
                          ),
                          ListTile(
                            leading: Icon(
                              Icons.auto_awesome,
                              color: Color(activeColor),
                            ),
                            title: Text(
                              'Recommendations & Mixes',
                              style: TextStyle(color: Color(activeColor)),
                            ),
                            onTap: () {
                              Navigator.pop(context);
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => RecommendationsPage(
                                    player: widget.player,
                                  ),
                                ),
                              );
                            },
                          ),
                          ListTile(
                            leading: Icon(
                              Icons.download_for_offline_rounded,
                              color: Color(activeColor),
                            ),
                            title: Text(
                              'Offline Library & Downloads',
                              style: TextStyle(color: Color(activeColor)),
                            ),
                            onTap: () {
                              Navigator.pop(context);
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) =>
                                      DownloadsPage(player: widget.player),
                                ),
                              );
                            },
                          ),
                          ListTile(
                            leading: Icon(
                              Icons.bar_chart_rounded,
                              color: Color(activeColor),
                            ),
                            title: Text(
                              'Listening Stats',
                              style: TextStyle(color: Color(activeColor)),
                            ),
                            onTap: () {
                              Navigator.pop(context);
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) =>
                                      AnalyticsPage(player: widget.player),
                                ),
                              );
                            },
                          ),
                          const Divider(),
                          ListTile(
                            leading: Icon(
                              Icons.settings_outlined,
                              color: Color(activeColor),
                            ),
                            title: Text(
                              'Settings & Preferences',
                              style: TextStyle(color: Color(activeColor)),
                            ),
                            onTap: () {
                              Navigator.pop(context);
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) =>
                                      SettingsPage(player: widget.player),
                                ),
                              );
                            },
                          ),
                          ListTile(
                            leading: Icon(
                              Icons.account_circle_outlined,
                              color: Color(activeColor),
                            ),
                            title: Text(
                              'Account & Profile',
                              style: TextStyle(
                                color: GlassPalette.primaryText(isdark),
                              ),
                            ),
                            onTap: () {
                              Navigator.pop(context);
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) =>
                                      AccountPage(authCubit: _authCubit),
                                ),
                              );
                            },
                          ),
                          if (sl.isRegistered<HealthRepository>())
                            ListTile(
                              leading: Icon(
                                Icons.dns_rounded,
                                color: Color(activeColor),
                              ),
                              title: Text(
                                'Server Status',
                                style: TextStyle(
                                  color: GlassPalette.primaryText(isdark),
                                ),
                              ),
                              onTap: () {
                                Navigator.pop(context);
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (routeCtx) => ServerConnectionPage(
                                      healthRepository: sl<HealthRepository>(),
                                      player: widget.player,
                                      onConnected: () =>
                                          Navigator.of(routeCtx).maybePop(),
                                    ),
                                  ),
                                );
                              },
                            ),
                          if (_authCubit != null)
                            BlocBuilder<AuthCubit, AuthState>(
                              bloc: _authCubit,
                              builder: (context, authState) {
                                if (authState.isAuthenticated &&
                                    authState.user != null) {
                                  final user = authState.user!;
                                  return ListTile(
                                    leading: Icon(
                                      Icons.verified_user_outlined,
                                      color: Color(activeColor),
                                    ),
                                    title: Text(
                                      user.displayName ?? user.email,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: Color(activeColor),
                                      ),
                                    ),
                                    subtitle: Text(
                                      user.email,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  );
                                }
                                return Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    ListTile(
                                      key: const ValueKey(
                                        'drawer_sign_in_tile',
                                      ),
                                      leading: Icon(
                                        Icons.login,
                                        color: Color(activeColor),
                                      ),
                                      title: Text(
                                        'Sign In',
                                        style: TextStyle(
                                          color: Color(activeColor),
                                        ),
                                      ),
                                      onTap: () {
                                        Navigator.pop(context);
                                        Navigator.push(
                                          context,
                                          MaterialPageRoute(
                                            builder: (_) => LoginPage(
                                              authCubit: _authCubit,
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                                    ListTile(
                                      key: const ValueKey(
                                        'drawer_create_account_tile',
                                      ),
                                      leading: Icon(
                                        Icons.person_add_outlined,
                                        color: Color(activeColor),
                                      ),
                                      title: Text(
                                        'Create Account',
                                        style: TextStyle(
                                          color: Color(activeColor),
                                        ),
                                      ),
                                      onTap: () {
                                        Navigator.pop(context);
                                        Navigator.push(
                                          context,
                                          MaterialPageRoute(
                                            builder: (_) => RegisterPage(
                                              authCubit: _authCubit,
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                                  ],
                                );
                              },
                            ),
                        ],
                      );
                    },
                  ),
                ),
              ),
              appBar: AppBar(
                backgroundColor: Colors.transparent,
                flexibleSpace: GlassAppBarBackground(isDark: isdark),
                leading: Builder(
                  builder: (context) {
                    return IconButton(
                      tooltip: 'Open navigation menu',
                      onPressed: () {
                        Scaffold.of(context).openDrawer();
                      },
                      icon: Icon(Icons.menu_rounded),
                      color: Color(activeColor),
                    );
                  },
                ),
                actions: [
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: IconButton(
                      tooltip: 'Search songs',
                      onPressed: () {
                        showSearch(
                          context: context,
                          delegate: Search(
                            player: widget.player,
                            colors: isdark ? bgcolor : Colors.white,
                            color: Color(activeColor),
                            searchCubit: _maybeRead<SearchCubit>(context),
                            catalogRepository: _maybeRead<CatalogRepository>(
                              context,
                            ),
                          ),
                        );
                      },
                      icon: Icon(
                        Icons.search,
                        color: GlassPalette.primaryText(isdark),
                      ),
                    ),
                  ),
                ],
                title: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(9),
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            Color(activeColor),
                            Color.lerp(
                              Color(activeColor),
                              const Color(0xFF4F8DFF),
                              0.55,
                            )!,
                          ],
                        ),
                      ),
                      child: const Icon(
                        Icons.graphic_eq_rounded,
                        color: Colors.white,
                        size: 16,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Text(
                        "Music Api",
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: GlassPalette.primaryText(isdark),
                          fontWeight: FontWeight.w800,
                          fontSize: 20,
                          letterSpacing: -0.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              body: GlassBackdrop(
                isDark: isdark,
                accentColor: Color(activeColor),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final showDesktopSidebar = constraints.maxWidth >= 1024;
                    final showBottomNav = constraints.maxWidth < 720;
                    final accent = Color(activeColor);

                    final bodyContent = _homeCubit != null
                        ? BlocBuilder<HomeCubit, HomeState>(
                            bloc: _homeCubit,
                            builder: (context, homeState) {
                              if (_recommendationsCubit != null) {
                                return BlocBuilder<
                                  RecommendationsCubit,
                                  RecommendationsState
                                >(
                                  bloc: _recommendationsCubit,
                                  builder: (context, _) => _buildHomeBodyList(
                                    context,
                                    homeState,
                                    activeColor,
                                    bottomPadding: showBottomNav ? 156 : 104,
                                  ),
                                );
                              }
                              return _buildHomeBodyList(
                                context,
                                homeState,
                                activeColor,
                                bottomPadding: showBottomNav ? 156 : 104,
                              );
                            },
                          )
                        : _authCubit != null
                        ? BlocBuilder<AuthCubit, AuthState>(
                            bloc: _authCubit,
                            builder: (context, _) => _buildHomeBodyList(
                              context,
                              null,
                              activeColor,
                              bottomPadding: showBottomNav ? 156 : 104,
                            ),
                          )
                        : _buildHomeBodyList(
                            context,
                            null,
                            activeColor,
                            bottomPadding: showBottomNav ? 156 : 104,
                          );

                    final mainStack = Stack(
                      children: [
                        bodyContent,
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: showBottomNav ? 74 : 12,
                          child: Align(
                            alignment: Alignment.bottomCenter,
                            child: Miniplayer(
                              player: widget.player,
                              color: accent,
                            ),
                          ),
                        ),
                        if (showBottomNav)
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 0,
                            child: GlassBottomNavBar(
                              selected: AdaptiveNavDestination.home,
                              accentColor: accent,
                              isDark: isdark,
                              onSelected: (dest) =>
                                  _handleAdaptiveNav(context, dest),
                            ),
                          ),
                      ],
                    );

                    if (!showDesktopSidebar) {
                      return mainStack;
                    }

                    return Row(
                      children: [
                        GlassDesktopSidebar(
                          selected: AdaptiveNavDestination.home,
                          collapsed: _sidebarCollapsed,
                          onToggleCollapse: () {
                            setState(() {
                              _sidebarCollapsed = !_sidebarCollapsed;
                            });
                          },
                          accentColor: accent,
                          isDark: isdark,
                          onSelected: (dest) =>
                              _handleAdaptiveNav(context, dest),
                          shortcuts: _buildSidebarShortcuts(
                            context,
                            accent,
                            isdark,
                          ),
                        ),
                        Expanded(child: mainStack),
                      ],
                    );
                  },
                ),
              ),
            );
          },
        );
      },
    );

    if (_authCubit == null) {
      return scaffold;
    }

    return BlocListener<AuthCubit, AuthState>(
      bloc: _authCubit,
      listenWhen: (previous, current) =>
          previous is! AuthAuthenticated && current is AuthAuthenticated,
      listener: (context, state) {
        _homeCubit?.loadInitial();
        _libraryCubit?.loadLibrary();
        _playlistsCubit?.loadPlaylists();
        _recommendationsCubit?.loadFeed();
      },
      child: scaffold,
    );
  }

  void _handleAdaptiveNav(BuildContext context, AdaptiveNavDestination dest) {
    switch (dest) {
      case AdaptiveNavDestination.home:
        return;
      case AdaptiveNavDestination.search:
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => SearchPage(
              player: widget.player,
              searchCubit: _maybeRead<SearchCubit>(context),
            ),
          ),
        );
      case AdaptiveNavDestination.library:
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => LibraryPage(player: widget.player)),
        );
      case AdaptiveNavDestination.settings:
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const SettingsPage()),
        );
    }
  }

  List<Widget> _buildSidebarShortcuts(
    BuildContext context,
    Color accent,
    bool isDark,
  ) {
    Widget shortcut(IconData icon, String label, VoidCallback onTap) {
      return ListTile(
        dense: true,
        visualDensity: VisualDensity.compact,
        leading: Icon(
          icon,
          size: 18,
          color: GlassPalette.secondaryText(isDark),
        ),
        title: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 13,
            color: GlassPalette.primaryText(isDark),
          ),
        ),
        onTap: onTap,
      );
    }

    return [
      shortcut(Icons.queue_music_rounded, 'Playlists', () {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => PlaylistsPage(player: widget.player),
          ),
        );
      }),
      shortcut(Icons.download_for_offline_rounded, 'Downloads', () {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => DownloadsPage(player: widget.player),
          ),
        );
      }),
      shortcut(Icons.history_rounded, 'History', () {
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => HistoryPage(player: widget.player)),
        );
      }),
      shortcut(Icons.auto_awesome_rounded, 'For You', () {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => RecommendationsPage(player: widget.player),
          ),
        );
      }),
      shortcut(Icons.bar_chart_rounded, 'Listening Stats', () {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => AnalyticsPage(player: widget.player),
          ),
        );
      }),
      shortcut(Icons.person_outline_rounded, 'Account', () {
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const AccountPage()),
        );
      }),
    ];
  }

  String _greetingText() {
    final hour = DateTime.now().hour;
    final prefix = hour < 12
        ? 'Good morning'
        : hour < 18
        ? 'Good afternoon'
        : 'Good evening';
    final authState = _authCubit?.state;
    if (authState is AuthAuthenticated) {
      final name = (authState.user.displayName ?? '').trim();
      if (name.isNotEmpty) return '$prefix, $name';
    }
    return prefix;
  }

  Widget _buildHomeBodyList(
    BuildContext context,
    HomeState? homeState,
    int activeColor, {
    double bottomPadding = 104,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = Color(activeColor);
    final useBackendHome =
        homeState != null &&
        (homeState.hasContent || _authCubit?.state is AuthAuthenticated);
    return ListView(
      padding: EdgeInsets.only(bottom: bottomPadding),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              GlassEyebrowLabel(text: 'Discovery', color: accent),
              const SizedBox(height: 4),
              Text(
                _greetingText(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: GlassPalette.primaryText(isDark),
                  fontSize: 26,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.6,
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: GlassSearchField(
            readOnly: true,
            accentColor: accent,
            isDark: isDark,
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => SearchPage(
                    player: widget.player,
                    searchCubit: _maybeRead<SearchCubit>(context),
                  ),
                ),
              );
            },
          ),
        ),
        SizedBox(
          height: 46,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: kDefaultGenres.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (context, index) {
              final genre = kDefaultGenres[index];
              return GlassSurface(
                isDark: isDark,
                role: GlassSurfaceRole.control,
                borderRadius: 16,
                blur: 20,
                tint: genre.accentColor,
                enableShadow: false,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) =>
                          GenreDetailPage(genre: genre, player: widget.player),
                    ),
                  );
                },
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(genre.icon, size: 16, color: genre.accentColor),
                    const SizedBox(width: 7),
                    Text(
                      genre.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: GlassPalette.primaryText(isDark),
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        if (homeState != null && homeState.hasContent)
          ..._buildBackendShelves(context, homeState, activeColor)
        else if (useBackendHome && homeState.status == HomeStatus.loading)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (useBackendHome && homeState.error != null)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                Text(
                  homeState.error!.message,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Color(activeColor)),
                ),
                const SizedBox(height: 12),
                ElevatedButton(
                  onPressed: () => _homeCubit?.refresh(),
                  child: const Text('Retry'),
                ),
              ],
            ),
          ),
        _buildSectionTitle('Favorite', activeColor, eyebrow: 'Your Collection'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: FutureBuilder(
            future: Future(loadFavoriteSongs),
            builder: (context, asyncSnapshot) {
              return Align(
                alignment: Alignment.centerLeft,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460),
                  child: Semantics(
                    button: true,
                    label: 'Open Favorite Songs',
                    child: GlassSurface(
                      isDark: isDark,
                      role: GlassSurfaceRole.card,
                      borderRadius: 24,
                      blur: 28,
                      strongBorder: true,
                      tint: accent,
                      padding: const EdgeInsets.all(14),
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => SongListView(
                              playlistid: "FAV",
                              playlistTitle: "Favorite Songs",
                              player: widget.player,
                              searchdata: [],
                            ),
                          ),
                        );
                      },
                      child: Row(
                        children: [
                          Container(
                            width: 68,
                            height: 68,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(18),
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [
                                  accent,
                                  Color.lerp(
                                    accent,
                                    const Color(0xFF7C4DFF),
                                    0.58,
                                  )!,
                                ],
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: accent.withValues(alpha: 0.42),
                                  blurRadius: 18,
                                  offset: const Offset(0, 6),
                                ),
                              ],
                            ),
                            child: const Icon(
                              Icons.favorite_rounded,
                              color: Colors.white,
                              size: 32,
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'Favorite',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: GlassPalette.primaryText(isDark),
                                    fontWeight: FontWeight.w800,
                                    fontSize: 18,
                                    letterSpacing: -0.3,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                if (_libraryCubit != null &&
                                    _authCubit?.state is AuthAuthenticated)
                                  BlocBuilder<LibraryCubit, LibraryState>(
                                    bloc: _libraryCubit,
                                    builder: (context, libraryState) {
                                      final count =
                                          libraryState.favorites.length;
                                      return Text(
                                        '$count ${count == 1 ? 'saved track' : 'saved tracks'}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: GlassPalette.secondaryText(
                                            isDark,
                                          ),
                                          fontSize: 13,
                                        ),
                                      );
                                    },
                                  )
                                else
                                  Text(
                                    '${favoriteSongs.length} ${favoriteSongs.length == 1 ? 'saved track' : 'saved tracks'}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: GlassPalette.secondaryText(isDark),
                                      fontSize: 13,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: accent.withValues(alpha: 0.22),
                              border: Border.all(
                                color: accent.withValues(alpha: 0.45),
                                width: 0.9,
                              ),
                            ),
                            child: Icon(
                              Icons.play_arrow_rounded,
                              color: isDark ? Colors.white : accent,
                              size: 24,
                            ),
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
        const SizedBox(height: 6),
        if (!useBackendHome) _buildSignedOutHomeCard(context, activeColor),
      ],
    );
  }

  Widget _buildSignedOutHomeCard(BuildContext context, int activeColor) {
    final accent = Color(activeColor);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Align(
        alignment: Alignment.centerLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: GlassSurface(
            key: const ValueKey('home_signed_out_cta_card'),
            isDark: isDark,
            borderRadius: 24,
            blur: 24,
            strongBorder: true,
            tint: accent,
            padding: const EdgeInsets.all(22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.cloud_sync_outlined, color: accent, size: 28),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Connect Your Boycott Sub Account',
                        style: TextStyle(
                          color: accent,
                          fontWeight: FontWeight.bold,
                          fontSize: 18,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  'Sign in to browse the backend catalog, personalized mixes, and synced playlists, or play your downloaded tracks offline.',
                  style: TextStyle(
                    fontSize: 14,
                    color: isDark ? Colors.white70 : Colors.black87,
                  ),
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    ElevatedButton.icon(
                      key: const ValueKey('home_sign_in_button'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: accent,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => LoginPage(authCubit: _authCubit),
                          ),
                        );
                      },
                      icon: const Icon(Icons.login),
                      label: const Text('Sign In'),
                    ),
                    OutlinedButton.icon(
                      key: const ValueKey('home_create_account_button'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: accent,
                        side: BorderSide(color: accent),
                      ),
                      onPressed: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => RegisterPage(authCubit: _authCubit),
                          ),
                        );
                      },
                      icon: const Icon(Icons.person_add_alt_1),
                      label: const Text('Create Account'),
                    ),
                    TextButton.icon(
                      onPressed: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) =>
                                DownloadsPage(player: widget.player),
                          ),
                        );
                      },
                      icon: Icon(
                        Icons.download_for_offline_rounded,
                        color: GlassPalette.secondaryText(isDark),
                      ),
                      label: Text(
                        'Offline Library',
                        style: TextStyle(
                          color: GlassPalette.primaryText(isDark),
                        ),
                      ),
                    ),
                    if (sl.isRegistered<HealthRepository>())
                      TextButton.icon(
                        onPressed: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (routeCtx) => ServerConnectionPage(
                                healthRepository: sl<HealthRepository>(),
                                player: widget.player,
                                onConnected: () =>
                                    Navigator.of(routeCtx).maybePop(),
                              ),
                            ),
                          );
                        },
                        icon: Icon(Icons.dns_rounded, color: accent),
                        label: Text(
                          'Server Status',
                          style: TextStyle(color: accent),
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
  }
}
