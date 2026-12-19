import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/features/search/models/search_models.dart';
import 'package:flutter/foundation.dart';

/// Lifecycle states for autocomplete suggestions in `SearchCubit`.
enum SearchSuggestionsStatus {
  idle,
  loading,
  loaded,
  empty,
  offline,
  rateLimited,
  unauthenticated,
  error,
}

/// Lifecycle states for each independent paginated search category.
enum SearchResultsStatus {
  idle,
  loading,
  loaded,
  empty,
  offline,
  rateLimited,
  validationError,
  unauthenticated,
  error,
}

/// Independent immutable pagination and error state for a single
/// [SearchEntityType] tab (`songs`, `albums`, `artists`, or `playlists`).
@immutable
class SearchCategoryState<T> {
  SearchCategoryState({
    this.query = '',
    List<T> items = const [],
    this.currentPage = 0,
    this.pageSize = 20,
    this.total,
    this.hasMore = false,
    this.status = SearchResultsStatus.idle,
    this.isRefreshing = false,
    this.isLoadingMore = false,
    this.error,
  }) : items = List<T>.unmodifiable(items);

  const SearchCategoryState.idle({this.pageSize = 20})
    : query = '',
      items = const [],
      currentPage = 0,
      total = null,
      hasMore = false,
      status = SearchResultsStatus.idle,
      isRefreshing = false,
      isLoadingMore = false,
      error = null;

  final String query;
  final List<T> items;
  final int currentPage;
  final int pageSize;
  final int? total;
  final bool hasMore;
  final SearchResultsStatus status;
  final bool isRefreshing;
  final bool isLoadingMore;
  final AppFailure? error;

  bool get isLoading => status == SearchResultsStatus.loading;
  bool get isEmpty => status == SearchResultsStatus.empty;
  bool get hasItems => items.isNotEmpty;
  bool get isRateLimited => error is RateLimitFailure;

  SearchCategoryState<T> copyWith({
    String? query,
    List<T>? items,
    bool clearItems = false,
    int? currentPage,
    int? pageSize,
    int? total,
    bool clearTotal = false,
    bool? hasMore,
    SearchResultsStatus? status,
    bool? isRefreshing,
    bool? isLoadingMore,
    AppFailure? error,
    bool clearError = false,
  }) {
    return SearchCategoryState<T>(
      query: query ?? this.query,
      items: clearItems
          ? List<T>.empty(growable: false)
          : (items ?? this.items),
      currentPage: currentPage ?? this.currentPage,
      pageSize: pageSize ?? this.pageSize,
      total: clearTotal ? null : (total ?? this.total),
      hasMore: hasMore ?? this.hasMore,
      status: status ?? this.status,
      isRefreshing: isRefreshing ?? this.isRefreshing,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      error: clearError ? null : (error ?? this.error),
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is SearchCategoryState<T> &&
            other.query == query &&
            listEquals(other.items, items) &&
            other.currentPage == currentPage &&
            other.pageSize == pageSize &&
            other.total == total &&
            other.hasMore == hasMore &&
            other.status == status &&
            other.isRefreshing == isRefreshing &&
            other.isLoadingMore == isLoadingMore &&
            other.error == error);
  }

  @override
  int get hashCode => Object.hash(
    query,
    Object.hashAll(items),
    currentPage,
    pageSize,
    total,
    hasMore,
    status,
    isRefreshing,
    isLoadingMore,
    error,
  );
}

/// Complete immutable search state containing active query, debounced
/// suggestions, backend-synced recent searches, and independent paginated tabs.
@immutable
class SearchState {
  SearchState({
    this.query = '',
    this.activeCategory = SearchEntityType.songs,
    this.suggestionsStatus = SearchSuggestionsStatus.idle,
    this.suggestions = const SearchSuggestions(),
    this.suggestionsError,
    List<String> recentSearches = const <String>[],
    this.isLoadingRecentSearches = false,
    this.explicitContentEnabled = true,
    this.songsState = const SearchCategoryState<NormalizedSong>.idle(),
    this.albumsState = const SearchCategoryState<NormalizedAlbum>.idle(),
    this.artistsState = const SearchCategoryState<NormalizedArtist>.idle(),
    this.playlistsState = const SearchCategoryState<NormalizedPlaylist>.idle(),
  }) : recentSearches = List<String>.unmodifiable(recentSearches);

