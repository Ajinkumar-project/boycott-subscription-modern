import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/features/catalog/utils/catalog_item_helpers.dart';
import 'package:boycott_subscription/features/library/models/library_models.dart';

/// Lifecycle states for the authenticated user's Personal Library.
enum LibraryStatus {
  initial,
  loading,
  loaded,
  empty,
  offline,
  error,
  unauthenticated,
}

/// Immutable state exposed by `LibraryCubit` for saved songs, albums,
/// followed artists, and saved provider playlists.
class LibraryState {
  const LibraryState({
    required this.status,
    this.favorites = const <LibraryFavoriteItem>[],
    this.albums = const <LibraryAlbumItem>[],
    this.artists = const <LibraryArtistItem>[],
    this.providerPlaylists = const <LibraryProviderPlaylistItem>[],
    this.pendingFavoriteIds = const <String>{},
    this.pendingAlbumIds = const <String>{},
    this.pendingArtistIds = const <String>{},
    this.pendingProviderPlaylistKeys = const <String>{},
    this.isRefreshing = false,
    this.isFromCache = false,
    this.lastUpdatedAt,
    this.error,
    this.mutationError,
  });

  const LibraryState.initial() : this(status: LibraryStatus.initial);

  final LibraryStatus status;
  final List<LibraryFavoriteItem> favorites;
  final List<LibraryAlbumItem> albums;
  final List<LibraryArtistItem> artists;
  final List<LibraryProviderPlaylistItem> providerPlaylists;
  final Set<String> pendingFavoriteIds;
  final Set<String> pendingAlbumIds;
  final Set<String> pendingArtistIds;
  final Set<String> pendingProviderPlaylistKeys;
  final bool isRefreshing;
  final bool isFromCache;
  final DateTime? lastUpdatedAt;
  final AppFailure? error;
  final AppFailure? mutationError;

  bool get isLoading => status == LibraryStatus.loading;
  bool get hasAnyContent =>
      favorites.isNotEmpty ||
      albums.isNotEmpty ||
      artists.isNotEmpty ||
      providerPlaylists.isNotEmpty;

  int get totalCount =>
      favorites.length +
      albums.length +
      artists.length +
      providerPlaylists.length;

  LibraryFavoriteItem? findFavorite(String idOrProviderId) {
    final normalized = CatalogItemHelpers.extractProviderId(idOrProviderId);
    if (normalized.isEmpty && idOrProviderId.trim().isEmpty) {
      return null;
    }
    for (final item in favorites) {
      final canonical = item.song.effectiveProviderId;
      if (canonical == normalized ||
          item.song.id == idOrProviderId ||
          item.id?.toString() == idOrProviderId) {
        return item;
      }
    }
    return null;
  }

  bool isFavoriteSong(String idOrProviderId) =>
      findFavorite(idOrProviderId) != null;

  LibraryAlbumItem? findSavedAlbum(String idOrProviderId) {
    final normalized = CatalogItemHelpers.extractProviderId(idOrProviderId);
    if (normalized.isEmpty && idOrProviderId.trim().isEmpty) {
      return null;
    }
    for (final item in albums) {
      final canonical = CatalogItemHelpers.effectiveAlbumId(item.album);
      if (canonical == normalized ||
          item.album.id == idOrProviderId ||
          item.id?.toString() == idOrProviderId) {
        return item;
      }
    }
    return null;
  }

  bool isAlbumSaved(String idOrProviderId) =>
      findSavedAlbum(idOrProviderId) != null;

  LibraryArtistItem? findFollowedArtist(String idOrProviderId) {
    final normalized = CatalogItemHelpers.extractProviderId(idOrProviderId);
    if (normalized.isEmpty && idOrProviderId.trim().isEmpty) {
      return null;
    }
    for (final item in artists) {
      final canonical = CatalogItemHelpers.effectiveArtistId(item.artist);
      if (canonical == normalized ||
          item.artist.id == idOrProviderId ||
          item.id?.toString() == idOrProviderId) {
        return item;
      }
    }
    return null;
  }

  bool isArtistFollowed(String idOrProviderId) =>
      findFollowedArtist(idOrProviderId) != null;

  LibraryProviderPlaylistItem? findSavedProviderPlaylist(String tokenOrId) {
    final trimmed = tokenOrId.trim();
    final normalized = CatalogItemHelpers.extractProviderId(trimmed);
    if (trimmed.isEmpty && normalized.isEmpty) {
      return null;
    }
    for (final item in providerPlaylists) {
      final canonicalToken = CatalogItemHelpers.effectivePlaylistToken(
        item.playlist,
      );
      if (canonicalToken == trimmed ||
          item.playlist.urlToken == trimmed ||
          item.playlist.providerId == trimmed ||
          item.playlist.providerId == normalized ||
          item.playlist.id == trimmed ||
          item.id?.toString() == trimmed) {
        return item;
      }
    }
    return null;
  }

  bool isProviderPlaylistSaved(String tokenOrId) =>
      findSavedProviderPlaylist(tokenOrId) != null;

  LibraryState copyWith({
    LibraryStatus? status,
    List<LibraryFavoriteItem>? favorites,
    List<LibraryAlbumItem>? albums,
    List<LibraryArtistItem>? artists,
    List<LibraryProviderPlaylistItem>? providerPlaylists,
    Set<String>? pendingFavoriteIds,
    Set<String>? pendingAlbumIds,
    Set<String>? pendingArtistIds,
    Set<String>? pendingProviderPlaylistKeys,
    bool? isRefreshing,
    bool? isFromCache,
    DateTime? lastUpdatedAt,
    bool clearLastUpdatedAt = false,
    AppFailure? error,
    bool clearError = false,
    AppFailure? mutationError,
    bool clearMutationError = false,
  }) {
    return LibraryState(
      status: status ?? this.status,
      favorites: favorites ?? this.favorites,
      albums: albums ?? this.albums,
      artists: artists ?? this.artists,
      providerPlaylists: providerPlaylists ?? this.providerPlaylists,
      pendingFavoriteIds: pendingFavoriteIds ?? this.pendingFavoriteIds,
      pendingAlbumIds: pendingAlbumIds ?? this.pendingAlbumIds,
      pendingArtistIds: pendingArtistIds ?? this.pendingArtistIds,
      pendingProviderPlaylistKeys:
          pendingProviderPlaylistKeys ?? this.pendingProviderPlaylistKeys,
      isRefreshing: isRefreshing ?? this.isRefreshing,
      isFromCache: isFromCache ?? this.isFromCache,
      lastUpdatedAt: clearLastUpdatedAt
          ? null
          : (lastUpdatedAt ?? this.lastUpdatedAt),
      error: clearError ? null : (error ?? this.error),
      mutationError: clearMutationError
          ? null
          : (mutationError ?? this.mutationError),
    );
  }
}
