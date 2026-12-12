import 'dart:typed_data';

import 'package:boycott_subscription/core/constants/api_constants.dart';
import 'package:boycott_subscription/core/network/api_client.dart';
import 'package:boycott_subscription/core/network/http_header_utils.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/features/account/models/user_preferences.dart';
import 'package:boycott_subscription/features/downloads/models/download_models.dart';
import 'package:boycott_subscription/features/lyrics/models/lyrics_models.dart';
import 'package:dio/dio.dart';

/// Repository contract for Module 8 (direct device download resolution/fetch
/// and server-managed download records).
abstract interface class DownloadsRepository {
  Future<DownloadResolveResponse> resolveDownload(
    DownloadResolveRequest request, {
    CancelToken? cancelToken,
  });

  Future<DownloadedBinaryFile> downloadDirectAudio(
    String providerSongId, {
    PlaybackQuality? quality,
    ProgressCallback? onReceiveProgress,
    CancelToken? cancelToken,
  });

  Future<ServerDownloadsListResponse> listServerDownloads({
    CancelToken? cancelToken,
  });

  Future<ServerDownloadRecord> createServerDownload(
    DownloadResolveRequest request, {
    CancelToken? cancelToken,
  });

  Future<ServerDownloadRecord> getServerDownload(
    int downloadId, {
    CancelToken? cancelToken,
  });

  Future<ServerDownloadRecord> getServerDownloadStatus(
    int downloadId, {
    CancelToken? cancelToken,
  });

  Future<RenameDownloadResponse> renameServerDownload(
    int downloadId, {
    required String name,
    CancelToken? cancelToken,
  });

  Future<DeleteResourceResponse> deleteServerDownload(
    int downloadId, {
    CancelToken? cancelToken,
  });

  Future<DownloadedBinaryFile> downloadServerFile(
    int downloadId, {
    ProgressCallback? onReceiveProgress,
    CancelToken? cancelToken,
  });

  Future<DownloadedLyricsFile> downloadServerLyrics(
    int downloadId, {
    CancelToken? cancelToken,
  });
}

/// Django REST implementation of [DownloadsRepository].
class BackendDownloadsRepository implements DownloadsRepository {
  BackendDownloadsRepository({required ApiClient apiClient})
    : _apiClient = apiClient;

  final ApiClient _apiClient;

  @override
  Future<DownloadResolveResponse> resolveDownload(
    DownloadResolveRequest request, {
    CancelToken? cancelToken,
  }) async {
    JsonParsers.validateNonEmptyId(request.providerId, name: 'provider_id');
    final response = await _apiClient.post<DownloadResolveResponse>(
      ApiEndpoints.downloadsResolve,
      data: request.toJson(),
      cancelToken: cancelToken,
      decoder: (json) => DownloadResolveResponse.fromJson(
        JsonParsers.requireMap(json, context: 'downloadResolve'),
      ),
    );
    return response.data;
  }

  @override
  Future<DownloadedBinaryFile> downloadDirectAudio(
    String providerSongId, {
    PlaybackQuality? quality,
    ProgressCallback? onReceiveProgress,
    CancelToken? cancelToken,
  }) async {
    final id = JsonParsers.validateNonEmptyId(
      providerSongId,
      name: 'provider_song_id',
    );
    final response = await _apiClient.requestRaw<List<int>>(
      'GET',
      ApiEndpoints.downloadsDirect(id),
      queryParameters: quality != null
          ? <String, dynamic>{'quality': quality.wireValue}
          : null,
      responseType: ResponseType.bytes,
      cancelToken: cancelToken,
      onReceiveProgress: onReceiveProgress,
    );
    return _toBinaryFile(response);
  }

  @override
  Future<ServerDownloadsListResponse> listServerDownloads({
    CancelToken? cancelToken,
  }) async {
    final response = await _apiClient.get<ServerDownloadsListResponse>(
      ApiEndpoints.downloads,
      cancelToken: cancelToken,
      decoder: (json) => ServerDownloadsListResponse.fromJson(
        JsonParsers.requireMap(json, context: 'serverDownloads'),
      ),
    );
    return response.data;
  }

