import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/features/catalog/cubit/catalog_detail_status.dart';
import 'package:flutter/foundation.dart';

/// Immutable UI state for `GET /api/songs/<provider_song_id>/` and library
/// favorite synchronization.
@immutable
class SongDetailState {
  const SongDetailState({
    this.status = CatalogDetailStatus.initial,
    this.songId,
    this.song,
    this.isFavorite = false,
    this.libraryRecordId,
    this.isRefreshing = false,
    this.isTogglingFavorite = false,
    this.error,
    this.libraryError,
  });

  const SongDetailState.initial() : this();

  final CatalogDetailStatus status;
  final String? songId;
  final NormalizedSong? song;
  final bool isFavorite;
  final String? libraryRecordId;
  final bool isRefreshing;
  final bool isTogglingFavorite;
  final AppFailure? error;
  final AppFailure? libraryError;

  bool get hasSong => song != null;
  bool get isLoading => status == CatalogDetailStatus.loading && song == null;

  SongDetailState copyWith({
    CatalogDetailStatus? status,
    String? songId,
    NormalizedSong? song,
    bool clearSong = false,
    bool? isFavorite,
    String? libraryRecordId,
    bool clearLibraryRecordId = false,
    bool? isRefreshing,
    bool? isTogglingFavorite,
    AppFailure? error,
    bool clearError = false,
    AppFailure? libraryError,
    bool clearLibraryError = false,
  }) {
    return SongDetailState(
      status: status ?? this.status,
      songId: songId ?? this.songId,
      song: clearSong ? null : (song ?? this.song),
      isFavorite: isFavorite ?? this.isFavorite,
      libraryRecordId: clearLibraryRecordId
          ? null
          : (libraryRecordId ?? this.libraryRecordId),
      isRefreshing: isRefreshing ?? this.isRefreshing,
      isTogglingFavorite: isTogglingFavorite ?? this.isTogglingFavorite,
      error: clearError ? null : (error ?? this.error),
      libraryError: clearLibraryError
          ? null
          : (libraryError ?? this.libraryError),
    );
  }
}
