import 'package:boycott_subscription/Bloc/bloc_model.dart';
import 'package:boycott_subscription/Song_Data/playingSong.dart';
import 'package:boycott_subscription/Ui/download_quality_dialog.dart';
import 'package:boycott_subscription/Ui/miniPlayer.dart';
import 'package:boycott_subscription/Ui/player_page.dart';
import 'package:boycott_subscription/Ui/playlist_picker_dialog.dart';
import 'package:boycott_subscription/Ui/glass_components.dart';
import 'package:boycott_subscription/Ui/glass_surface.dart';
import 'package:boycott_subscription/app/di/injection.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_cubit.dart';
import 'package:boycott_subscription/features/catalog/cubit/album_detail_cubit.dart';
import 'package:boycott_subscription/features/catalog/cubit/album_detail_state.dart';
import 'package:boycott_subscription/features/catalog/cubit/artist_detail_cubit.dart';
import 'package:boycott_subscription/features/catalog/cubit/artist_detail_state.dart';
import 'package:boycott_subscription/features/catalog/cubit/catalog_detail_status.dart';
import 'package:boycott_subscription/features/catalog/repositories/catalog_repository.dart';
import 'package:boycott_subscription/features/catalog/utils/catalog_item_helpers.dart';
import 'package:boycott_subscription/features/library/repositories/library_repository.dart';
import 'package:boycott_subscription/features/playback/bloc/player_bloc.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:html_unescape/html_unescape.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';

T? _maybeRead<T extends Object>(BuildContext context) {
  try {
    return context.read<T>();
  } catch (_) {
    return null;
  }
}

/// Album detail screen powered by [AlbumDetailCubit] and [PlayerBloc].
class AlbumDetailPage extends StatefulWidget {
  const AlbumDetailPage({
    super.key,
    required this.albumId,
    required this.player,
    this.initialTitle,
    this.albumDetailCubit,
  });

  final String albumId;
  final AudioPlayer player;
  final String? initialTitle;
  final AlbumDetailCubit? albumDetailCubit;

  @override
  State<AlbumDetailPage> createState() => _AlbumDetailPageState();
}

class _AlbumDetailPageState extends State<AlbumDetailPage> {
  final HtmlUnescape _unescape = HtmlUnescape();
  AlbumDetailCubit? _ownedCubit;
  late final AlbumDetailCubit? _cubit;
  bool _initialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;

