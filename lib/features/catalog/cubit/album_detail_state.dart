import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/features/catalog/cubit/catalog_detail_status.dart';
import 'package:flutter/foundation.dart';

/// Immutable UI state for `GET /api/albums/<provider_album_id>/` and saved
/// album synchronization.
@immutable
class AlbumDetailState {
  const AlbumDetailState({
    this.status = CatalogDetailStatus.initial,
    this.albumId,
    this.album,
    this.isSaved = false,
    this.libraryRecordId,
    this.isRefreshing = false,
    this.isTogglingSaved = false,
    this.error,
    this.libraryError,
  });

  const AlbumDetailState.initial() : this();

  final CatalogDetailStatus status;
  final String? albumId;
  final NormalizedAlbum? album;
  final bool isSaved;
  final String? libraryRecordId;
  final bool isRefreshing;
  final bool isTogglingSaved;
  final AppFailure? error;
  final AppFailure? libraryError;

  List<NormalizedSong> get songs => album?.songs ?? const <NormalizedSong>[];
  bool get hasAlbum => album != null;
  bool get hasSongs => songs.isNotEmpty;
  bool get isLoading => status == CatalogDetailStatus.loading && album == null;

  AlbumDetailState copyWith({
    CatalogDetailStatus? status,
    String? albumId,
    NormalizedAlbum? album,
    bool clearAlbum = false,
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
    return AlbumDetailState(
      status: status ?? this.status,
      albumId: albumId ?? this.albumId,
      album: clearAlbum ? null : (album ?? this.album),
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
