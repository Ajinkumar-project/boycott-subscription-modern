import 'package:boycott_subscription/Bloc/bloc_model.dart';
import 'package:boycott_subscription/Song_Data/playingSong.dart';
import 'package:boycott_subscription/Ui/analytics_page.dart';
import 'package:boycott_subscription/Ui/catalog_detail_pages.dart';
import 'package:boycott_subscription/Ui/download_quality_dialog.dart';
import 'package:boycott_subscription/Ui/downloads_page.dart';
import 'package:boycott_subscription/Ui/history_page.dart';
import 'package:boycott_subscription/Ui/miniPlayer.dart';
import 'package:boycott_subscription/Ui/player_page.dart';
import 'package:boycott_subscription/Ui/playlist_picker_dialog.dart';
import 'package:boycott_subscription/Ui/playlists_page.dart';
import 'package:boycott_subscription/Ui/recommendations_page.dart';
import 'package:boycott_subscription/Ui/song_list.dart';
import 'package:boycott_subscription/Ui/glass_surface.dart';
import 'package:boycott_subscription/features/settings/models/glass_appearance.dart';
import 'package:boycott_subscription/app/di/injection.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_cubit.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_state.dart';
import 'package:boycott_subscription/features/catalog/utils/catalog_item_helpers.dart';
import 'package:boycott_subscription/features/library/cubit/library_cubit.dart';
import 'package:boycott_subscription/features/library/cubit/library_state.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:html_unescape/html_unescape.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';

/// Personal Library screen backed by [LibraryCubit]: Favorites, Saved Albums,
/// Followed Artists, and Saved Provider Playlists (distinct from user-created
/// playlists).
class LibraryPage extends StatefulWidget {
  const LibraryPage({super.key, required this.player, this.libraryCubit});

  final AudioPlayer player;
  final LibraryCubit? libraryCubit;

  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  final HtmlUnescape _unescape = HtmlUnescape();
  LibraryCubit? _libraryCubit;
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

