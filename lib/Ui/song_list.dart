import 'package:boycott_subscription/API_Calls/playlist&song_fetcher.dart';
import 'package:boycott_subscription/Bloc/bloc_model.dart';
import 'package:boycott_subscription/Models/song_model.dart';
import 'package:boycott_subscription/Song_Data/playingSong.dart';
import 'package:boycott_subscription/Ui/download_quality_dialog.dart';
import 'package:boycott_subscription/Ui/miniPlayer.dart';
import 'package:boycott_subscription/Ui/player_page.dart';
import 'package:boycott_subscription/Ui/playlist_picker_dialog.dart';
import 'package:boycott_subscription/Ui/smart_queue_sheet.dart';
import 'package:boycott_subscription/app/di/injection.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_cubit.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_state.dart';
import 'package:boycott_subscription/features/catalog/cubit/catalog_detail_status.dart';
import 'package:boycott_subscription/features/catalog/cubit/provider_playlist_detail_cubit.dart';
import 'package:boycott_subscription/features/catalog/cubit/provider_playlist_detail_state.dart';
import 'package:boycott_subscription/features/catalog/repositories/catalog_repository.dart';
import 'package:boycott_subscription/features/catalog/utils/catalog_item_helpers.dart';
import 'package:boycott_subscription/features/library/cubit/library_cubit.dart';
import 'package:boycott_subscription/features/library/cubit/library_state.dart';
import 'package:boycott_subscription/features/library/repositories/library_repository.dart';
import 'package:boycott_subscription/features/playback/bloc/player_bloc.dart';
import 'package:boycott_subscription/features/playback/bloc/player_event.dart';
import 'package:boycott_subscription/features/playback/models/queue_item.dart';
import 'package:boycott_subscription/main.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:html_unescape/html_unescape.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';

class SongListView extends StatefulWidget {
  const SongListView({
    super.key,
    required this.playlistid,
    required this.playlistTitle,
    required this.player,
    required this.searchdata,
    this.normalizedSongs,
    this.playlistDetailCubit,
  });

  final AudioPlayer player;
  final String playlistid;
  final String playlistTitle;
  final List<JioSaavnSong> searchdata;
  final List<NormalizedSong>? normalizedSongs;
  final ProviderPlaylistDetailCubit? playlistDetailCubit;

  @override
  State<SongListView> createState() => _SongListViewState();
}

class _SongListViewState extends State<SongListView> {
  final HtmlUnescape _unescape = HtmlUnescape();
  ProviderPlaylistDetailCubit? _ownedPlaylistCubit;
  ProviderPlaylistDetailCubit? _activePlaylistCubit;
  LibraryCubit? _libraryCubit;
  AuthCubit? _authCubit;
  Future<List<JioSaavnSong>>? _legacyFallbackFuture;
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

    _authCubit =
        _maybeRead<AuthCubit>(context) ??
        (sl.isRegistered<AuthCubit>() ? sl<AuthCubit>() : null);
    _libraryCubit =
        _maybeRead<LibraryCubit>(context) ??
        (sl.isRegistered<LibraryCubit>() ? sl<LibraryCubit>() : null);

    if (widget.playlistid == 'FAV' &&
        _libraryCubit != null &&
        _authCubit?.state is AuthAuthenticated) {
      _libraryCubit!.loadLibrary();
    }

