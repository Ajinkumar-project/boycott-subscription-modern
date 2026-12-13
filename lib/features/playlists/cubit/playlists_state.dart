import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/features/playlists/models/playlist_models.dart';

/// Lifecycle states for the user's playlists collection (`GET /api/playlists/`).
enum PlaylistsStatus {
  initial,
  loading,
  loaded,
  empty,
  offline,
  error,
  unauthenticated,
}

/// Lifecycle states for the selected playlist detail (`GET /api/playlists/<id>/`).
enum PlaylistDetailStatus {
  initial,
  loading,
  loaded,
  empty,
  offline,
  error,
  unauthenticated,
}

/// Immutable state exposed by `PlaylistsCubit`.
class PlaylistsState {
  const PlaylistsState({
    required this.status,
    this.playlists = const <UserPlaylist>[],
    this.selectedPlaylistId,
    this.selectedPlaylist,
    this.detailStatus = PlaylistDetailStatus.initial,
    this.isRefreshing = false,
    this.isDetailRefreshing = false,
    this.isFromCache = false,
    this.isCreating = false,
    this.isMutatingMetadata = false,
    this.isDeleting = false,
    this.isReordering = false,
    this.inFlightTrackAdditions = const <String>{},
    this.inFlightTrackRemovals = const <String>{},
    this.error,
    this.detailError,
    this.mutationError,
    this.lastUpdatedAt,
  });

  const PlaylistsState.initial() : this(status: PlaylistsStatus.initial);

  final PlaylistsStatus status;
  final List<UserPlaylist> playlists;
  final int? selectedPlaylistId;
  final UserPlaylist? selectedPlaylist;
  final PlaylistDetailStatus detailStatus;
  final bool isRefreshing;
  final bool isDetailRefreshing;
  final bool isFromCache;
  final bool isCreating;
  final bool isMutatingMetadata;
  final bool isDeleting;
  final bool isReordering;
  final Set<String> inFlightTrackAdditions;
  final Set<String> inFlightTrackRemovals;
  final AppFailure? error;
  final AppFailure? detailError;
  final AppFailure? mutationError;
  final DateTime? lastUpdatedAt;

  bool get isLoading => status == PlaylistsStatus.loading;
  bool get isDetailLoading => detailStatus == PlaylistDetailStatus.loading;
  bool get hasPlaylists => playlists.isNotEmpty;
  List<UserPlaylistTrack> get selectedTracks =>
      selectedPlaylist?.tracks ?? const <UserPlaylistTrack>[];

  UserPlaylist? findPlaylistById(int playlistId) {
    for (final playlist in playlists) {
      if (playlist.id == playlistId) {
        return playlist;
      }
    }
    if (selectedPlaylist?.id == playlistId) {
      return selectedPlaylist;
    }
    return null;
  }

  PlaylistsState copyWith({
    PlaylistsStatus? status,
    List<UserPlaylist>? playlists,
    int? selectedPlaylistId,
    bool clearSelectedPlaylistId = false,
    UserPlaylist? selectedPlaylist,
    bool clearSelectedPlaylist = false,
    PlaylistDetailStatus? detailStatus,
    bool? isRefreshing,
    bool? isDetailRefreshing,
    bool? isFromCache,
    bool? isCreating,
    bool? isMutatingMetadata,
    bool? isDeleting,
    bool? isReordering,
    Set<String>? inFlightTrackAdditions,
    Set<String>? inFlightTrackRemovals,
    AppFailure? error,
    bool clearError = false,
    AppFailure? detailError,
    bool clearDetailError = false,
    AppFailure? mutationError,
    bool clearMutationError = false,
    DateTime? lastUpdatedAt,
    bool clearLastUpdatedAt = false,
  }) {
    return PlaylistsState(
      status: status ?? this.status,
      playlists: playlists ?? this.playlists,
      selectedPlaylistId: clearSelectedPlaylistId
          ? null
          : (selectedPlaylistId ?? this.selectedPlaylistId),
      selectedPlaylist: clearSelectedPlaylist
          ? null
          : (selectedPlaylist ?? this.selectedPlaylist),
      detailStatus: detailStatus ?? this.detailStatus,
      isRefreshing: isRefreshing ?? this.isRefreshing,
      isDetailRefreshing: isDetailRefreshing ?? this.isDetailRefreshing,
      isFromCache: isFromCache ?? this.isFromCache,
      isCreating: isCreating ?? this.isCreating,
      isMutatingMetadata: isMutatingMetadata ?? this.isMutatingMetadata,
      isDeleting: isDeleting ?? this.isDeleting,
      isReordering: isReordering ?? this.isReordering,
      inFlightTrackAdditions:
          inFlightTrackAdditions ?? this.inFlightTrackAdditions,
      inFlightTrackRemovals:
          inFlightTrackRemovals ?? this.inFlightTrackRemovals,
      error: clearError ? null : (error ?? this.error),
      detailError: clearDetailError ? null : (detailError ?? this.detailError),
      mutationError: clearMutationError
          ? null
          : (mutationError ?? this.mutationError),
      lastUpdatedAt: clearLastUpdatedAt
          ? null
          : (lastUpdatedAt ?? this.lastUpdatedAt),
    );
  }
}