  const SearchState.initial()
    : query = '',
      activeCategory = SearchEntityType.songs,
      suggestionsStatus = SearchSuggestionsStatus.idle,
      suggestions = const SearchSuggestions(),
      suggestionsError = null,
      recentSearches = const <String>[],
      isLoadingRecentSearches = false,
      explicitContentEnabled = true,
      songsState = const SearchCategoryState<NormalizedSong>.idle(),
      albumsState = const SearchCategoryState<NormalizedAlbum>.idle(),
      artistsState = const SearchCategoryState<NormalizedArtist>.idle(),
      playlistsState = const SearchCategoryState<NormalizedPlaylist>.idle();

  final String query;
  final SearchEntityType activeCategory;
  final SearchSuggestionsStatus suggestionsStatus;
  final SearchSuggestions suggestions;
  final AppFailure? suggestionsError;
  final List<String> recentSearches;
  final bool isLoadingRecentSearches;
  final bool explicitContentEnabled;
  final SearchCategoryState<NormalizedSong> songsState;
  final SearchCategoryState<NormalizedAlbum> albumsState;
  final SearchCategoryState<NormalizedArtist> artistsState;
  final SearchCategoryState<NormalizedPlaylist> playlistsState;

  bool get hasQuery => query.trim().isNotEmpty;

  SearchCategoryState<dynamic> stateForCategory(SearchEntityType category) {
    return switch (category) {
      SearchEntityType.songs => songsState,
      SearchEntityType.albums => albumsState,
      SearchEntityType.artists => artistsState,
      SearchEntityType.playlists => playlistsState,
    };
  }

  SearchState copyWith({
    String? query,
    SearchEntityType? activeCategory,
    SearchSuggestionsStatus? suggestionsStatus,
    SearchSuggestions? suggestions,
    AppFailure? suggestionsError,
    bool clearSuggestionsError = false,
    List<String>? recentSearches,
    bool? isLoadingRecentSearches,
    bool? explicitContentEnabled,
    SearchCategoryState<NormalizedSong>? songsState,
    SearchCategoryState<NormalizedAlbum>? albumsState,
    SearchCategoryState<NormalizedArtist>? artistsState,
    SearchCategoryState<NormalizedPlaylist>? playlistsState,
  }) {
    return SearchState(
      query: query ?? this.query,
      activeCategory: activeCategory ?? this.activeCategory,
      suggestionsStatus: suggestionsStatus ?? this.suggestionsStatus,
      suggestions: suggestions ?? this.suggestions,
      suggestionsError: clearSuggestionsError
          ? null
          : (suggestionsError ?? this.suggestionsError),
      recentSearches: recentSearches ?? this.recentSearches,
      isLoadingRecentSearches:
          isLoadingRecentSearches ?? this.isLoadingRecentSearches,
      explicitContentEnabled:
          explicitContentEnabled ?? this.explicitContentEnabled,
      songsState: songsState ?? this.songsState,
      albumsState: albumsState ?? this.albumsState,
      artistsState: artistsState ?? this.artistsState,
      playlistsState: playlistsState ?? this.playlistsState,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is SearchState &&
            other.query == query &&
            other.activeCategory == activeCategory &&
            other.suggestionsStatus == suggestionsStatus &&
            identical(other.suggestions, suggestions) &&
            other.suggestionsError == suggestionsError &&
            listEquals(other.recentSearches, recentSearches) &&
            other.isLoadingRecentSearches == isLoadingRecentSearches &&
            other.explicitContentEnabled == explicitContentEnabled &&
            other.songsState == songsState &&
            other.albumsState == albumsState &&
            other.artistsState == artistsState &&
            other.playlistsState == playlistsState);
  }

  @override
  int get hashCode => Object.hash(
    query,
    activeCategory,
    suggestionsStatus,
    suggestions,
    suggestionsError,
    Object.hashAll(recentSearches),
    isLoadingRecentSearches,
    explicitContentEnabled,
    songsState,
    albumsState,
    artistsState,
    playlistsState,
  );
}