    _libraryCubit =
        widget.libraryCubit ??
        _maybeRead<LibraryCubit>(context) ??
        (sl.isRegistered<LibraryCubit>() ? sl<LibraryCubit>() : null);
    final authCubit =
        _maybeRead<AuthCubit>(context) ??
        (sl.isRegistered<AuthCubit>() ? sl<AuthCubit>() : null);
    if (authCubit?.state is! AuthUnauthenticated) {
      _libraryCubit?.loadLibrary();
    }
  }

  Widget _buildLeadingArtwork(String? url, Color activeColor, IconData icon) {
    final trimmed = url?.trim() ?? '';
    if (trimmed.isEmpty) {
      return Container(
        width: 52,
        height: 52,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          color: activeColor.withValues(alpha: 0.15),
        ),
        child: Icon(icon, color: activeColor),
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
          child: Icon(icon, color: activeColor),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cubit = _libraryCubit;
    return BlocBuilder<ActiveColor, int>(
      builder: (context, activeColor) {
        return BlocBuilder<Apptheam, bool>(
          builder: (context, isdark) {
            return DefaultTabController(
              length: 4,
              child: Scaffold(
                backgroundColor: Colors.transparent,
                appBar: AppBar(
                  backgroundColor: Colors.transparent,
                  flexibleSpace: GlassAppBarBackground(isDark: isdark),
                  title: Text(
                    'Personal Library',
                    style: TextStyle(
                      color: Color(activeColor),
                      fontWeight: FontWeight.bold,
                      fontSize: 22,
                    ),
                  ),
                  actions: [
                    if (cubit != null)
                      IconButton(
                        tooltip: 'Refresh Library',
                        onPressed: () => cubit.refresh(),
                        icon: Icon(Icons.refresh, color: Color(activeColor)),
                      ),
                  ],
                  bottom: TabBar(
                    isScrollable: true,
                    indicatorColor: Color(activeColor),
                    labelColor: Color(activeColor),
                    unselectedLabelColor: isdark
                        ? Colors.white60
                        : Colors.black54,
                    tabs: const [
                      Tab(text: 'Favorites'),
                      Tab(text: 'Albums'),
                      Tab(text: 'Artists'),
                      Tab(text: 'Saved Playlists'),
                    ],
                  ),
                ),
                body: GlassBackdrop(
                  isDark: isdark,
                  accentColor: Color(activeColor),
                  child: Stack(
                    children: [
                      if (cubit == null)
                        const Center(child: Text('Library service unavailable'))
                      else
                        BlocConsumer<LibraryCubit, LibraryState>(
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
                            if (state.status == LibraryStatus.unauthenticated) {
                              return Center(
                                child: Padding(
                                  padding: const EdgeInsets.all(24),
                                  child: Text(
                                    state.error?.message ??
                                        'Sign in to view your personal library.',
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
                                (state.status == LibraryStatus.error ||
                                    state.status == LibraryStatus.offline)) {
                              return Center(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      state.error?.message ??
                                          'Unable to load personal library.',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: Color(activeColor),
                                      ),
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

                            return Column(
                              children: [
                                _buildQuickAccessStrip(
                                  context,
                                  Color(activeColor),
                                  isdark,
                                ),
                                Expanded(
                                  child: TabBarView(
                                    children: [
                                      _buildFavoritesTab(
                                        context,
                                        cubit,
                                        state,
                                        activeColor,
                                        isdark,
                                      ),
                                      _buildAlbumsTab(
                                        context,
                                        cubit,
                                        state,
                                        activeColor,
                                        isdark,
                                      ),
                                      _buildArtistsTab(
                                        context,
                                        cubit,
                                        state,
                                        activeColor,
                                        isdark,
                                      ),
                                      _buildProviderPlaylistsTab(
                                        context,
                                        cubit,
                                        state,
                                        activeColor,
                                        isdark,
                                      ),
                                    ],
                                  ),
                                ),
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
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildQuickAccessStrip(
    BuildContext context,
    Color accent,
    bool isdark,
  ) {
    final shortcuts = <(IconData, String, WidgetBuilder)>[
      (
        Icons.queue_music_rounded,
        'Playlists',
        (_) => PlaylistsPage(player: widget.player),
      ),
      (
        Icons.download_for_offline_rounded,
        'Downloads',
        (_) => DownloadsPage(player: widget.player),
      ),
      (
        Icons.history_rounded,
        'History',
        (_) => HistoryPage(player: widget.player),
      ),
      (
        Icons.auto_awesome_rounded,
        'For You',
        (_) => RecommendationsPage(player: widget.player),
      ),
      (
        Icons.insights_rounded,
        'Stats',
        (_) => AnalyticsPage(player: widget.player),
      ),
    ];

    return SizedBox(
      height: 54,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
        itemCount: shortcuts.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final item = shortcuts[index];
          return GlassSurface(
            isDark: isdark,
            role: GlassSurfaceRole.control,
            borderRadius: 14,
            blur: 16,
            enableShadow: false,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            onTap: () {
              Navigator.push(context, MaterialPageRoute(builder: item.$3));
            },
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(item.$1, size: 16, color: accent),
                const SizedBox(width: 6),
                Text(
                  item.$2,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: GlassPalette.primaryText(isdark),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildFavoritesTab(
    BuildContext context,
    LibraryCubit cubit,
    LibraryState state,
    int activeColor,
    bool isdark,
  ) {
    if (state.favorites.isEmpty) {
      return const Center(child: Text('No favorite songs yet'));
    }
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 90),
      itemCount: state.favorites.length,
      itemBuilder: (context, index) {
        final item = state.favorites[index];
        final song = item.song;
        final artists = song.artists
            .map((a) => a.name)
            .where((n) => n.isNotEmpty)
            .join(', ');
        return Padding(
          padding: const EdgeInsets.all(8),
          child: Material(
            borderRadius: BorderRadius.circular(8),
            color: GlassPalette.subtleTint(isdark),
            child: ListTile(
              leading: _buildLeadingArtwork(
                song.artworkUrl,
                Color(activeColor),
                Icons.music_note,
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
                artists.isEmpty ? (song.album?.title ?? '') : artists,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: PopupMenuButton<String>(
                tooltip: 'More options for ${_unescape.convert(song.title)}',
                onSelected: (action) {
                  if (action == 'queue') {
                    cubit.addFavoriteToQueue(song);
                  } else if (action == 'playlist') {
                    showAddToUserPlaylistDialog(context, song: song);
                  } else if (action == 'download') {
                    handleTrackDownloadAction(context, song: song);
                  } else if (action == 'remove') {
                    cubit.removeFavorite(
                      item.id?.toString() ?? song.effectiveProviderId,
                      matchingSong: song,
                    );
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'queue', child: Text('Add to Queue')),
                  PopupMenuItem(
                    value: 'playlist',
                    child: Text('Add to Playlist'),
                  ),
                  PopupMenuItem(
                    value: 'download',
                    child: Text('Download Offline'),
                  ),
                  PopupMenuItem(
                    value: 'remove',
                    child: Text('Remove Favorite'),
                  ),
                ],
              ),
              onTap: () {
                nowplayingdata = state.favorites
                    .map((f) => CatalogItemHelpers.toLegacySong(f.song))
                    .toList(growable: false);
                _maybeRead<PlayIndex>(context)?.playindex(index);
                cubit.playFavorites(startIndex: index);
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
      },
    );
  }

  Widget _buildAlbumsTab(
    BuildContext context,
    LibraryCubit cubit,
    LibraryState state,
    int activeColor,
    bool isdark,
  ) {
    if (state.albums.isEmpty) {
      return const Center(child: Text('No saved albums yet'));
    }
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 90),
      itemCount: state.albums.length,
      itemBuilder: (context, index) {
        final item = state.albums[index];
        final album = item.album;
        final canonicalId = CatalogItemHelpers.effectiveAlbumId(album);
        return Padding(
          padding: const EdgeInsets.all(8),
          child: Material(
            borderRadius: BorderRadius.circular(8),
            color: GlassPalette.subtleTint(isdark),
            child: ListTile(
              leading: _buildLeadingArtwork(
                album.artworkUrl,
                Color(activeColor),
                Icons.album,
              ),
              title: Text(
                _unescape.convert(album.title),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Color(activeColor),
                  fontWeight: FontWeight.bold,
                ),
              ),
              subtitle: Text(
                album.subtitle?.isNotEmpty == true
                    ? album.subtitle!
                    : (album.year ?? 'Saved album'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: IconButton(
                tooltip: 'Remove Album',
                onPressed: () =>
                    cubit.removeAlbum(item.id?.toString() ?? canonicalId),
                icon: Icon(Icons.bookmark_remove, color: Color(activeColor)),
              ),
              onTap: () {
                if (canonicalId.isEmpty) return;
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => AlbumDetailPage(
                      albumId: canonicalId,
                      player: widget.player,
                      initialTitle: album.title,
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }

  Widget _buildArtistsTab(
    BuildContext context,
    LibraryCubit cubit,
    LibraryState state,
    int activeColor,
    bool isdark,
  ) {
    if (state.artists.isEmpty) {
      return const Center(child: Text('No followed artists yet'));
    }
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 90),
      itemCount: state.artists.length,
      itemBuilder: (context, index) {
        final item = state.artists[index];
        final artist = item.artist;
        final canonicalId = CatalogItemHelpers.effectiveArtistId(artist);
        return Padding(
          padding: const EdgeInsets.all(8),
          child: Material(
            borderRadius: BorderRadius.circular(8),
            color: GlassPalette.subtleTint(isdark),
            child: ListTile(
              leading: _buildLeadingArtwork(
                artist.artworkUrl,
                Color(activeColor),
                Icons.person,
              ),
              title: Text(
                _unescape.convert(artist.name),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Color(activeColor),
                  fontWeight: FontWeight.bold,
                ),
              ),
              subtitle: Text(
                artist.bio?.isNotEmpty == true
                    ? artist.bio!
                    : (artist.followerCount != null
                          ? '${artist.followerCount} followers'
                          : 'Artist'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: IconButton(
                tooltip: 'Unfollow Artist',
                onPressed: () =>
                    cubit.removeArtist(item.id?.toString() ?? canonicalId),
                icon: Icon(
                  Icons.person_remove_outlined,
                  color: Color(activeColor),
                ),
              ),
              onTap: () {
                if (canonicalId.isEmpty) return;
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => ArtistDetailPage(
                      artistId: canonicalId,
                      player: widget.player,
                      initialName: artist.name,
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }

  Widget _buildProviderPlaylistsTab(
    BuildContext context,
    LibraryCubit cubit,
    LibraryState state,
    int activeColor,
    bool isdark,
  ) {
    if (state.providerPlaylists.isEmpty) {
      return const Center(child: Text('No saved playlists yet'));
    }
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 90),
      itemCount: state.providerPlaylists.length,
      itemBuilder: (context, index) {
        final item = state.providerPlaylists[index];
        final playlist = item.playlist;
        final token = CatalogItemHelpers.effectivePlaylistToken(playlist);
        return Padding(
          padding: const EdgeInsets.all(8),
          child: Material(
            borderRadius: BorderRadius.circular(8),
            color: GlassPalette.subtleTint(isdark),
            child: ListTile(
              leading: _buildLeadingArtwork(
                playlist.artworkUrl,
                Color(activeColor),
                Icons.playlist_play,
              ),
              title: Text(
                _unescape.convert(playlist.title),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Color(activeColor),
                  fontWeight: FontWeight.bold,
                ),
              ),
              subtitle: Text(
                playlist.trackCount != null
                    ? '${playlist.trackCount} songs'
                    : 'Saved provider playlist',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: IconButton(
                tooltip: 'Remove Saved Playlist',
                onPressed: () =>
                    cubit.removeProviderPlaylist(item.id?.toString() ?? token),
                icon: Icon(Icons.playlist_remove, color: Color(activeColor)),
              ),
              onTap: () {
                if (token.isEmpty) return;
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => SongListView(
                      playlistid: token,
                      playlistTitle: _unescape.convert(playlist.title),
                      player: widget.player,
                      searchdata: const [],
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }
}
