import 'package:boycott_subscription/Models/song_model.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/features/playback/bloc/player_bloc.dart';
import 'package:boycott_subscription/features/playback/bloc/player_event.dart';
import 'package:boycott_subscription/features/playback/models/queue_item.dart';

/// Shared ID extraction, legacy-UI bridging, and [PlayerBloc] dispatch helpers
/// for normalized catalog entities.
abstract final class CatalogItemHelpers {
  /// Extracts a canonical provider identifier from `providerId`, colon-delimited
  /// `id` (for example `jiosaavn:song:xyz`), or `urlToken`.
  static String extractProviderId(
    String? id, {
    String? providerId,
    String? urlToken,
  }) {
    final direct = providerId?.trim();
    if (direct != null && direct.isNotEmpty) {
      return direct;
    }
    final rawId = id?.trim();
    if (rawId != null && rawId.isNotEmpty) {
      final parts = rawId.split(':');
      final trailing = parts.isNotEmpty ? parts.last.trim() : rawId;
      if (trailing.isNotEmpty) {
        return trailing;
      }
    }
    final token = urlToken?.trim();
    if (token != null && token.isNotEmpty) {
      return token;
    }
    return '';
  }

  /// Resolves the canonical catalog ID for a polymorphic [NormalizedBrowseItem].
  static String effectiveBrowseItemId(NormalizedBrowseItem item) =>
      extractProviderId(
        item.id,
        providerId: item.providerId,
        urlToken: item.urlToken,
      );

  /// Resolves the preferred provider playlist token for
  /// `GET /api/provider-playlists/<token>/`, favoring [NormalizedBrowseItem.urlToken]
  /// when present.
  static String effectiveBrowsePlaylistToken(NormalizedBrowseItem item) {
    final token = item.urlToken?.trim();
    if (token != null && token.isNotEmpty) {
      return token;
    }
    return effectiveBrowseItemId(item);
  }

  /// Resolves the canonical album provider ID.
  static String effectiveAlbumId(NormalizedAlbum album) => extractProviderId(
    album.id,
    providerId: album.providerId,
    urlToken: album.urlToken,
  );

  /// Resolves the canonical artist provider ID.
  static String effectiveArtistId(NormalizedArtist artist) => extractProviderId(
    artist.id,
    providerId: artist.providerId,
    urlToken: artist.urlToken,
  );

  /// Resolves the preferred provider playlist lookup token.
  static String effectivePlaylistToken(NormalizedPlaylist playlist) {
    final token = playlist.urlToken?.trim();
    if (token != null && token.isNotEmpty) {
      return token;
    }
    return extractProviderId(
      playlist.id,
      providerId: playlist.providerId,
      urlToken: playlist.urlToken,
    );
  }

  /// Dispatches a list of [NormalizedSong] tracks to [PlayerBloc] starting at
  /// [initialIndex].
  static void playSongs(
    PlayerBloc? playerBloc,
    List<NormalizedSong> songs, {
    int initialIndex = 0,
    required String sourceContext,
  }) {
    if (playerBloc == null || songs.isEmpty) {
      return;
    }
    final safeIndex = initialIndex.clamp(0, songs.length - 1);
    final queue = songs
        .map(
          (song) =>
              QueueItem.fromNormalizedSong(song, sourceContext: sourceContext),
        )
        .toList(growable: false);
    playerBloc.add(
      SetQueueRequested(
        queue: queue,
        initialIndex: safeIndex,
        autoPlay: true,
        sourceContext: sourceContext,
      ),
    );
  }

  /// Dispatches a single [NormalizedSong] immediately via [PlayTrackRequested].
  static void playSingleSong(
    PlayerBloc? playerBloc,
    NormalizedSong song, {
    required String sourceContext,
  }) {
    if (playerBloc == null) {
      return;
    }
    playerBloc.add(
      PlayTrackRequested(
        track: QueueItem.fromNormalizedSong(song, sourceContext: sourceContext),
        sourceContext: sourceContext,
      ),
    );
  }

  /// Appends or inserts [song] right after the active track in [PlayerBloc].
  static void enqueueSong(
    PlayerBloc? playerBloc,
    NormalizedSong song, {
    bool playNext = false,
    required String sourceContext,
  }) {
    if (playerBloc == null) {
      return;
    }
    playerBloc.add(
      AddToQueueRequested(
        QueueItem.fromNormalizedSong(song, sourceContext: sourceContext),
        playNext: playNext,
      ),
    );
  }

  /// Appends every song from [songs] into [PlayerBloc]'s queue.
  static void enqueueSongs(
    PlayerBloc? playerBloc,
    List<NormalizedSong> songs, {
    required String sourceContext,
  }) {
    if (playerBloc == null || songs.isEmpty) {
      return;
    }
    for (final song in songs) {
      enqueueSong(playerBloc, song, sourceContext: sourceContext);
    }
  }

  /// Bridges a [NormalizedSong] to a legacy [JioSaavnSong] for existing legacy
  /// UI screens (`PlayerPage`, `SongListView`) without fabricating stream URLs.
  static JioSaavnSong toLegacySong(NormalizedSong song) {
    final artistNames = song.artists
        .map((artist) => artist.name.trim())
        .where((name) => name.isNotEmpty)
        .join(', ');
    final artistIds = song.artists
        .map((artist) => artist.id.trim())
        .where((id) => id.isNotEmpty)
        .join(', ');
    return JioSaavnSong(
      id: song.effectiveProviderId,
      title: song.title,
      album: song.album?.title ?? '',
      year: song.releaseYear ?? '',
      music: '',
      musicId: '',
      primaryArtists: artistNames,
      primaryArtistsId: artistIds,
      featuredArtists: '',
      featuredArtistsId: '',
      singers: artistNames,
      starring: '',
      image: song.artworkUrl ?? '',
      label: song.label ?? '',
      albumId: song.album?.id ?? '',
      language: song.language ?? '',
      origin: song.provider ?? 'jiosaavn',
      playCount: '',
      isDrm: 0,
      copyrightText: '',
      kbps320: song.supports320kbps ?? false,
      isDolbyContent: false,
      explicitContent: (song.explicit ?? false) ? 1 : 0,
      hasLyrics: song.hasLyrics ?? false,
      lyricsSnippet: '',
      encryptedDrmMediaUrl: '',
      encryptedMediaUrl: '',
      encryptedMediaPath: '',
      mediaPreviewUrl: '',
      permaUrl: song.permaUrl ?? '',
      albumUrl: '',
      duration: (song.durationSeconds ?? 0).toString(),
      rights: const <String, dynamic>{},
      webp: false,
      cacheState: '',
      starred: '',
      artistMap: const <String, String>{},
      releaseDate: song.releaseDate ?? '',
      vcode: '',
      vlink: '',
      trillerAvailable: false,
      labelUrl: '',
      labelId: '',
      decryptedMediaUrl: '',
      decryptedMediaUrl320kbps: '',
    );
  }
}
