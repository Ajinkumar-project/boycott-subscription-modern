import 'dart:async';

import 'package:boycott_subscription/Bloc/bloc_model.dart';
import 'package:boycott_subscription/Song_Data/playingSong.dart';
import 'package:boycott_subscription/Ui/catalog_detail_pages.dart';
import 'package:boycott_subscription/Ui/glass_components.dart';
import 'package:boycott_subscription/Ui/glass_surface.dart';
import 'package:boycott_subscription/Ui/miniPlayer.dart';
import 'package:boycott_subscription/Ui/player_page.dart';
import 'package:boycott_subscription/Ui/song_list.dart';
import 'package:boycott_subscription/app/di/injection.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/features/catalog/utils/catalog_item_helpers.dart';
import 'package:boycott_subscription/features/search/repositories/search_repository.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:html_unescape/html_unescape.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';

/// Descriptor for a browseable genre or mood tile backed by Search APIs.
class GenreCategorySpec {
  const GenreCategorySpec({
    required this.name,
    required this.query,
    required this.tagline,
    required this.icon,
    required this.accentColor,
  });

  final String name;
  final String query;
  final String tagline;
  final IconData icon;
  final Color accentColor;
}

/// Curated genre & mood entries routed through existing catalog search APIs.
const List<GenreCategorySpec> kDefaultGenres = <GenreCategorySpec>[
  GenreCategorySpec(
    name: 'Pop',
    query: 'pop hits',
    tagline: 'Bright hooks and chart-topping melodies',
    icon: Icons.auto_awesome_rounded,
    accentColor: Color(0xFFFF3B6B),
  ),
  GenreCategorySpec(
    name: 'Hip-Hop',
    query: 'hip hop',
    tagline: 'Heavy beats, lyricism, and street classics',
    icon: Icons.graphic_eq_rounded,
    accentColor: Color(0xFFF59E0B),
  ),
  GenreCategorySpec(
    name: 'Electronic',
    query: 'electronic dance',
    tagline: 'Synthscapes, late-night pulses, and club energy',
    icon: Icons.bolt_rounded,
    accentColor: Color(0xFF06B6D4),
  ),
  GenreCategorySpec(
    name: 'Rock',
    query: 'rock anthems',
    tagline: 'Guitars, live drums, and timeless grit',
    icon: Icons.album_rounded,
    accentColor: Color(0xFFEF4444),
  ),
  GenreCategorySpec(
    name: 'Chill & Lo-Fi',
    query: 'lofi chill',
    tagline: 'Warm textures for focus and winding down',
    icon: Icons.nightlight_round,
    accentColor: Color(0xFF8B5CF6),
  ),
  GenreCategorySpec(
    name: 'R&B & Soul',
    query: 'rnb soul',
    tagline: 'Smooth grooves and late-night vocals',
    icon: Icons.favorite_rounded,
    accentColor: Color(0xFFEC4899),
  ),
  GenreCategorySpec(
    name: 'Indie',
    query: 'indie music',
    tagline: 'Fresh voices and bedroom studio gems',
    icon: Icons.explore_rounded,
    accentColor: Color(0xFF10B981),
  ),
  GenreCategorySpec(
    name: 'Workout',
    query: 'workout energy',
    tagline: 'High-tempo tracks built to keep you moving',
    icon: Icons.directions_run_rounded,
    accentColor: Color(0xFF3B82F6),
  ),
];

/// Genre exploration screen powered by existing Search APIs (since the backend
/// does not expose a dedicated `/api/genres/` endpoint).
class GenreDetailPage extends StatefulWidget {
  const GenreDetailPage({
    super.key,
    required this.genre,
    required this.player,
    this.searchRepository,
  });

  final GenreCategorySpec genre;
  final AudioPlayer player;
  final SearchRepository? searchRepository;

  @override
  State<GenreDetailPage> createState() => _GenreDetailPageState();
}

class _GenreDetailPageState extends State<GenreDetailPage> {
  final HtmlUnescape _unescape = HtmlUnescape();
  bool _loading = true;
  String? _error;
  List<NormalizedSong> _songs = const <NormalizedSong>[];
  List<NormalizedAlbum> _albums = const <NormalizedAlbum>[];
  List<NormalizedArtist> _artists = const <NormalizedArtist>[];
  List<NormalizedPlaylist> _playlists = const <NormalizedPlaylist>[];