  @override
  Future<ServerDownloadRecord> createServerDownload(
    DownloadResolveRequest request, {
    CancelToken? cancelToken,
  }) async {
    JsonParsers.validateNonEmptyId(request.providerId, name: 'provider_id');
    final response = await _apiClient.post<ServerDownloadRecord>(
      ApiEndpoints.downloads,
      data: request.toJson(),
      cancelToken: cancelToken,
      decoder: (json) => ServerDownloadRecord.fromJson(
        JsonParsers.requireMap(json, context: 'createServerDownload'),
      ),
    );
    return response.data;
  }

  @override
  Future<ServerDownloadRecord> getServerDownload(
    int downloadId, {
    CancelToken? cancelToken,
  }) async {
    final response = await _apiClient.get<ServerDownloadRecord>(
      ApiEndpoints.downloadDetail(downloadId),
      cancelToken: cancelToken,
      decoder: (json) => ServerDownloadRecord.fromJson(
        JsonParsers.requireMap(json, context: 'serverDownloadDetail'),
      ),
    );
    return response.data;
  }

  @override
  Future<ServerDownloadRecord> getServerDownloadStatus(
    int downloadId, {
    CancelToken? cancelToken,
  }) async {
    final response = await _apiClient.get<ServerDownloadRecord>(
      ApiEndpoints.downloadStatus(downloadId),
      cancelToken: cancelToken,
      decoder: (json) => ServerDownloadRecord.fromJson(
        JsonParsers.requireMap(json, context: 'serverDownloadStatus'),
      ),
    );
    return response.data;
  }

  @override
  Future<RenameDownloadResponse> renameServerDownload(
    int downloadId, {
    required String name,
    CancelToken? cancelToken,
  }) async {
    final trimmedName = JsonParsers.validateNonEmptyId(name, name: 'name');
    final response = await _apiClient.patch<RenameDownloadResponse>(
      ApiEndpoints.downloadDetail(downloadId),
      data: <String, dynamic>{'name': trimmedName},
      cancelToken: cancelToken,
      decoder: (json) => RenameDownloadResponse.fromJson(
        JsonParsers.requireMap(json, context: 'renameServerDownload'),
      ),
    );
    return response.data;
  }

  @override
  Future<DeleteResourceResponse> deleteServerDownload(
    int downloadId, {
    CancelToken? cancelToken,
  }) async {
    final response = await _apiClient.delete<DeleteResourceResponse>(
      ApiEndpoints.downloadDetail(downloadId),
      cancelToken: cancelToken,
      decoder: (json) => DeleteResourceResponse.fromJson(
        JsonParsers.requireMap(json, context: 'deleteServerDownload'),
      ),
    );
    return response.data;
  }

  @override
  Future<DownloadedBinaryFile> downloadServerFile(
    int downloadId, {
    ProgressCallback? onReceiveProgress,
    CancelToken? cancelToken,
  }) async {
    final response = await _apiClient.requestRaw<List<int>>(
      'GET',
      ApiEndpoints.downloadFile(downloadId),
      responseType: ResponseType.bytes,
      cancelToken: cancelToken,
      onReceiveProgress: onReceiveProgress,
    );
    return _toBinaryFile(response);
  }

  @override
  Future<DownloadedLyricsFile> downloadServerLyrics(
    int downloadId, {
    CancelToken? cancelToken,
  }) async {
    final response = await _apiClient.requestRaw<String>(
      'GET',
      ApiEndpoints.downloadLyrics(downloadId),
      responseType: ResponseType.plain,
      cancelToken: cancelToken,
    );
    final filename = HttpHeaderUtils.parseAttachmentFilename(response.headers);
    final lower = filename?.toLowerCase();
    final format = lower == null
        ? null
        : (lower.endsWith('.lrc')
              ? 'lrc'
              : (lower.endsWith('.txt') ? 'txt' : null));

    return DownloadedLyricsFile(
      content: response.data ?? '',
      filename: filename,
      format: format,
      contentType: response.headers.value('content-type'),
    );
  }

  static DownloadedBinaryFile _toBinaryFile(Response<List<int>> response) {
    final data = response.data ?? const <int>[];
    final bytes = data is Uint8List ? data : Uint8List.fromList(data);
    return DownloadedBinaryFile(
      bytes: bytes,
      filename: HttpHeaderUtils.parseAttachmentFilename(response.headers),
      contentType: response.headers.value('content-type'),
      contentLength: HttpHeaderUtils.parseContentLength(response.headers),
    );
  }
}
