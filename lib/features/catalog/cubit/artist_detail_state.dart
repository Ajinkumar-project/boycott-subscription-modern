import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/features/catalog/cubit/catalog_detail_status.dart';
import 'package:flutter/foundation.dart';

/// Immutable UI state for `GET /api/artists/<provider_artist_id>/`,
/// 0-indexed paginated `GET /api/artists/<provider_artist_id>/songs/`, and
/// artist follow synchronization (`/api/library/artists/`).
@immutable
class ArtistDetailState {
  const ArtistDetailState({
    this.status = CatalogDetailStatus.initial,
    this.artistId,
    this.artist,
    this.songs = const <NormalizedSong>[],
    this.songsPage = -1,
    this.songsTotal,
    this.hasMoreSongs = false,
    this.isSongsLoading = false,
    this.isLoadingMoreSongs = false,
    this.songsError,
    this.isFollowed = false,
    this.libraryRecordId,
    this.isRefreshing = false,
    this.isTogglingFollow = false,
    this.error,
    this.libraryError,
  });

  const ArtistDetailState.initial() : this();

  final CatalogDetailStatus status;
  final String? artistId;
  final NormalizedArtist? artist;
  final List<NormalizedSong> songs;
  final int songsPage;
  final int? songsTotal;
  final bool hasMoreSongs;
  final bool isSongsLoading;
  final bool isLoadingMoreSongs;
  final AppFailure? songsError;
  final bool isFollowed;
  final String? libraryRecordId;
  final bool isRefreshing;
  final bool isTogglingFollow;
  final AppFailure? error;
  final AppFailure? libraryError;

  List<NormalizedSong> get topSongs =>
      artist?.topSongs ?? const <NormalizedSong>[];
  List<NormalizedAlbum> get topAlbums =>
      artist?.topAlbums ?? const <NormalizedAlbum>[];
  bool get hasArtist => artist != null;
  bool get isLoading => status == CatalogDetailStatus.loading && artist == null;

  ArtistDetailState copyWith({
    CatalogDetailStatus? status,
    String? artistId,
    NormalizedArtist? artist,
    bool clearArtist = false,
    List<NormalizedSong>? songs,
    int? songsPage,
    int? songsTotal,
    bool clearSongsTotal = false,
    bool? hasMoreSongs,
    bool? isSongsLoading,
    bool? isLoadingMoreSongs,
    AppFailure? songsError,
    bool clearSongsError = false,
    bool? isFollowed,
    String? libraryRecordId,
    bool clearLibraryRecordId = false,
    bool? isRefreshing,
    bool? isTogglingFollow,
    AppFailure? error,
    bool clearError = false,
    AppFailure? libraryError,
    bool clearLibraryError = false,
  }) {
    return ArtistDetailState(
      status: status ?? this.status,
      artistId: artistId ?? this.artistId,
      artist: clearArtist ? null : (artist ?? this.artist),
      songs: List<NormalizedSong>.unmodifiable(songs ?? this.songs),
      songsPage: songsPage ?? this.songsPage,
      songsTotal: clearSongsTotal ? null : (songsTotal ?? this.songsTotal),
      hasMoreSongs: hasMoreSongs ?? this.hasMoreSongs,
      isSongsLoading: isSongsLoading ?? this.isSongsLoading,
      isLoadingMoreSongs: isLoadingMoreSongs ?? this.isLoadingMoreSongs,
      songsError: clearSongsError ? null : (songsError ?? this.songsError),
      isFollowed: isFollowed ?? this.isFollowed,
      libraryRecordId: clearLibraryRecordId
          ? null
          : (libraryRecordId ?? this.libraryRecordId),
      isRefreshing: isRefreshing ?? this.isRefreshing,
      isTogglingFollow: isTogglingFollow ?? this.isTogglingFollow,
      error: clearError ? null : (error ?? this.error),
      libraryError: clearLibraryError
          ? null
          : (libraryError ?? this.libraryError),
    );
  }
}
