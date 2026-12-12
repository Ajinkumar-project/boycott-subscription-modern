import 'package:boycott_subscription/core/constants/api_constants.dart';
import 'package:boycott_subscription/core/network/api_client.dart';
import 'package:boycott_subscription/features/catalog/models/catalog_models.dart';
import 'package:dio/dio.dart';

/// Repository contract for Module 5 (songs, albums, artists, provider playlists).
abstract interface class CatalogRepository {
  Future<NormalizedSong> getSongDetail(
    String providerSongId, {
    CancelToken? cancelToken,
  });

  Future<NormalizedAlbum> getAlbumDetail(
    String providerAlbumId, {
    CancelToken? cancelToken,
  });

  Future<NormalizedArtist> getArtistDetail(
    String providerArtistId, {
    CancelToken? cancelToken,
  });

  Future<ArtistSongsPage> getArtistSongs(
    String providerArtistId, {
    int page = 0,
    CancelToken? cancelToken,
  });

  Future<NormalizedPlaylist> getProviderPlaylistDetail(
    String providerPlaylistToken, {
    int page = 1,
    int pageSize = 50,
    bool full = false,
    CancelToken? cancelToken,
  });
}

/// Django REST implementation of [CatalogRepository].
class BackendCatalogRepository implements CatalogRepository {
  BackendCatalogRepository({required ApiClient apiClient})
    : _apiClient = apiClient;

  final ApiClient _apiClient;

  @override
  Future<NormalizedSong> getSongDetail(
    String providerSongId, {
    CancelToken? cancelToken,
  }) async {
    final id = JsonParsers.validateNonEmptyId(
      providerSongId,
      name: 'provider_song_id',
    );
    final response = await _apiClient.get<NormalizedSong>(
      ApiEndpoints.songDetail(id),
      cancelToken: cancelToken,
      decoder: (json) {
        final map = JsonParsers.requireMap(json, context: 'songDetail');
        return NormalizedSong.fromJson(JsonParsers.asMap(map['song']) ?? map);
      },
    );
    return response.data;
  }

  @override
  Future<NormalizedAlbum> getAlbumDetail(
    String providerAlbumId, {
    CancelToken? cancelToken,
  }) async {
    final id = JsonParsers.validateNonEmptyId(
      providerAlbumId,
      name: 'provider_album_id',
    );
    final response = await _apiClient.get<NormalizedAlbum>(
      ApiEndpoints.albumDetail(id),
      cancelToken: cancelToken,
      decoder: (json) {
        final map = JsonParsers.requireMap(json, context: 'albumDetail');
        return NormalizedAlbum.fromJson(JsonParsers.asMap(map['album']) ?? map);
      },
    );
    return response.data;
  }

  @override
  Future<NormalizedArtist> getArtistDetail(
    String providerArtistId, {
    CancelToken? cancelToken,
  }) async {
    final id = JsonParsers.validateNonEmptyId(
      providerArtistId,
      name: 'provider_artist_id',
    );
    final response = await _apiClient.get<NormalizedArtist>(
      ApiEndpoints.artistDetail(id),
      cancelToken: cancelToken,
      decoder: (json) {
        final map = JsonParsers.requireMap(json, context: 'artistDetail');
        return NormalizedArtist.fromJson(
          JsonParsers.asMap(map['artist']) ?? map,
        );
      },
    );
    return response.data;
  }

  @override
  Future<ArtistSongsPage> getArtistSongs(
    String providerArtistId, {
    int page = 0,
    CancelToken? cancelToken,
  }) async {
    final id = JsonParsers.validateNonEmptyId(
      providerArtistId,
      name: 'provider_artist_id',
    );
    final response = await _apiClient.get<ArtistSongsPage>(
      ApiEndpoints.artistSongs(id),
      queryParameters: <String, dynamic>{'page': page},
      cancelToken: cancelToken,
      decoder: (json) => ArtistSongsPage.fromJson(
        JsonParsers.requireMap(json, context: 'artistSongs'),
      ),
    );
    return response.data;
  }

  @override
  Future<NormalizedPlaylist> getProviderPlaylistDetail(
    String providerPlaylistToken, {
    int page = 1,
    int pageSize = 50,
    bool full = false,
    CancelToken? cancelToken,
  }) async {
    final token = JsonParsers.validateNonEmptyId(
      providerPlaylistToken,
      name: 'provider_playlist_token',
    );
    final response = await _apiClient.get<NormalizedPlaylist>(
      ApiEndpoints.providerPlaylistDetail(token),
      queryParameters: <String, dynamic>{
        'p': page,
        'n': pageSize,
        'full': full,
      },
      cancelToken: cancelToken,
      decoder: (json) {
        final map = JsonParsers.requireMap(
          json,
          context: 'providerPlaylistDetail',
        );
        return NormalizedPlaylist.fromJson(
          JsonParsers.asMap(map['playlist']) ?? map,
        );
      },
    );
    return response.data;
  }
}
