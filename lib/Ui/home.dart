import 'package:boycott_subscription/Bloc/bloc_model.dart';
import 'package:boycott_subscription/Song_Data/playingSong.dart';
import 'package:boycott_subscription/Ui/account_page.dart';
import 'package:boycott_subscription/Ui/analytics_page.dart';
import 'package:boycott_subscription/Ui/download_quality_dialog.dart';
import 'package:boycott_subscription/Ui/downloads_page.dart';
import 'package:boycott_subscription/Ui/settings_page.dart';
import 'package:boycott_subscription/Ui/history_page.dart';
import 'package:boycott_subscription/Ui/library_page.dart';
import 'package:boycott_subscription/Ui/miniPlayer.dart';
import 'package:boycott_subscription/Ui/player_page.dart';
import 'package:boycott_subscription/Ui/playlists_page.dart';
import 'package:boycott_subscription/Ui/recommendations_page.dart';
import 'package:boycott_subscription/Ui/search.dart';
import 'package:boycott_subscription/Ui/smart_queue_sheet.dart';
import 'package:boycott_subscription/Ui/user_playlist_detail_page.dart';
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
      if (repo != null && albumId.isNotEmpty) {
        try {
          final album = await repo.getAlbumDetail(albumId);
          if (!context.mounted || album.songs.isEmpty) return;
          await Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => SongListView(
                playlistid: 'Search',
                playlistTitle: album.title.isNotEmpty ? album.title : title,
                player: widget.player,
                searchdata: album.songs
                    .map(CatalogItemHelpers.toLegacySong)
                    .toList(growable: false),
                normalizedSongs: album.songs,
              ),
            ),
          );
          return;
        } catch (_) {}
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

  Widget _buildSectionTitle(String title, int activeColor) {
    return Padding(
      padding: const EdgeInsets.only(left: 15),
      child: Text(
        title,
        style: TextStyle(
          color: Color(activeColor),
          fontWeight: FontWeight.w900,
          fontSize: 25,
        ),
      ),
    );
  }

  Widget _buildCardArtwork(String? url, int activeColor) {
    final trimmed = url?.trim() ?? '';
    return Container(
      padding: const EdgeInsets.all(8),
      child: ClipRRect(
        borderRadius: BorderRadiusGeometry.circular(8),
        child: trimmed.isNotEmpty
            ? Image.network(
                trimmed,
                height: 170,
                width: 170,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => SizedBox(
                  height: 170,
                  width: 170,
                  child: Icon(
                    Icons.music_note,
                    size: 48,
                    color: Color(activeColor),
                  ),
                ),
              )
            : SizedBox(
                height: 170,
                width: 170,
                child: Icon(
                  Icons.music_note,
                  size: 48,
                  color: Color(activeColor),
                ),
              ),
      ),
    );
  }

  List<Widget> _buildBackendShelves(
    BuildContext context,
    HomeState homeState,
    int activeColor,
  ) {
    final widgets = <Widget>[];

    if (homeState.recentlyPlayed.isNotEmpty) {
      widgets.add(_buildSectionTitle('Recently Played', activeColor));
      widgets.add(
        SizedBox(
          height: 290,
          child: GridView.builder(
            scrollDirection: Axis.horizontal,
            itemCount: homeState.recentlyPlayed.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              mainAxisExtent: 200,
              crossAxisCount: 1,
            ),
            itemBuilder: (context, index) {
              final entry = homeState.recentlyPlayed[index];
              final title = _unescape.convert(entry.song.title);
              return Semantics(
                button: true,
                label: 'Play $title',
                excludeSemantics: true,
                child: GestureDetector(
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
                  child: Column(
                    children: [
                      _buildCardArtwork(entry.song.artworkUrl, activeColor),
                      Text(
                        _unescape.convert(entry.song.title),
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Color(activeColor),
                          fontWeight: FontWeight.bold,
                          fontSize: 18,
                        ),
                      ),
                    ],
                  ),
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
        widgets.add(_buildSectionTitle('Recommended For You', activeColor));
        widgets.add(
          SizedBox(
            height: 300,
            child: GridView.builder(
              scrollDirection: Axis.horizontal,
              itemCount: visibleRecommended.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                mainAxisExtent: 205,
                crossAxisCount: 1,
              ),
              itemBuilder: (context, index) {
                final track = visibleRecommended[index];
                return GestureDetector(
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
                  child: Column(
                    children: [
                      Stack(
                        children: [
                          _buildCardArtwork(track.song.artworkUrl, activeColor),
                          if (recCubit != null)
                            Positioned(
                              top: 4,
                              right: 4,
                              child: PopupMenuButton<String>(
                                tooltip:
                                    'More options for ${_unescape.convert(track.song.title)}',
                                icon: Icon(
                                  Icons.more_vert,
                                  color: Color(activeColor),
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
                            ),
                        ],
                      ),
                      Text(
                        _unescape.convert(track.song.title),
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Color(activeColor),
                          fontWeight: FontWeight.bold,
                          fontSize: 18,
                        ),
                      ),
                      if (track.reason != null &&
                          track.reason!.trim().isNotEmpty)
                        Text(
                          track.reason!,
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12),
                        ),
                    ],
                  ),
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
      widgets.add(_buildSectionTitle('Curated Mixes', activeColor));
      widgets.add(
        SizedBox(
          height: 290,
          child: GridView.builder(
            scrollDirection: Axis.horizontal,
            itemCount: mixes.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              mainAxisExtent: 200,
              crossAxisCount: 1,
            ),
            itemBuilder: (context, index) {
              final mix = mixes[index];
              return Semantics(
                button: true,
                label: 'Play mix ${mix.title}',
                excludeSemantics: true,
                child: GestureDetector(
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
                  child: Column(
                    children: [
                      _buildCardArtwork(mix.artworkUrl, activeColor),
                      Text(
                        mix.title,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Color(activeColor),
                          fontWeight: FontWeight.bold,
                          fontSize: 18,
                        ),
                      ),
                      if (mix.subtitle != null &&
                          mix.subtitle!.trim().isNotEmpty)
                        Text(
                          mix.subtitle!,
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      );
    }

    final browseShelves = <(String, List<NormalizedBrowseItem>, String)>[
      ('Discover Playlists', homeState.browse.topPlaylists, 'playlist'),
      ('Charts', homeState.browse.charts, 'playlist'),
      ('New Albums', homeState.browse.newAlbums, 'album'),
    ];
    for (final shelf in browseShelves) {
      if (shelf.$2.isEmpty) continue;
      widgets.add(_buildSectionTitle(shelf.$1, activeColor));
      widgets.add(
        SizedBox(
          height: 290,
          child: GridView.builder(
            scrollDirection: Axis.horizontal,
            itemCount: shelf.$2.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              mainAxisExtent: 200,
              crossAxisCount: 1,
            ),
            itemBuilder: (context, index) {
              final item = shelf.$2[index];
              final displayTitle = _unescape.convert(item.displayTitle);
              return Semantics(
                button: true,
                label: 'Open ${shelf.$3} $displayTitle',
                excludeSemantics: true,
                child: GestureDetector(
                  onTap: () =>
                      _openBrowseItem(context, item, fallbackType: shelf.$3),
                  child: Column(
                    children: [
                      _buildCardArtwork(item.artworkUrl, activeColor),
                      Text(
                        displayTitle,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Color(activeColor),
                          fontWeight: FontWeight.bold,
                          fontSize: 18,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      );
    }

    if (homeState.userPlaylists.isNotEmpty) {
      widgets.add(_buildSectionTitle('Your Playlists', activeColor));
      widgets.add(
        SizedBox(
          height: 290,
          child: GridView.builder(
            scrollDirection: Axis.horizontal,
            itemCount: homeState.userPlaylists.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              mainAxisExtent: 200,
              crossAxisCount: 1,
            ),
            itemBuilder: (context, index) {
              final playlist = homeState.userPlaylists[index];
              return Semantics(
                button: true,
                label: 'Open playlist ${playlist.title}',
                excludeSemantics: true,
                child: GestureDetector(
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
                  child: Column(
                    children: [
                      _buildCardArtwork(playlist.coverImage, activeColor),
                      Text(
                        playlist.title,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Color(activeColor),
                          fontWeight: FontWeight.bold,
                          fontSize: 18,
                        ),
                      ),
                    ],
                  ),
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
              backgroundColor: isdark ? bgcolor : Colors.white,
              drawer: Drawer(
                backgroundColor: isdark ? bgcolor : Colors.white,
                child: BlocBuilder<Apptheam, bool>(
                  builder: (context, isdark1) {
                    return ListView(
                      children: [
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
                                  dropdownColor: isdark
                                      ? Colors.black
                                      : Colors.purple[50],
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
                                builder: (_) =>
                                    RecommendationsPage(player: widget.player),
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
                            style: TextStyle(color: Color(activeColor)),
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
                                    style: TextStyle(color: Color(activeColor)),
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
                                    key: const ValueKey('drawer_sign_in_tile'),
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
                                          builder: (_) =>
                                              LoginPage(authCubit: _authCubit),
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
              appBar: AppBar(
                backgroundColor: isdark ? bgcolor : Colors.white,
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
                  IconButton(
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
                    icon: Icon(Icons.search, color: Color(activeColor)),
                  ),
                ],
                title: Text(
                  "Music Api",
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Color(activeColor),
                    fontWeight: FontWeight.bold,
                    fontSize: 30,
                  ),
                ),
              ),
              body: Stack(
                children: [
                  if (_homeCubit != null)
                    BlocBuilder<HomeCubit, HomeState>(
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
                            ),
                          );
                        }
                        return _buildHomeBodyList(
                          context,
                          homeState,
                          activeColor,
                        );
                      },
                    )
                  else if (_authCubit != null)
                    BlocBuilder<AuthCubit, AuthState>(
                      bloc: _authCubit,
                      builder: (context, _) =>
                          _buildHomeBodyList(context, null, activeColor),
                    )
                  else
                    _buildHomeBodyList(context, null, activeColor),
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

  Widget _buildHomeBodyList(
    BuildContext context,
    HomeState? homeState,
    int activeColor,
  ) {
    final useBackendHome =
        homeState != null &&
        (homeState.hasContent || _authCubit?.state is AuthAuthenticated);
    return ListView(
      padding: const EdgeInsets.only(bottom: 96),
      children: [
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
        Padding(
          padding: const EdgeInsets.only(left: 15),
          child: Text(
            "Favorite",
            style: TextStyle(
              color: Color(activeColor),
              fontWeight: FontWeight.w900,
              fontSize: 25,
            ),
          ),
        ),
        SizedBox(
          height: 290,
          child: FutureBuilder(
            future: Future(loadFavoriteSongs),
            builder: (context, asyncSnapshot) {
              return GridView(
                scrollDirection: Axis.horizontal,
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  mainAxisExtent: 200,
                  crossAxisCount: 1,
                ),
                children: [
                  Semantics(
                    button: true,
                    label: 'Open Favorite Songs',
                    child: GestureDetector(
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
                      child: Column(
                        children: [
                          Container(
                            padding: EdgeInsets.all(8),
                            child: ClipRRect(
                              borderRadius: BorderRadiusGeometry.circular(8),
                              child: Image.network(
                                'https://static.vecteezy.com/system/resources/previews/014/142/106/original/simple-music-logo-design-concept-vector.jpg',
                                height: 150,
                                width: 150,
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) => SizedBox(
                                  height: 150,
                                  width: 150,
                                  child: Icon(
                                    Icons.favorite,
                                    size: 48,
                                    color: Color(activeColor),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Text(
                            textAlign: TextAlign.center,
                            "Favorite",
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Color(activeColor),
                              fontWeight: FontWeight.bold,
                              fontSize: 20,
                            ),
                          ),
                          if (_libraryCubit != null &&
                              _authCubit?.state is AuthAuthenticated)
                            BlocBuilder<LibraryCubit, LibraryState>(
                              bloc: _libraryCubit,
                              builder: (context, libraryState) {
                                return Text(
                                  "Song Count- ${libraryState.favorites.length}",
                                  textAlign: TextAlign.center,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: Color(activeColor),
                                    fontWeight: FontWeight.bold,
                                    fontSize: 18,
                                  ),
                                );
                              },
                            )
                          else
                            Text(
                              "Song Count- ${favoriteSongs.length}",
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Color(activeColor),
                                fontWeight: FontWeight.bold,
                                fontSize: 18,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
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
          child: Card(
            key: const ValueKey('home_signed_out_cta_card'),
            elevation: 0,
            color: isDark ? Colors.white10 : Colors.grey.shade100,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            child: Padding(
              padding: const EdgeInsets.all(20),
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
                              builder: (_) =>
                                  RegisterPage(authCubit: _authCubit),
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
                          color: accent,
                        ),
                        label: Text(
                          'Offline Library',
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
      ),
    );
  }
}