  SearchRepository? get _repo {
    if (widget.searchRepository != null) return widget.searchRepository;
    try {
      return context.read<SearchRepository>();
    } catch (_) {}
    if (sl.isRegistered<SearchRepository>()) return sl<SearchRepository>();
    return null;
  }

  @override
  void initState() {
    super.initState();
    unawaited(_loadGenre());
  }

  Future<void> _loadGenre() async {
    final repo = _repo;
    if (repo == null) {
      setState(() {
        _loading = false;
        _error = 'Search service is unavailable right now.';
      });
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final q = widget.genre.query;
      final results = await Future.wait<dynamic>([
        repo.searchSongs(query: q, pageSize: 12),
        repo.searchAlbums(query: q, pageSize: 8),
        repo.searchArtists(query: q, pageSize: 8),
        repo.searchPlaylists(query: q, pageSize: 8),
      ]);
      if (!mounted) return;
      setState(() {
        _songs = (results[0] as dynamic).items as List<NormalizedSong>;
        _albums = (results[1] as dynamic).items as List<NormalizedAlbum>;
        _artists = (results[2] as dynamic).items as List<NormalizedArtist>;
        _playlists = (results[3] as dynamic).items as List<NormalizedPlaylist>;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error =
            'Unable to load ${widget.genre.name} picks right now. Retry when connected.';
      });
    }
  }

