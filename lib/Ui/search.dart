import 'dart:async';

import 'package:boycott_subscription/Bloc/bloc_model.dart';
import 'package:boycott_subscription/Song_Data/playingSong.dart';
import 'package:boycott_subscription/Ui/player_page.dart';
import 'package:boycott_subscription/Ui/song_list.dart';
import 'package:boycott_subscription/app/di/injection.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/features/catalog/repositories/catalog_repository.dart';
import 'package:boycott_subscription/features/catalog/utils/catalog_item_helpers.dart';
import 'package:boycott_subscription/features/playback/bloc/player_bloc.dart';
import 'package:boycott_subscription/features/search/cubit/search_cubit.dart';
import 'package:boycott_subscription/features/search/cubit/search_state.dart';
import 'package:boycott_subscription/features/search/models/search_models.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:html_unescape/html_unescape.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';

class Search extends SearchDelegate<void> {
  Search({
    super.searchFieldLabel,
    super.searchFieldStyle,
    super.searchFieldDecorationTheme,
    super.keyboardType,
    super.textInputAction,
    super.autocorrect,
    super.enableSuggestions,
    required this.player,
    required this.colors,
    required this.color,
    this.searchCubit,
    this.catalogRepository,
  });

  final AudioPlayer player;
  final Color colors;
  final Color color;
  final SearchCubit? searchCubit;
  final CatalogRepository? catalogRepository;

  final HtmlUnescape _unescape = HtmlUnescape();
  String _lastDispatchedQuery = '';
  String? _lastSubmittedQuery;

  static T? _maybeRead<T extends Object>(BuildContext context) {
    try {
      return context.read<T>();
    } catch (_) {
      return null;
    }
  }

  SearchCubit? _resolveSearchCubit(BuildContext context) {
    return searchCubit ??
        _maybeRead<SearchCubit>(context) ??
        (sl.isRegistered<SearchCubit>() ? sl<SearchCubit>() : null);
  }

  CatalogRepository? _resolveCatalogRepository(BuildContext context) {
    return catalogRepository ??
        _maybeRead<CatalogRepository>(context) ??
        (sl.isRegistered<CatalogRepository>() ? sl<CatalogRepository>() : null);
  }

  @override
  String get searchFieldLabel => 'Search Songs...';

  @override
  List<Widget>? buildActions(BuildContext context) {
    return [
      IconButton(
        tooltip: 'Clear search',
        onPressed: () {
          query = '';
          _lastDispatchedQuery = '';
          _lastSubmittedQuery = null;
          _resolveSearchCubit(context)?.clearQuery();
          showSuggestions(context);
        },
        icon: const Icon(Icons.clear),
        color: color,
      ),
    ];
  }

  @override
  ThemeData appBarTheme(BuildContext context) {
    final theme = Theme.of(context);

    return theme.copyWith(
      scaffoldBackgroundColor: colors,
      appBarTheme: AppBarTheme(
        backgroundColor: colors,
        elevation: 0,
        iconTheme: const IconThemeData(color: Colors.white),
        titleTextStyle: const TextStyle(color: Colors.white, fontSize: 18),
      ),
      inputDecorationTheme: InputDecorationTheme(
        hintStyle: TextStyle(color: color),
        border: InputBorder.none,
      ),
      textTheme: TextTheme(titleLarge: TextStyle(color: color)),
    );
  }

  @override
  Widget? buildLeading(BuildContext context) {
    return IconButton(
      tooltip: 'Back',
      onPressed: () {
        close(context, null);
      },
      icon: const Icon(Icons.arrow_back),
      color: color,
    );
  }

