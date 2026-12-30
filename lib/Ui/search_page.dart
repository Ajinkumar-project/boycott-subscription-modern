import 'package:boycott_subscription/Bloc/bloc_model.dart';
import 'package:boycott_subscription/Song_Data/playingSong.dart';
import 'package:boycott_subscription/Ui/catalog_detail_pages.dart';
import 'package:boycott_subscription/Ui/genre_detail_page.dart';
import 'package:boycott_subscription/Ui/glass_components.dart';
import 'package:boycott_subscription/Ui/glass_surface.dart';
import 'package:boycott_subscription/Ui/miniPlayer.dart';
import 'package:boycott_subscription/Ui/player_page.dart';
import 'package:boycott_subscription/Ui/song_list.dart';
import 'package:boycott_subscription/app/di/injection.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/features/catalog/utils/catalog_item_helpers.dart';
import 'package:boycott_subscription/features/search/cubit/search_cubit.dart';
import 'package:boycott_subscription/features/search/cubit/search_state.dart';
import 'package:boycott_subscription/features/search/models/search_models.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:html_unescape/html_unescape.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';

/// Dedicated in-shell Liquid Glass Search & Browse experience.
class SearchPage extends StatefulWidget {
  const SearchPage({
    super.key,
    required this.player,
    this.searchCubit,
    this.initialQuery,
  });