    if (widget.playlistid != 'FAV' && widget.playlistid != 'Search') {
      final providedCubit =
          widget.playlistDetailCubit ??
          _maybeRead<ProviderPlaylistDetailCubit>(context);
      if (providedCubit != null) {
        _activePlaylistCubit = providedCubit;
        _activePlaylistCubit!.loadPlaylist(widget.playlistid, full: true);
      } else if (sl.isRegistered<ProviderPlaylistDetailCubit>()) {
        _ownedPlaylistCubit = sl<ProviderPlaylistDetailCubit>();
        _activePlaylistCubit = _ownedPlaylistCubit;
        _activePlaylistCubit!.loadPlaylist(widget.playlistid, full: true);
      } else if (sl.isRegistered<CatalogRepository>()) {
        _ownedPlaylistCubit = ProviderPlaylistDetailCubit(
          catalogRepository: sl<CatalogRepository>(),
          libraryRepository: sl.isRegistered<LibraryRepository>()
              ? sl<LibraryRepository>()
              : null,
          authCubit: _authCubit,
          playerBloc:
              _maybeRead<PlayerBloc>(context) ??
              (sl.isRegistered<PlayerBloc>() ? sl<PlayerBloc>() : null),
        );
        _activePlaylistCubit = _ownedPlaylistCubit;
        _activePlaylistCubit!.loadPlaylist(widget.playlistid, full: true);
      } else {
        _legacyFallbackFuture = PlaylistSongAPI.fetchSongs(widget.playlistid);
      }
    }
  }

  @override
  void dispose() {
    _ownedPlaylistCubit?.close();
    super.dispose();
  }

  Future<void> _playQueueFromNormalizedSongs(
    BuildContext context,
    List<NormalizedSong> songs,
    int index, {
    required String sourceContext,
  }) async {
    if (songs.isEmpty || index < 0 || index >= songs.length) {
      return;
    }

    final legacySongs = songs
        .map(CatalogItemHelpers.toLegacySong)
        .toList(growable: false);
    nowplayingdata = legacySongs;
    context.read<PlayIndex>().playindex(index);

    final playerBloc =
        _maybeRead<PlayerBloc>(context) ??
        (sl.isRegistered<PlayerBloc>() ? sl<PlayerBloc>() : null);

    if (playerBloc != null) {
      CatalogItemHelpers.playSongs(
        playerBloc,
        songs,
        initialIndex: index,
        sourceContext: sourceContext,
      );
    }
  }

  Future<void> _playQueueFromSongs(
    BuildContext context,
    List<JioSaavnSong> songs,
    int index, {
    required String sourceContext,
  }) async {
    if (songs.isEmpty || index < 0 || index >= songs.length) {
      return;
    }

    nowplayingdata = songs;
    context.read<PlayIndex>().playindex(index);

    final playerBloc = _maybeRead<PlayerBloc>(context);
    if (playerBloc != null) {
      final queueItems = songs
          .map(
            (song) =>
                QueueItem.fromLegacySong(song, sourceContext: sourceContext),
          )
          .toList(growable: false);
      playerBloc.add(
        SetQueueRequested(
          queue: queueItems,
          initialIndex: index,
          autoPlay: true,
          sourceContext: sourceContext,
        ),
      );
      return;
    }

    context.read<Position>().position(widget.player);
    context.read<SongDuration>().duration(widget.player);
    await widget.player.stop();
    if (!context.mounted) {
      return;
    }
    context.read<Isplaying>().isplaying(true);
    final fallbackUrl = songs[index].decryptedMediaUrl.trim();
    if (fallbackUrl.isNotEmpty) {
      await widget.player.setAudioSource(
        AudioSource.uri(Uri.parse(fallbackUrl)),
        preload: false,
        initialPosition: Duration.zero,
      );
      await widget.player.play();
    }
  }

  Widget _buildLeadingArtwork(String imageUrl, Color activeColor) {
    final trimmed = imageUrl.trim();
    if (trimmed.isEmpty) {
      return Container(
        width: 56,
        height: 56,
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
        width: 56,
        height: 56,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => Container(
          width: 56,
          height: 56,
          color: activeColor.withValues(alpha: 0.15),
          child: Icon(Icons.music_note, color: activeColor),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.playlistid == 'FAV') {
      return BlocBuilder<ActiveColor, int>(
        builder: (context, activeColor) {
          return BlocBuilder<Apptheam, bool>(
            builder: (context, isdark) {
              return Scaffold(
                backgroundColor: isdark ? bgcolor : Colors.white,
                appBar: AppBar(
                  backgroundColor: isdark ? bgcolor : Colors.white,
                  title: Text(
                    widget.playlistTitle,
                    style: TextStyle(
                      color: Color(activeColor),
                      fontWeight: FontWeight.bold,
                      fontSize: 22,
                    ),
                  ),
                ),
                body:
                    (_libraryCubit != null &&
                        _authCubit?.state is AuthAuthenticated)
                    ? BlocConsumer<LibraryCubit, LibraryState>(
                        bloc: _libraryCubit,
                        listenWhen: (prev, curr) =>
                            prev.mutationError != curr.mutationError &&
                            curr.mutationError != null,
                        listener: (context, state) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(state.mutationError!.message),
                            ),
                          );
                          _libraryCubit!.clearMutationError();
                        },
                        builder: (context, libraryState) {
                          if (libraryState.isLoading &&
                              libraryState.favorites.isEmpty) {
                            return const Center(
                              child: CircularProgressIndicator(),
                            );
                          }
                          if (libraryState.favorites.isEmpty &&
                              (libraryState.status == LibraryStatus.error ||
                                  libraryState.status ==
                                      LibraryStatus.offline)) {
                            return Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    libraryState.error?.message ??
                                        'Unable to load favorites.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(color: Color(activeColor)),
                                  ),
                                  const SizedBox(height: 12),
                                  ElevatedButton(
                                    onPressed: () => _libraryCubit!.refresh(),
                                    child: const Text('Retry'),
                                  ),
                                ],
                              ),
                            );
                          }
                          if (libraryState.favorites.isEmpty) {
                            return const Center(child: Text('No song found'));
                          }
                          return Stack(
                            children: [
                              ListView.builder(
                                padding: const EdgeInsets.only(bottom: 90),
                                itemCount: libraryState.favorites.length,
                                itemBuilder: (context, int index) {
                                  final item = libraryState.favorites[index];
                                  final song = item.song;
                                  final artists = song.artists
                                      .map((a) => a.name)
                                      .where((name) => name.isNotEmpty)
                                      .join(', ');
                                  return Padding(
                                    padding: const EdgeInsets.all(8),
                                    child: Material(
                                      borderRadius: BorderRadius.circular(8),
                                      color: isdark
                                          ? Colors.white10
                                          : Colors.purple[50],
                                      child: Padding(
                                        padding: const EdgeInsets.all(8),
                                        child: ListTile(
                                          title: Text(
                                            _unescape.convert(song.title),
                                            maxLines: 1,
                                            style: TextStyle(
                                              color: Color(activeColor),
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                          subtitle: Text(
                                            artists.isEmpty
                                                ? (song.album?.title ?? '')
                                                : artists,
                                            maxLines: 2,
                                          ),
                                          leading: _buildLeadingArtwork(
                                            song.artworkUrl ?? '',
                                            Color(activeColor),
                                          ),
                                          trailing: PopupMenuButton<String>(
                                            onSelected: (action) {
                                              if (action == 'queue') {
                                                _libraryCubit!
                                                    .addFavoriteToQueue(song);
                                              } else if (action == 'playlist') {
                                                showAddToUserPlaylistDialog(
                                                  context,
                                                  song: song,
                                                );
                                              } else if (action == 'similar') {
                                                showSimilarTracksSheet(
                                                  context,
                                                  song: song,
                                                  player: widget.player,
                                                );
                                              } else if (action == 'download') {
                                                handleTrackDownloadAction(
                                                  context,
                                                  song: song,
                                                );
                                              } else if (action == 'remove') {
                                                _libraryCubit!.removeFavorite(
                                                  item.id?.toString() ??
                                                      song.effectiveProviderId,
                                                  matchingSong: song,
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
                                          onTap: () async {
                                            final songs = libraryState.favorites
                                                .map((f) => f.song)
                                                .toList(growable: false);
                                            await _playQueueFromNormalizedSongs(
                                              context,
                                              songs,
                                              index,
                                              sourceContext:
                                                  'library_favorites',
                                            );
                                            if (!context.mounted) return;
                                            Navigator.push(
                                              context,
                                              MaterialPageRoute(
                                                builder: (context) =>
                                                    PlayerPage(
                                                      songdata: nowplayingdata,
                                                      player: widget.player,
                                                    ),
                                              ),
                                            );
                                          },
                                        ),
                                      ),
                                    ),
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
                          );
                        },
                      )
                    : FutureBuilder(
                        future: Future(loadFavoriteSongs),
                        builder: (context, snapshot) {
                          if (favoriteSongs.isEmpty) {
                            return const Center(child: Text('No song found'));
                          }
                          return BlocBuilder<PlayIndex, int>(
                            builder: (context, playIndex) {
                              return Stack(
                                children: [
                                  ListView.builder(
                                    itemCount: favoriteSongs.length,
                                    itemBuilder: (context, int index) {
                                      return Padding(
                                        padding: const EdgeInsets.all(8),
                                        child: Material(
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                          color: isdark
                                              ? Colors.white10
                                              : Colors.purple[50],
                                          child: Padding(
                                            padding: const EdgeInsets.all(8),
                                            child: ListTile(
                                              title: Text(
                                                _unescape.convert(
                                                  favoriteSongs[index].title,
                                                ),
                                                maxLines: 1,
                                                style: TextStyle(
                                                  color: Color(activeColor),
                                                  fontWeight: FontWeight.bold,
                                                ),
                                              ),
                                              subtitle: Text(
                                                favoriteSongs[index]
                                                    .primaryArtists,
                                                maxLines: 2,
                                              ),
                                              leading: _buildLeadingArtwork(
                                                favoriteSongs[index].image,
                                                Color(activeColor),
                                              ),
                                              onTap: () async {
                                                await _playQueueFromSongs(
                                                  context,
                                                  favoriteSongs,
                                                  index,
                                                  sourceContext: 'favorites',
                                                );
                                                if (!context.mounted) return;
                                                Navigator.push(
                                                  context,
                                                  MaterialPageRoute(
                                                    builder: (context) =>
                                                        PlayerPage(
                                                          songdata:
                                                              nowplayingdata,
                                                          player: widget.player,
                                                        ),
                                                  ),
                                                );
                                              },
                                            ),
                                          ),
                                        ),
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
                              );
                            },
                          );
                        },
                      ),
              );
            },
          );
        },
      );
    }

    if (widget.playlistid == 'Search') {
      final normalized = widget.normalizedSongs;
      return BlocBuilder<ActiveColor, int>(
        builder: (context, activeColor) {
          return BlocBuilder<Apptheam, bool>(
            builder: (context, isdark) {
              if (normalized != null) {
                if (normalized.isEmpty) {
                  return const Center(child: Text('No song found'));
                }
                return ListView.builder(
                  itemCount: normalized.length,
                  itemBuilder: (context, int index) {
                    final song = normalized[index];
                    final artists = song.artists
                        .map((a) => a.name)
                        .where((name) => name.isNotEmpty)
                        .join(', ');
                    return Padding(
                      padding: const EdgeInsets.all(8),
                      child: Material(
                        borderRadius: BorderRadius.circular(8),
                        color: isdark ? Colors.white10 : Colors.purple[50],
                        child: Padding(
                          padding: const EdgeInsets.all(8),
                          child: ListTile(
                            title: Text(
                              _unescape.convert(song.title),
                              maxLines: 1,
                              style: TextStyle(
                                color: Color(activeColor),
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            subtitle: Text(
                              artists.isEmpty
                                  ? (song.album?.title ?? '')
                                  : artists,
                              maxLines: 2,
                            ),
                            leading: _buildLeadingArtwork(
                              song.artworkUrl ?? '',
                              Color(activeColor),
                            ),
                            trailing: PopupMenuButton<String>(
                              onSelected: (action) {
                                final playerBloc =
                                    _maybeRead<PlayerBloc>(context) ??
                                    (sl.isRegistered<PlayerBloc>()
                                        ? sl<PlayerBloc>()
                                        : null);
                                if (action == 'queue') {
                                  CatalogItemHelpers.enqueueSong(
                                    playerBloc,
                                    song,
                                    sourceContext: 'search',
                                  );
                                } else if (action == 'playlist') {
                                  showAddToUserPlaylistDialog(
                                    context,
                                    song: song,
                                  );
                                } else if (action == 'similar') {
                                  showSimilarTracksSheet(
                                    context,
                                    song: song,
                                    player: widget.player,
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
                                  value: 'similar',
                                  child: Text('Find Similar'),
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
                            onTap: () async {
                              await _playQueueFromNormalizedSongs(
                                context,
                                normalized,
                                index,
                                sourceContext: 'search',
                              );
                              if (!context.mounted) return;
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
                        ),
                      ),
                    );
                  },
                );
              }

              if (widget.searchdata.isEmpty) {
                return const Center(child: Text('No song found'));
              }
              return ListView.builder(
                itemCount: widget.searchdata.length,
                itemBuilder: (context, int index) {
                  return Padding(
                    padding: const EdgeInsets.all(8),
                    child: Material(
                      borderRadius: BorderRadius.circular(8),
                      color: isdark ? Colors.white10 : Colors.purple[50],
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: ListTile(
                          title: Text(
                            _unescape.convert(widget.searchdata[index].title),
                            maxLines: 1,
                            style: TextStyle(
                              color: Color(activeColor),
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          subtitle: Text(
                            widget.searchdata[index].primaryArtists,
                            maxLines: 2,
                          ),
                          leading: _buildLeadingArtwork(
                            widget.searchdata[index].image,
                            Color(activeColor),
                          ),
                          onTap: () async {
                            await _playQueueFromSongs(
                              context,
                              widget.searchdata,
                              index,
                              sourceContext: 'search',
                            );
                            if (!context.mounted) return;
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
                      ),
                    ),
                  );
                },
              );
            },
          );
        },
      );
    }

    return BlocBuilder<ActiveColor, int>(
      builder: (context, activeColor) {
        return BlocBuilder<Apptheam, bool>(
          builder: (context, isdark) {
            final playlistCubit = _activePlaylistCubit;
            return Scaffold(
              backgroundColor: isdark ? bgcolor : Colors.white,
              appBar: AppBar(
                backgroundColor: isdark ? bgcolor : Colors.white,
                title: Text(
                  widget.playlistTitle,
                  style: TextStyle(
                    color: Color(activeColor),
                    fontWeight: FontWeight.bold,
                    fontSize: 22,
                  ),
                ),
                actions: [
                  if (playlistCubit != null)
                    BlocBuilder<
                      ProviderPlaylistDetailCubit,
                      ProviderPlaylistDetailState
                    >(
                      bloc: playlistCubit,
                      builder: (context, playlistState) {
                        if (!playlistState.hasPlaylist) {
                          return const SizedBox.shrink();
                        }
                        return IconButton(
                          tooltip: playlistState.isSaved
                              ? 'Remove Saved Playlist'
                              : 'Save Playlist',
                          onPressed: playlistState.isTogglingSaved
                              ? null
                              : () => playlistCubit.toggleSaved(),
                          icon: Icon(
                            playlistState.isSaved
                                ? Icons.bookmark
                                : Icons.bookmark_border,
                            color: Color(activeColor),
                          ),
                        );
                      },
                    ),
                ],
              ),
              body: Stack(
                children: [
                  if (playlistCubit != null)
                    BlocBuilder<
                      ProviderPlaylistDetailCubit,
                      ProviderPlaylistDetailState
                    >(
                      bloc: playlistCubit,
                      builder: (context, playlistState) {
                        if (playlistState.isLoading) {
                          return const Center(
                            child: CircularProgressIndicator(),
                          );
                        }
                        if (playlistState.songs.isEmpty &&
                            (playlistState.status ==
                                    CatalogDetailStatus.error ||
                                playlistState.status ==
                                    CatalogDetailStatus.offline ||
                                playlistState.status ==
                                    CatalogDetailStatus.unavailable ||
                                playlistState.status ==
                                    CatalogDetailStatus.unauthenticated)) {
                          return Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  playlistState.error?.message ??
                                      'Unable to load playlist tracks.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(color: Color(activeColor)),
                                ),
                                const SizedBox(height: 12),
                                ElevatedButton(
                                  onPressed: () =>
                                      playlistCubit.refresh(full: true),
                                  child: const Text('Retry'),
                                ),
                              ],
                            ),
                          );
                        }
                        if (playlistState.songs.isEmpty) {
                          return const Center(child: Text('No song found'));
                        }
                        return ListView.builder(
                          itemCount: playlistState.songs.length,
                          itemBuilder: (context, int index) {
                            final song = playlistState.songs[index];
                            final artists = song.artists
                                .map((a) => a.name)
                                .where((name) => name.isNotEmpty)
                                .join(', ');
                            return Padding(
                              padding: const EdgeInsets.all(8),
                              child: Material(
                                borderRadius: BorderRadius.circular(8),
                                color: isdark
                                    ? Colors.white10
                                    : Colors.purple[50],
                                child: Padding(
                                  padding: const EdgeInsets.all(8),
                                  child: ListTile(
                                    title: Text(
                                      _unescape.convert(song.title),
                                      maxLines: 1,
                                      style: TextStyle(
                                        color: Color(activeColor),
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    subtitle: Text(artists, maxLines: 2),
                                    leading: _buildLeadingArtwork(
                                      song.artworkUrl ?? '',
                                      Color(activeColor),
                                    ),
                                    trailing: PopupMenuButton<String>(
                                      onSelected: (action) {
                                        final playerBloc =
                                            _maybeRead<PlayerBloc>(context) ??
                                            (sl.isRegistered<PlayerBloc>()
                                                ? sl<PlayerBloc>()
                                                : null);
                                        if (action == 'queue') {
                                          CatalogItemHelpers.enqueueSong(
                                            playerBloc,
                                            song,
                                            sourceContext:
                                                'provider_playlist:${widget.playlistid}',
                                          );
                                        } else if (action == 'playlist') {
                                          showAddToUserPlaylistDialog(
                                            context,
                                            song: song,
                                          );
                                        } else if (action == 'similar') {
                                          showSimilarTracksSheet(
                                            context,
                                            song: song,
                                            player: widget.player,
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
                                          value: 'similar',
                                          child: Text('Find Similar'),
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
                                    onTap: () async {
                                      await _playQueueFromNormalizedSongs(
                                        context,
                                        playlistState.songs,
                                        index,
                                        sourceContext:
                                            'provider_playlist:${widget.playlistid}',
                                      );
                                      if (!context.mounted) return;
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
                                ),
                              ),
                            );
                          },
                        );
                      },
                    )
                  else
                    FutureBuilder<List<JioSaavnSong>>(
                      future: _legacyFallbackFuture,
                      builder: (context, snapshot) {
                        final songdata =
                            snapshot.data ?? const <JioSaavnSong>[];
                        if (snapshot.connectionState ==
                            ConnectionState.waiting) {
                          return const Center(
                            child: CircularProgressIndicator(),
                          );
                        }
                        return ListView.builder(
                          itemCount: songdata.length,
                          itemBuilder: (context, int index) {
                            return Padding(
                              padding: const EdgeInsets.all(8),
                              child: Material(
                                borderRadius: BorderRadius.circular(8),
                                color: isdark
                                    ? Colors.white10
                                    : Colors.purple[50],
                                child: Padding(
                                  padding: const EdgeInsets.all(8),
                                  child: ListTile(
                                    title: Text(
                                      _unescape.convert(songdata[index].title),
                                      maxLines: 1,
                                      style: TextStyle(
                                        color: Color(activeColor),
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    subtitle: Text(
                                      songdata[index].primaryArtists,
                                      maxLines: 2,
                                    ),
                                    leading: _buildLeadingArtwork(
                                      songdata[index].image,
                                      Color(activeColor),
                                    ),
                                    onTap: () async {
                                      await _playQueueFromSongs(
                                        context,
                                        songdata,
                                        index,
                                        sourceContext:
                                            'playlist:${widget.playlistid}',
                                      );
                                      if (!context.mounted) return;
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
            );
          },
        );
      },
    );
  }
}