  void _playSong(NormalizedSong song, int index) {
    nowplayingdata = _songs
        .map(CatalogItemHelpers.toLegacySong)
        .toList(growable: false);
    try {
      context.read<PlayIndex>().playindex(index);
    } catch (_) {}
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            PlayerPage(songdata: nowplayingdata, player: widget.player),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final genreAccent = widget.genre.accentColor;
    final related = kDefaultGenres
        .where((g) => g.name != widget.genre.name)
        .toList(growable: false);

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        flexibleSpace: GlassAppBarBackground(isDark: isDark),
        title: Text(widget.genre.name),
      ),
      body: GlassBackdrop(
        isDark: isDark,
        accentColor: genreAccent,
        child: Stack(
          children: [
            RefreshIndicator(
              onRefresh: _loadGenre,
              child: ListView(
                padding: const EdgeInsets.only(bottom: 108),
                children: [
                  // Hero genre banner
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                    child: GlassSurface(
                      isDark: isDark,
                      borderRadius: 26,
                      blur: 24,
                      strongBorder: true,
                      tint: genreAccent,
                      padding: const EdgeInsets.all(22),
                      child: Row(
                        children: [
                          Container(
                            width: 64,
                            height: 64,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(20),
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [
                                  genreAccent,
                                  genreAccent.withValues(alpha: 0.65),
                                ],
                              ),
                            ),
                            child: Icon(
                              widget.genre.icon,
                              size: 32,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  widget.genre.name,
                                  style: TextStyle(
                                    color: GlassPalette.primaryText(isDark),
                                    fontSize: 24,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.5,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  widget.genre.tagline,
                                  style: TextStyle(
                                    color: GlassPalette.secondaryText(isDark),
                                    fontSize: 13.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (_loading) ...[
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: Column(
                        children: [
                          GlassSkeleton(height: 58, borderRadius: 16),
                          SizedBox(height: 10),
                          GlassSkeleton(height: 58, borderRadius: 16),
                          SizedBox(height: 10),
                          GlassSkeleton(height: 58, borderRadius: 16),
                        ],
                      ),
                    ),
                  ] else if (_error != null) ...[
                    GlassErrorState(
                      message: _error!,
                      accentColor: genreAccent,
                      onRetry: _loadGenre,
                    ),
                  ] else ...[
                    if (_songs.isNotEmpty) ...[
                      GlassSectionHeader(
                        title: 'Popular Songs',
                        subtitle:
                            '${_songs.length} picks in ${widget.genre.name}',
                        accentColor: genreAccent,
                        isDark: isDark,
                      ),
                      for (var i = 0; i < _songs.length; i++)
                        GlassTrackRow(
                          title: _unescape.convert(_songs[i].title),
                          subtitle: _unescape.convert(
                            _songs[i].artists
                                .map((a) => a.name)
                                .where((n) => n.isNotEmpty)
                                .join(', '),
                          ),
                          artworkUrl: _songs[i].artworkUrl,
                          leadingIndex: i + 1,
                          accentColor: genreAccent,
                          isDark: isDark,
                          onTap: () => _playSong(_songs[i], i),
                        ),
                    ],
                    if (_albums.isNotEmpty) ...[
                      GlassSectionHeader(
                        title: 'Featured Albums',
                        accentColor: genreAccent,
                        isDark: isDark,
                      ),
                      SizedBox(
                        height: 224,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          itemCount: _albums.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 12),
                          itemBuilder: (context, index) {
                            final album = _albums[index];
                            return GlassMediaCard(
                              title: _unescape.convert(album.title),
                              subtitle: _unescape.convert(
                                album.subtitle ?? album.year ?? 'Album',
                              ),
                              artworkUrl: album.artworkUrl,
                              fallbackIcon: Icons.album_rounded,
                              accentColor: genreAccent,
                              isDark: isDark,
                              onTap: () {
                                Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => AlbumDetailPage(
                                      albumId: album.id,
                                      initialTitle: album.title,
                                      player: widget.player,
                                    ),
                                  ),
                                );
                              },
                            );
                          },
                        ),
                      ),
                    ],
                    if (_artists.isNotEmpty) ...[
                      GlassSectionHeader(
                        title: 'Artists',
                        accentColor: genreAccent,
                        isDark: isDark,
                      ),
                      SizedBox(
                        height: 212,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          itemCount: _artists.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 12),
                          itemBuilder: (context, index) {
                            final artist = _artists[index];
                            return GlassMediaCard(
                              title: _unescape.convert(artist.name),
                              subtitle: 'Artist',
                              artworkUrl: artist.artworkUrl,
                              fallbackIcon: Icons.person_rounded,
                              accentColor: genreAccent,
                              isDark: isDark,
                              width: 148,
                              artworkHeight: 128,
                              circular: true,
                              onTap: () {
                                Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => ArtistDetailPage(
                                      artistId: artist.id,
                                      initialName: artist.name,
                                      player: widget.player,
                                    ),
                                  ),
                                );
                              },
                            );
                          },
                        ),
                      ),
                    ],
                    if (_playlists.isNotEmpty) ...[
                      GlassSectionHeader(
                        title: 'Curated Playlists',
                        accentColor: genreAccent,
                        isDark: isDark,
                      ),
                      SizedBox(
                        height: 224,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          itemCount: _playlists.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 12),
                          itemBuilder: (context, index) {
                            final playlist = _playlists[index];
                            return GlassMediaCard(
                              title: _unescape.convert(playlist.title),
                              subtitle: _unescape.convert(
                                playlist.subtitle ?? 'Playlist',
                              ),
                              artworkUrl: playlist.artworkUrl,
                              fallbackIcon: Icons.queue_music_rounded,
                              accentColor: genreAccent,
                              isDark: isDark,
                              onTap: () {
                                Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => SongListView(
                                      playlistid: playlist.id,
                                      playlistTitle: playlist.title,
                                      player: widget.player,
                                      searchdata: const [],
                                    ),
                                  ),
                                );
                              },
                            );
                          },
                        ),
                      ),
                    ],
                    if (_songs.isEmpty &&
                        _albums.isEmpty &&
                        _artists.isEmpty &&
                        _playlists.isEmpty)
                      GlassEmptyState(
                        icon: widget.genre.icon,
                        title: 'No ${widget.genre.name} results yet',
                        message:
                            'Sign in or check your connection to explore live catalog results.',
                        accentColor: genreAccent,
                        actionLabel: 'Retry',
                        onAction: _loadGenre,
                      ),
                  ],
                  // Related genres strip
                  GlassSectionHeader(
                    title: 'Explore More Genres',
                    accentColor: genreAccent,
                    isDark: isDark,
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        for (final item in related)
                          ActionChip(
                            avatar: Icon(
                              item.icon,
                              size: 16,
                              color: item.accentColor,
                            ),
                            label: Text(item.name),
                            onPressed: () {
                              Navigator.of(context).pushReplacement(
                                MaterialPageRoute<void>(
                                  builder: (_) => GenreDetailPage(
                                    genre: item,
                                    player: widget.player,
                                    searchRepository: widget.searchRepository,
                                  ),
                                ),
                              );
                            },
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Align(
              alignment: const Alignment(0, 0.95),
              child: Miniplayer(player: widget.player, color: genreAccent),
            ),
          ],
        ),
      ),
    );
  }
}