  @override
  Widget buildResults(BuildContext context) {
    final cubit = _resolveSearchCubit(context);
    if (cubit == null) {
      return const Center(child: Text('Search unavailable'));
    }

    final trimmed = query.trim();
    if (_lastSubmittedQuery != trimmed) {
      _lastSubmittedQuery = trimmed;
      _lastDispatchedQuery = query;
      Future<void>.microtask(() => cubit.submitSearch(query));
    }

    return BlocBuilder<SearchCubit, SearchState>(
      bloc: cubit,
      builder: (context, state) {
        final songsState = state.songsState;
        if (songsState.isLoading) {
          return const Center(child: CircularProgressIndicator());
        }
        if (songsState.error != null && !songsState.hasItems) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(songsState.error!.message, textAlign: TextAlign.center),
                const SizedBox(height: 12),
                ElevatedButton(
                  onPressed: () => cubit.retryCategory(SearchEntityType.songs),
                  child: const Text('Retry'),
                ),
              ],
            ),
          );
        }
        if (songsState.items.isEmpty) {
          return const Center(child: Text('No song found'));
        }

        final legacySongs = songsState.items
            .map(CatalogItemHelpers.toLegacySong)
            .toList(growable: false);
        return SongListView(
          playlistid: 'Search',
          playlistTitle: '',
          player: player,
          searchdata: legacySongs,
          normalizedSongs: songsState.items,
        );
      },
    );
  }

  @override
  Widget buildSuggestions(BuildContext context) {
    final cubit = _resolveSearchCubit(context);
    if (cubit == null) {
      if (query.trim().isEmpty) {
        return const Center(child: Text('Type to search'));
      }
      return const Center(child: Text('Search unavailable'));
    }

    final trimmed = query.trim();
    if (_lastDispatchedQuery != query) {
      _lastDispatchedQuery = query;
      if (trimmed.isEmpty) {
        _lastSubmittedQuery = null;
        Future<void>.microtask(cubit.clearQuery);
      } else {
        Future<void>.microtask(() => cubit.onQueryChanged(query));
      }
    }

    return BlocBuilder<SearchCubit, SearchState>(
      bloc: cubit,
      builder: (context, state) {
        if (trimmed.isEmpty) {
          if (state.recentSearches.isEmpty) {
            return const Center(child: Text('Type to search'));
          }
          return ListView(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Recent Searches',
                      style: TextStyle(
                        color: color,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    TextButton(
                      onPressed: () => cubit.clearRecentSearches(),
                      child: const Text('Clear'),
                    ),
                  ],
                ),
              ),
              for (final term in state.recentSearches)
                ListTile(
                  leading: Icon(Icons.history, color: color),
                  title: Text(term, style: TextStyle(color: color)),
                  trailing: IconButton(
                    tooltip: 'Remove $term from recent searches',
                    icon: Icon(Icons.close, color: color),
                    onPressed: () => cubit.removeRecentSearch(term),
                  ),
                  onTap: () {
                    query = term;
                    _lastSubmittedQuery = null;
                    showResults(context);
                  },
                ),
            ],
          );
        }

        if (state.suggestionsStatus == SearchSuggestionsStatus.loading &&
            state.suggestions.isEmpty) {
          return const Center(child: CircularProgressIndicator());
        }

        if (state.suggestionsError != null && state.suggestions.isEmpty) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  state.suggestionsError!.message,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                ElevatedButton(
                  onPressed: () => cubit.fetchSuggestions(trimmed),
                  child: const Text('Retry'),
                ),
              ],
            ),
          );
        }

        final suggestionEntries = <_SuggestionEntry>[
          for (final item in state.suggestions.songs)
            _SuggestionEntry(label: 'Song', item: item),
          for (final item in state.suggestions.albums)
            _SuggestionEntry(label: 'Album', item: item),
          for (final item in state.suggestions.playlists)
            _SuggestionEntry(label: 'Playlist', item: item),
          for (final item in state.suggestions.artists)
            _SuggestionEntry(label: 'Artist', item: item),
        ];

        if (suggestionEntries.isEmpty) {
          return Center(
            child: TextButton(
              onPressed: () => showResults(context),
              child: Text('Search "$trimmed"'),
            ),
          );
        }

        return ListView.builder(
          itemCount: suggestionEntries.length,
          itemBuilder: (context, index) {
            final entry = suggestionEntries[index];
            final title = _unescape.convert(entry.item.displayTitle);
            final subtitle = entry.item.subtitle?.trim();
            final artwork = entry.item.artworkUrl?.trim() ?? '';
            return ListTile(
              leading: artwork.isNotEmpty
                  ? ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: Image.network(
                        artwork,
                        width: 48,
                        height: 48,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) =>
                            Icon(Icons.music_note, color: color),
                      ),
                    )
                  : Icon(Icons.music_note, color: color),
              title: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: color, fontWeight: FontWeight.w600),
              ),
              subtitle: Text(
                subtitle != null && subtitle.isNotEmpty
                    ? '${entry.label} · ${_unescape.convert(subtitle)}'
                    : entry.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              onTap: () => _handleSuggestionTap(context, cubit, entry),
            );
          },
        );
      },
    );
  }

  Future<void> _handleSuggestionTap(
    BuildContext context,
    SearchCubit cubit,
    _SuggestionEntry entry,
  ) async {
    final item = entry.item;
    if (entry.label == 'Playlist') {
      final token = CatalogItemHelpers.effectiveBrowsePlaylistToken(item);
      if (token.isNotEmpty) {
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => SongListView(
              playlistid: token,
              playlistTitle: _unescape.convert(item.displayTitle),
              player: player,
              searchdata: const [],
            ),
          ),
        );
        return;
      }
    }

    if (entry.label == 'Song') {
      final songId = CatalogItemHelpers.effectiveBrowseItemId(item);
      final repo = _resolveCatalogRepository(context);
      if (repo != null && songId.isNotEmpty) {
        try {
          final song = await repo.getSongDetail(songId);
          if (!context.mounted) return;
          final legacy = CatalogItemHelpers.toLegacySong(song);
          nowplayingdata = [legacy];
          _maybeRead<PlayIndex>(context)?.playindex(0);
          final playerBloc =
              _maybeRead<PlayerBloc>(context) ??
              (sl.isRegistered<PlayerBloc>() ? sl<PlayerBloc>() : null);
          CatalogItemHelpers.playSingleSong(
            playerBloc,
            song,
            sourceContext: 'search_suggestion',
          );
          await Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) =>
                  PlayerPage(songdata: nowplayingdata, player: player),
            ),
          );
          return;
        } catch (_) {
          // Fall back to full search results when detail lookup fails.
        }
      }
    }

    query = item.displayTitle;
    _lastSubmittedQuery = null;
    if (context.mounted) {
      showResults(context);
    }
  }
}

class _SuggestionEntry {
  const _SuggestionEntry({required this.label, required this.item});

  final String label;
  final NormalizedBrowseItem item;
}
