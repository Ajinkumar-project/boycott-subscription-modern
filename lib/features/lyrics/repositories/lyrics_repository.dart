import 'package:boycott_subscription/core/constants/api_constants.dart';
import 'package:boycott_subscription/core/network/api_client.dart';
import 'package:boycott_subscription/core/network/http_header_utils.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/features/lyrics/models/lyrics_models.dart';
import 'package:dio/dio.dart';

/// Repository contract for Module 6 (`/api/songs/<id>/lyrics/` and
/// `/api/songs/<id>/lyrics/download/`).
abstract interface class LyricsRepository {
  Future<TrackLyrics> getSongLyrics(
    String providerSongId, {
    CancelToken? cancelToken,
  });

  Future<DownloadedLyricsFile> downloadSongLyrics(
    String providerSongId, {
    CancelToken? cancelToken,
  });
}

/// Django REST implementation of [LyricsRepository].
class BackendLyricsRepository implements LyricsRepository {
  BackendLyricsRepository({required ApiClient apiClient})
    : _apiClient = apiClient;

  final ApiClient _apiClient;

  @override
  Future<TrackLyrics> getSongLyrics(
    String providerSongId, {
    CancelToken? cancelToken,
  }) async {
    final id = JsonParsers.validateNonEmptyId(
      providerSongId,
      name: 'provider_song_id',
    );
    final response = await _apiClient.get<TrackLyrics>(
      ApiEndpoints.songLyrics(id),
      cancelToken: cancelToken,
      decoder: (json) => TrackLyrics.fromJson(
        JsonParsers.requireMap(json, context: 'songLyrics'),
      ),
    );
    return response.data;
  }

  @override
  Future<DownloadedLyricsFile> downloadSongLyrics(
    String providerSongId, {
    CancelToken? cancelToken,
  }) async {
    final id = JsonParsers.validateNonEmptyId(
      providerSongId,
      name: 'provider_song_id',
    );
    final response = await _apiClient.requestRaw<String>(
      'GET',
      ApiEndpoints.songLyricsDownload(id),
      responseType: ResponseType.plain,
      cancelToken: cancelToken,
    );
    final filename = HttpHeaderUtils.parseAttachmentFilename(response.headers);
    final format = _inferFormat(filename);

    return DownloadedLyricsFile(
      content: response.data ?? '',
      filename: filename,
      format: format,
      contentType: response.headers.value('content-type'),
    );
  }

  static String? _inferFormat(String? filename) {
    if (filename == null) return null;
    final lower = filename.toLowerCase();
    if (lower.endsWith('.lrc')) return 'lrc';
    if (lower.endsWith('.txt')) return 'txt';
    return null;
  }
}
