import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/features/catalog/cubit/catalog_detail_status.dart';
import 'package:flutter/foundation.dart';

/// Immutable UI state for
/// `GET /api/provider-playlists/<provider_playlist_token>/` (1-indexed paged or
/// `full=true`) and `/api/library/provider-playlists/` save synchronization.
@immutable
class ProviderPlaylistDetailState {
  const ProviderPlaylistDetailState({
    this.status = CatalogDetailStatus.initial,
    this.playlistToken,
    this.playlist,
    this.songs = const <NormalizedSong>[],
    this.currentPage = 1,
    this.pageSize = 50,
    this.hasMoreTracks = false,
    this.isFullLoaded = false,
    this.isLoadingMore = false,
    this.loadMoreError,
    this.isSaved = false,
    this.libraryRecordId,
    this.isRefreshing = false,
    this.isTogglingSaved = false,
    this.error,
    this.libraryError,
  });

  const ProviderPlaylistDetailState.initial() : this();

  final CatalogDetailStatus status;
  final String? playlistToken;
  final NormalizedPlaylist? playlist;
  final List<NormalizedSong> songs;
  final int currentPage;
  final int pageSize;
  final bool hasMoreTracks;
  final bool isFullLoaded;
  final bool isLoadingMore;
  final AppFailure? loadMoreError;
  final bool isSaved;
  final String? libraryRecordId;
  final bool isRefreshing;
  final bool isTogglingSaved;
  final AppFailure? error;
  final AppFailure? libraryError;

  bool get hasPlaylist => playlist != null;
  bool get hasSongs => songs.isNotEmpty;
  bool get isLoading =>
      status == CatalogDetailStatus.loading && playlist == null;

  ProviderPlaylistDetailState copyWith({
    CatalogDetailStatus? status,
    String? playlistToken,
    NormalizedPlaylist? playlist,
    bool clearPlaylist = false,
    List<NormalizedSong>? songs,
    int? currentPage,
    int? pageSize,
    bool? hasMoreTracks,
    bool? isFullLoaded,
    bool? isLoadingMore,
    AppFailure? loadMoreError,
    bool clearLoadMoreError = false,
    bool? isSaved,
    String? libraryRecordId,
    bool clearLibraryRecordId = false,
    bool? isRefreshing,
    bool? isTogglingSaved,
    AppFailure? error,
    bool clearError = false,
    AppFailure? libraryError,
    bool clearLibraryError = false,
  }) {
    return ProviderPlaylistDetailState(
      status: status ?? this.status,
      playlistToken: playlistToken ?? this.playlistToken,
      playlist: clearPlaylist ? null : (playlist ?? this.playlist),
      songs: List<NormalizedSong>.unmodifiable(songs ?? this.songs),
      currentPage: currentPage ?? this.currentPage,
      pageSize: pageSize ?? this.pageSize,
      hasMoreTracks: hasMoreTracks ?? this.hasMoreTracks,
      isFullLoaded: isFullLoaded ?? this.isFullLoaded,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      loadMoreError: clearLoadMoreError
          ? null
          : (loadMoreError ?? this.loadMoreError),
      isSaved: isSaved ?? this.isSaved,
      libraryRecordId: clearLibraryRecordId
          ? null
          : (libraryRecordId ?? this.libraryRecordId),
      isRefreshing: isRefreshing ?? this.isRefreshing,
      isTogglingSaved: isTogglingSaved ?? this.isTogglingSaved,
      error: clearError ? null : (error ?? this.error),
      libraryError: clearLibraryError
          ? null
          : (libraryError ?? this.libraryError),
    );
  }
}