  final AudioPlayer player;
  final SearchCubit? searchCubit;
  final String? initialQuery;

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  final HtmlUnescape _unescape = HtmlUnescape();
  SearchCubit? _cubit;
  bool _initialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    _cubit = widget.searchCubit;
    if (_cubit == null) {
      try {
        _cubit = context.read<SearchCubit>();
      } catch (_) {}
    }
    if (_cubit == null && sl.isRegistered<SearchCubit>()) {
      _cubit = sl<SearchCubit>();
    }
    if (widget.initialQuery != null && widget.initialQuery!.trim().isNotEmpty) {
      _controller.text = widget.initialQuery!.trim();
      _cubit?.submitSearch(_controller.text);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _onSubmit(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return;
    _cubit?.submitSearch(trimmed);
  }

  void _openSong(List<NormalizedSong> list, int index) {
    nowplayingdata = list
        .map(CatalogItemHelpers.toLegacySong)
        .toList(growable: false);
    try {
      context.read<PlayIndex>().playindex(index);
    } catch (_) {}
    _cubit?.playSongResult(list[index], index: index);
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
    Color accent;
    try {
      accent = Color(context.watch<ActiveColor>().state);
    } catch (_) {
      accent = Theme.of(context).colorScheme.primary;
    }

    final cubit = _cubit;

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        flexibleSpace: GlassAppBarBackground(isDark: isDark),
        title: const Text('Search'),
      ),
      body: GlassBackdrop(
        isDark: isDark,
        accentColor: accent,
        child: Stack(
          children: [
            Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: GlassSearchField(
                    controller: _controller,
                    focusNode: _focusNode,
                    accentColor: accent,
                    isDark: isDark,
                    onChanged: (value) {
                      setState(() {});
                      cubit?.onQueryChanged(value);
                    },
                    onSubmitted: _onSubmit,
                    onClear: () {
                      _controller.clear();
                      setState(() {});
                      cubit?.clearQuery();
                    },
                  ),
                ),
                Expanded(
                  child: cubit == null
                      ? _buildBrowseAndGenres(context, accent, isDark, const [])
                      : BlocBuilder<SearchCubit, SearchState>(
                          bloc: cubit,
                          builder: (context, state) {
                            if (_controller.text.trim().isEmpty &&
                                !state.hasQuery) {
                              return _buildBrowseAndGenres(
                                context,
                                accent,
                                isDark,
                                state.recentSearches,
                              );
                            }
                            return _buildResultsView(
                              context,
                              cubit,
                              state,
                              accent,
                              isDark,
                            );
                          },
                        ),
                ),
              ],
            ),
            Align(
              alignment: const Alignment(0, 0.95),
              child: Miniplayer(player: widget.player, color: accent),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBrowseAndGenres(
    BuildContext context,
    Color accent,
    bool isDark,
    List<String> recentSearches,
  ) {
    return ListView(
      padding: const EdgeInsets.only(bottom: 108),
      children: [
        if (recentSearches.isNotEmpty) ...[
          GlassSectionHeader(
            title: 'Recent Searches',
            accentColor: accent,
            isDark: isDark,
            actionLabel: 'Clear',
            onAction: () => _cubit?.clearRecentSearches(),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final term in recentSearches)
                  InputChip(
                    avatar: const Icon(Icons.history_rounded, size: 16),
                    label: Text(term),
                    onPressed: () {
                      _controller.text = term;
                      setState(() {});
                      _cubit?.submitSearch(term);
                    },
                    onDeleted: () => _cubit?.removeRecentSearch(term),
                  ),
              ],
            ),
          ),
        ],
        GlassSectionHeader(
          title: 'Browse Genres & Moods',
          subtitle: 'Powered by Boycott Sub catalog search',
          accentColor: accent,
          isDark: isDark,
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth >= 900
                  ? 4
                  : constraints.maxWidth >= 560
                  ? 3
                  : 2;
              return GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: columns >= 3 ? 1.8 : 1.55,
                ),
                itemCount: kDefaultGenres.length,
                itemBuilder: (context, index) {
                  final genre = kDefaultGenres[index];
                  return GlassSurface(
                    isDark: isDark,
                    borderRadius: 20,
                    blur: 18,
                    tint: genre.accentColor,
                    padding: const EdgeInsets.all(14),
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => GenreDetailPage(
                            genre: genre,
                            player: widget.player,
                          ),
                        ),
                      );
                    },
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: genre.accentColor.withValues(alpha: 0.24),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            genre.icon,
                            size: 20,
                            color: genre.accentColor,
                          ),
                        ),
                        Text(
                          genre.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: GlassPalette.primaryText(isDark),
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                          ),
                        ),
                      ],
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildResultsView(
    BuildContext context,
    SearchCubit cubit,
    SearchState state,
    Color accent,
    bool isDark,
  ) {
    final activeCategory = state.activeCategory;
    final categoryState = state.stateForCategory(activeCategory);

    return Column(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              for (final category in SearchEntityType.values)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(_categoryLabel(category)),
                    selected: activeCategory == category,
                    onSelected: (_) => cubit.selectCategory(category),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: switch (categoryState.status) {
            SearchResultsStatus.loading => ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 108),
              children: const [
                GlassSkeleton(height: 60, borderRadius: 16),
                SizedBox(height: 10),
                GlassSkeleton(height: 60, borderRadius: 16),
                SizedBox(height: 10),
                GlassSkeleton(height: 60, borderRadius: 16),
                SizedBox(height: 10),
                GlassSkeleton(height: 60, borderRadius: 16),
              ],
            ),
            SearchResultsStatus.empty => GlassEmptyState(
              icon: Icons.search_off_rounded,
              title: 'No ${_categoryLabel(activeCategory).toLowerCase()} found',
              message:
                  'Try another keyword or switch categories to broaden your search.',
              accentColor: accent,
              isDark: isDark,
            ),
            SearchResultsStatus.error ||
            SearchResultsStatus.offline ||
            SearchResultsStatus.rateLimited ||
            SearchResultsStatus.unauthenticated ||
            SearchResultsStatus.validationError => GlassErrorState(
              message:
                  categoryState.error?.message ??
                  'Unable to complete your search right now.',
              accentColor: accent,
              isDark: isDark,
              onRetry: () => cubit.retryCategory(activeCategory),
            ),
            _ => _buildCategoryList(context, state, accent, isDark),
          },
        ),
      ],
    );
  }

  Widget _buildCategoryList(
    BuildContext context,
    SearchState state,
    Color accent,
    bool isDark,
  ) {
    return switch (state.activeCategory) {
      SearchEntityType.songs => ListView.builder(
        padding: const EdgeInsets.only(bottom: 108, top: 4),
        itemCount: state.songsState.items.length,
        itemBuilder: (context, index) {
          final song = state.songsState.items[index];
          return GlassTrackRow(
            title: _unescape.convert(song.title),
            subtitle: _unescape.convert(
              song.artists
                  .map((a) => a.name)
                  .where((n) => n.isNotEmpty)
                  .join(', '),
            ),
            artworkUrl: song.artworkUrl,
            accentColor: accent,
            isDark: isDark,
            onTap: () => _openSong(state.songsState.items, index),
          );
        },
      ),
      SearchEntityType.albums => ListView.builder(
        padding: const EdgeInsets.only(bottom: 108, top: 4),
        itemCount: state.albumsState.items.length,
        itemBuilder: (context, index) {
          final album = state.albumsState.items[index];
          return GlassTrackRow(
            title: _unescape.convert(album.title),
            subtitle: _unescape.convert(
              album.subtitle ?? album.year ?? 'Album',
            ),
            artworkUrl: album.artworkUrl,
            accentColor: accent,
            isDark: isDark,
            trailing: const Icon(Icons.chevron_right_rounded),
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
      SearchEntityType.artists => ListView.builder(
        padding: const EdgeInsets.only(bottom: 108, top: 4),
        itemCount: state.artistsState.items.length,
        itemBuilder: (context, index) {
          final artist = state.artistsState.items[index];
          return GlassTrackRow(
            title: _unescape.convert(artist.name),
            subtitle: 'Artist',
            artworkUrl: artist.artworkUrl,
            accentColor: accent,
            isDark: isDark,
            trailing: const Icon(Icons.chevron_right_rounded),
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
      SearchEntityType.playlists => ListView.builder(
        padding: const EdgeInsets.only(bottom: 108, top: 4),
        itemCount: state.playlistsState.items.length,
        itemBuilder: (context, index) {
          final playlist = state.playlistsState.items[index];
          return GlassTrackRow(
            title: _unescape.convert(playlist.title),
            subtitle: _unescape.convert(playlist.subtitle ?? 'Playlist'),
            artworkUrl: playlist.artworkUrl,
            accentColor: accent,
            isDark: isDark,
            trailing: const Icon(Icons.chevron_right_rounded),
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
    };
  }

  String _categoryLabel(SearchEntityType type) => switch (type) {
    SearchEntityType.songs => 'Songs',
    SearchEntityType.albums => 'Albums',
    SearchEntityType.artists => 'Artists',
    SearchEntityType.playlists => 'Playlists',
  };
}