    if (widget.albumDetailCubit != null) {
      _cubit = widget.albumDetailCubit;
    } else if (sl.isRegistered<AlbumDetailCubit>()) {
      _ownedCubit = sl<AlbumDetailCubit>();
      _cubit = _ownedCubit;
    } else if (sl.isRegistered<CatalogRepository>()) {
      _ownedCubit = AlbumDetailCubit(
        catalogRepository: sl<CatalogRepository>(),
        libraryRepository: sl.isRegistered<LibraryRepository>()
            ? sl<LibraryRepository>()
            : null,
        authCubit:
            _maybeRead<AuthCubit>(context) ??
            (sl.isRegistered<AuthCubit>() ? sl<AuthCubit>() : null),
        playerBloc:
            _maybeRead<PlayerBloc>(context) ??
            (sl.isRegistered<PlayerBloc>() ? sl<PlayerBloc>() : null),
      );
      _cubit = _ownedCubit;
    } else {
      _cubit = null;
    }
    _cubit?.loadAlbum(widget.albumId);
  }

  @override
  void dispose() {
    _ownedCubit?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<ActiveColor, int>(
      builder: (context, activeColor) {
        return BlocBuilder<Apptheam, bool>(
          builder: (context, isdark) {
            final cubit = _cubit;
            return Scaffold(
              backgroundColor: Colors.transparent,
              appBar: AppBar(
                backgroundColor: Colors.transparent,
                flexibleSpace: GlassAppBarBackground(isDark: isdark),
                title: Text(
                  _unescape.convert(widget.initialTitle ?? 'Album'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Color(activeColor),
                    fontWeight: FontWeight.bold,
                    fontSize: 22,
                  ),
                ),
                actions: [
                  if (cubit != null)
                    BlocBuilder<AlbumDetailCubit, AlbumDetailState>(
                      bloc: cubit,
                      builder: (context, state) {
                        if (!state.hasAlbum) {
                          return const SizedBox.shrink();
                        }
                        return Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: state.isSaved
                                  ? 'Remove Album'
                                  : 'Save Album',
                              onPressed: state.isTogglingSaved
                                  ? null
                                  : () => cubit.toggleSaved(),
                              icon: Icon(
                                state.isSaved
                                    ? Icons.bookmark
                                    : Icons.bookmark_border,
                                color: Color(activeColor),
                              ),
                            ),
                            if (state.hasSongs)
                              IconButton(
                                tooltip: 'Play Album',
                                onPressed: () {
                                  nowplayingdata = state.songs
                                      .map(CatalogItemHelpers.toLegacySong)
                                      .toList(growable: false);
                                  _maybeRead<PlayIndex>(context)?.playindex(0);
                                  cubit.playAlbum();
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
                                  color: Color(activeColor),
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                ],
              ),
              body: GlassBackdrop(
                isDark: isdark,
                accentColor: Color(activeColor),
                child: Stack(
                  children: [
                    if (cubit == null)
                      const Center(child: Text('Album details unavailable'))
                    else
                      BlocConsumer<AlbumDetailCubit, AlbumDetailState>(
                        bloc: cubit,
                        listenWhen: (prev, curr) =>
                            prev.libraryError != curr.libraryError &&
                            curr.libraryError != null,
                        listener: (context, state) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(state.libraryError!.message),
                            ),
                          );
                        },
                        builder: (context, state) {
                          if (state.isLoading) {
                            return const Center(
                              child: CircularProgressIndicator(),
                            );
                          }
                          if (!state.hasAlbum &&
                              (state.status == CatalogDetailStatus.error ||
                                  state.status == CatalogDetailStatus.offline ||
                                  state.status ==
                                      CatalogDetailStatus.unavailable ||
                                  state.status ==
                                      CatalogDetailStatus.unauthenticated)) {
                            return Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    state.error?.message ??
                                        'Unable to load album.',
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
                          final songs = state.songs;
                          final album = state.album;
                          final accent = Color(activeColor);
                          final albumTitle = _unescape.convert(
                            album?.title ?? widget.initialTitle ?? 'Album',
                          );
                          final albumArtwork = album?.artworkUrl ?? '';
                          final albumSubtitle = [
                            if ((album?.subtitle ?? '').trim().isNotEmpty)
                              _unescape.convert(album!.subtitle!),
                            if ((album?.year ?? '').trim().isNotEmpty)
                              album!.year!,
                            if (songs.isNotEmpty)
                              '${songs.length} ${songs.length == 1 ? 'song' : 'songs'}',
                          ].join(' · ');

                          if (songs.isEmpty) {
                            return GlassEmptyState(
                              icon: Icons.album_rounded,
                              title: 'No songs found',
                              message:
                                  'This album does not have playable tracks right now.',
                              accentColor: accent,
                              isDark: isdark,
                            );
                          }
                          return ListView.builder(
                            padding: const EdgeInsets.only(bottom: 100),
                            itemCount: songs.length + 1,
                            itemBuilder: (context, rawIndex) {
                              if (rawIndex == 0) {
                                return Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    16,
                                    14,
                                    16,
                                    10,
                                  ),
                                  child: GlassSurface(
                                    isDark: isdark,
                                    borderRadius: 26,
                                    blur: 24,
                                    strongBorder: true,
                                    tint: accent,
                                    padding: const EdgeInsets.all(18),
                                    child: Row(
                                      children: [
                                        ClipRRect(
                                          borderRadius: BorderRadius.circular(
                                            18,
                                          ),
                                          child: Container(
                                            width: 96,
                                            height: 96,
                                            color: accent.withValues(
                                              alpha: 0.16,
                                            ),
                                            child:
                                                albumArtwork.trim().isNotEmpty
                                                ? Image.network(
                                                    albumArtwork,
                                                    fit: BoxFit.cover,
                                                    errorBuilder: (_, _, _) =>
                                                        Icon(
                                                          Icons.album_rounded,
                                                          size: 42,
                                                          color: accent,
                                                        ),
                                                  )
                                                : Icon(
                                                    Icons.album_rounded,
                                                    size: 42,
                                                    color: accent,
                                                  ),
                                          ),
                                        ),
                                        const SizedBox(width: 16),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                albumTitle,
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  color:
                                                      GlassPalette.primaryText(
                                                        isdark,
                                                      ),
                                                  fontSize: 20,
                                                  fontWeight: FontWeight.w800,
                                                  letterSpacing: -0.4,
                                                ),
                                              ),
                                              if (albumSubtitle.isNotEmpty) ...[
                                                const SizedBox(height: 4),
                                                Text(
                                                  albumSubtitle,
                                                  maxLines: 2,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    color:
                                                        GlassPalette.secondaryText(
                                                          isdark,
                                                        ),
                                                    fontSize: 13,
                                                  ),
                                                ),
                                              ],
                                              const SizedBox(height: 12),
                                              Wrap(
                                                spacing: 8,
                                                runSpacing: 8,
                                                children: [
                                                  FilledButton.icon(
                                                    onPressed: () {
                                                      nowplayingdata = songs
                                                          .map(
                                                            CatalogItemHelpers
                                                                .toLegacySong,
                                                          )
                                                          .toList(
                                                            growable: false,
                                                          );
                                                      _maybeRead<PlayIndex>(
                                                        context,
                                                      )?.playindex(0);
                                                      cubit.playAlbum();
                                                      Navigator.push(
                                                        context,
                                                        MaterialPageRoute(
                                                          builder: (_) =>
                                                              PlayerPage(
                                                                songdata:
                                                                    nowplayingdata,
                                                                player: widget
                                                                    .player,
                                                              ),
                                                        ),
                                                      );
                                                    },
                                                    icon: const Icon(
                                                      Icons.play_arrow_rounded,
                                                      size: 18,
                                                    ),
                                                    label: const Text(
                                                      'Play All',
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              }
                              final index = rawIndex - 1;
                              final song = songs[index];
                              final artists = song.artists
                                  .map((a) => a.name)
                                  .where((n) => n.isNotEmpty)
                                  .join(', ');
                              return GlassTrackRow(
                                title: _unescape.convert(song.title),
                                subtitle: artists,
                                leadingIndex: index + 1,
                                accentColor: accent,
                                isDark: isdark,
                                trailing: PopupMenuButton<String>(
                                  tooltip:
                                      'More options for ${_unescape.convert(song.title)}',
                                  onSelected: (action) {
                                    if (action == 'queue') {
                                      cubit.addTrackToQueue(song);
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
                                  nowplayingdata = songs
                                      .map(CatalogItemHelpers.toLegacySong)
                                      .toList(growable: false);
                                  _maybeRead<PlayIndex>(
                                    context,
                                  )?.playindex(index);
                                  cubit.playAlbum(startIndex: index);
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

/// Artist detail screen powered by [ArtistDetailCubit] and [PlayerBloc].
class ArtistDetailPage extends StatefulWidget {
  const ArtistDetailPage({
    super.key,
    required this.artistId,
    required this.player,
    this.initialName,
    this.artistDetailCubit,
  });

  final String artistId;
  final AudioPlayer player;
  final String? initialName;
  final ArtistDetailCubit? artistDetailCubit;

  @override
  State<ArtistDetailPage> createState() => _ArtistDetailPageState();
}

class _ArtistDetailPageState extends State<ArtistDetailPage> {
  final HtmlUnescape _unescape = HtmlUnescape();
  ArtistDetailCubit? _ownedCubit;
  late final ArtistDetailCubit? _cubit;
  bool _initialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;

    if (widget.artistDetailCubit != null) {
      _cubit = widget.artistDetailCubit;
    } else if (sl.isRegistered<ArtistDetailCubit>()) {
      _ownedCubit = sl<ArtistDetailCubit>();
      _cubit = _ownedCubit;
    } else if (sl.isRegistered<CatalogRepository>()) {
      _ownedCubit = ArtistDetailCubit(
        catalogRepository: sl<CatalogRepository>(),
        libraryRepository: sl.isRegistered<LibraryRepository>()
            ? sl<LibraryRepository>()
            : null,
        authCubit:
            _maybeRead<AuthCubit>(context) ??
            (sl.isRegistered<AuthCubit>() ? sl<AuthCubit>() : null),
        playerBloc:
            _maybeRead<PlayerBloc>(context) ??
            (sl.isRegistered<PlayerBloc>() ? sl<PlayerBloc>() : null),
      );
      _cubit = _ownedCubit;
    } else {
      _cubit = null;
    }
    _cubit?.loadArtist(widget.artistId);
  }

  @override
  void dispose() {
    _ownedCubit?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<ActiveColor, int>(
      builder: (context, activeColor) {
        return BlocBuilder<Apptheam, bool>(
          builder: (context, isdark) {
            final cubit = _cubit;
            return Scaffold(
              backgroundColor: Colors.transparent,
              appBar: AppBar(
                backgroundColor: Colors.transparent,
                flexibleSpace: GlassAppBarBackground(isDark: isdark),
                title: Text(
                  _unescape.convert(widget.initialName ?? 'Artist'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Color(activeColor),
                    fontWeight: FontWeight.bold,
                    fontSize: 22,
                  ),
                ),
                actions: [
                  if (cubit != null)
                    BlocBuilder<ArtistDetailCubit, ArtistDetailState>(
                      bloc: cubit,
                      builder: (context, state) {
                        if (!state.hasArtist) {
                          return const SizedBox.shrink();
                        }
                        return TextButton.icon(
                          onPressed: state.isTogglingFollow
                              ? null
                              : () => cubit.toggleFollow(),
                          icon: Icon(
                            state.isFollowed
                                ? Icons.person_remove_outlined
                                : Icons.person_add_outlined,
                            color: Color(activeColor),
                          ),
                          label: Text(
                            state.isFollowed ? 'Following' : 'Follow',
                            style: TextStyle(color: Color(activeColor)),
                          ),
                        );
                      },
                    ),
                ],
              ),
              body: GlassBackdrop(
                isDark: isdark,
                accentColor: Color(activeColor),
                child: Stack(
                  children: [
                    if (cubit == null)
                      const Center(child: Text('Artist details unavailable'))
                    else
                      BlocConsumer<ArtistDetailCubit, ArtistDetailState>(
                        bloc: cubit,
                        listenWhen: (prev, curr) =>
                            prev.libraryError != curr.libraryError &&
                            curr.libraryError != null,
                        listener: (context, state) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(state.libraryError!.message),
                            ),
                          );
                        },
                        builder: (context, state) {
                          if (state.isLoading) {
                            return const Center(
                              child: CircularProgressIndicator(),
                            );
                          }
                          if (!state.hasArtist &&
                              (state.status == CatalogDetailStatus.error ||
                                  state.status == CatalogDetailStatus.offline ||
                                  state.status ==
                                      CatalogDetailStatus.unavailable ||
                                  state.status ==
                                      CatalogDetailStatus.unauthenticated)) {
                            return Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    state.error?.message ??
                                        'Unable to load artist.',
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
                          final songs = state.songs.isNotEmpty
                              ? state.songs
                              : state.topSongs;
                          final accent = Color(activeColor);
                          final artist = state.artist;
                          final artistName = _unescape.convert(
                            artist?.name ?? widget.initialName ?? 'Artist',
                          );
                          final artistArtwork = artist?.artworkUrl ?? '';

                          if (songs.isEmpty && state.topAlbums.isEmpty) {
                            return GlassEmptyState(
                              icon: Icons.person_rounded,
                              title: 'No songs found',
                              message:
                                  'This artist does not have playable releases available right now.',
                              accentColor: accent,
                              isDark: isdark,
                            );
                          }
                          return ListView(
                            padding: const EdgeInsets.only(bottom: 100),
                            children: [
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  10,
                                  16,
                                  4,
                                ),
                                child: GlassSurface(
                                  isDark: isdark,
                                  borderRadius: 22,
                                  blur: 24,
                                  strongBorder: true,
                                  tint: accent,
                                  padding: const EdgeInsets.all(14),
                                  child: Row(
                                    children: [
                                      ClipOval(
                                        child: Container(
                                          width: 64,
                                          height: 64,
                                          color: accent.withValues(alpha: 0.16),
                                          child: artistArtwork.trim().isNotEmpty
                                              ? Image.network(
                                                  artistArtwork,
                                                  fit: BoxFit.cover,
                                                  errorBuilder: (_, _, _) =>
                                                      Icon(
                                                        Icons.person_rounded,
                                                        size: 40,
                                                        color: accent,
                                                      ),
                                                )
                                              : Icon(
                                                  Icons.person_rounded,
                                                  size: 40,
                                                  color: accent,
                                                ),
                                        ),
                                      ),
                                      const SizedBox(width: 16),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              artistName,
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: GlassPalette.primaryText(
                                                  isdark,
                                                ),
                                                fontSize: 22,
                                                fontWeight: FontWeight.w800,
                                                letterSpacing: -0.4,
                                              ),
                                            ),
                                            const SizedBox(height: 4),
                                            Text(
                                              '${songs.length} songs${state.topAlbums.isNotEmpty ? ' · ${state.topAlbums.length} albums' : ''}',
                                              style: TextStyle(
                                                color:
                                                    GlassPalette.secondaryText(
                                                      isdark,
                                                    ),
                                                fontSize: 13,
                                              ),
                                            ),
                                            if (songs.isNotEmpty) ...[
                                              const SizedBox(height: 10),
                                              FilledButton.icon(
                                                onPressed: () {
                                                  nowplayingdata = songs
                                                      .map(
                                                        CatalogItemHelpers
                                                            .toLegacySong,
                                                      )
                                                      .toList(growable: false);
                                                  _maybeRead<PlayIndex>(
                                                    context,
                                                  )?.playindex(0);
                                                  if (state.songs.isNotEmpty) {
                                                    cubit.playCatalogSongs(
                                                      startIndex: 0,
                                                    );
                                                  } else {
                                                    cubit.playTopSongs(
                                                      startIndex: 0,
                                                    );
                                                  }
                                                  Navigator.push(
                                                    context,
                                                    MaterialPageRoute(
                                                      builder: (_) =>
                                                          PlayerPage(
                                                            songdata:
                                                                nowplayingdata,
                                                            player:
                                                                widget.player,
                                                          ),
                                                    ),
                                                  );
                                                },
                                                icon: const Icon(
                                                  Icons.play_arrow_rounded,
                                                  size: 18,
                                                ),
                                                label: const Text('Play Top'),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              if (state.topAlbums.isNotEmpty) ...[
                                GlassSectionHeader(
                                  title: 'Top Albums',
                                  accentColor: accent,
                                  isDark: isdark,
                                  padding: const EdgeInsets.fromLTRB(
                                    16,
                                    10,
                                    16,
                                    6,
                                  ),
                                ),
                                SizedBox(
                                  height: 170,
                                  child: ListView.separated(
                                    scrollDirection: Axis.horizontal,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                    ),
                                    itemCount: state.topAlbums.length,
                                    separatorBuilder: (_, _) =>
                                        const SizedBox(width: 12),
                                    itemBuilder: (context, index) {
                                      final album = state.topAlbums[index];
                                      final albumTitle = _unescape.convert(
                                        album.title,
                                      );
                                      return Semantics(
                                        button: true,
                                        label: 'Open album $albumTitle',
                                        excludeSemantics: true,
                                        child: GlassMediaCard(
                                          title: albumTitle,
                                          subtitle: album.year ?? 'Album',
                                          artworkUrl: album.artworkUrl,
                                          fallbackIcon: Icons.album_rounded,
                                          accentColor: accent,
                                          isDark: isdark,
                                          width: 138,
                                          artworkHeight: 74,
                                          onTap: () {
                                            final id =
                                                CatalogItemHelpers.effectiveAlbumId(
                                                  album,
                                                );
                                            if (id.isEmpty) return;
                                            Navigator.push(
                                              context,
                                              MaterialPageRoute(
                                                builder: (_) => AlbumDetailPage(
                                                  albumId: id,
                                                  player: widget.player,
                                                  initialTitle: album.title,
                                                ),
                                              ),
                                            );
                                          },
                                        ),
                                      );
                                    },
                                  ),
                                ),
                              ],
                              GlassSectionHeader(
                                title: 'Songs',
                                accentColor: accent,
                                isDark: isdark,
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  10,
                                  16,
                                  4,
                                ),
                              ),
                              ...List.generate(songs.length, (index) {
                                final song = songs[index];
                                final artists = song.artists
                                    .map((a) => a.name)
                                    .where((n) => n.isNotEmpty)
                                    .join(', ');
                                return GlassTrackRow(
                                  title: _unescape.convert(song.title),
                                  subtitle: artists,
                                  artworkUrl: song.artworkUrl,
                                  leadingIndex: index + 1,
                                  accentColor: accent,
                                  isDark: isdark,
                                  trailing: PopupMenuButton<String>(
                                    tooltip:
                                        'More options for ${_unescape.convert(song.title)}',
                                    onSelected: (action) {
                                      if (action == 'queue') {
                                        cubit.addSongToQueue(song);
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
                                    nowplayingdata = songs
                                        .map(CatalogItemHelpers.toLegacySong)
                                        .toList(growable: false);
                                    _maybeRead<PlayIndex>(
                                      context,
                                    )?.playindex(index);
                                    if (state.songs.isNotEmpty) {
                                      cubit.playCatalogSongs(startIndex: index);
                                    } else {
                                      cubit.playTopSongs(startIndex: index);
                                    }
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
                              }),
                              if (state.hasMoreSongs)
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 12,
                                    horizontal: 24,
                                  ),
                                  child: ElevatedButton(
                                    onPressed: state.isLoadingMoreSongs
                                        ? null
                                        : () => cubit.loadMoreSongs(),
                                    child: Text(
                                      state.isLoadingMoreSongs
                                          ? 'Loading...'
                                          : 'Load More',
                                    ),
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
            );
          },
        );
      },
    );
  }
}
