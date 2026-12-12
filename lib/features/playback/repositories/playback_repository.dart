import 'dart:typed_data';

import 'package:boycott_subscription/core/constants/api_constants.dart';
import 'package:boycott_subscription/core/network/api_client.dart';
import 'package:boycott_subscription/core/network/http_header_utils.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/features/account/models/user_preferences.dart';
import 'package:boycott_subscription/features/playback/models/playback_models.dart';
import 'package:dio/dio.dart';

/// Repository contract for Module 7 (stream resolution, signed stream proxy,
/// and playback telemetry).
abstract interface class PlaybackRepository {
  Future<PlaybackResolution> resolveStream(
    PlaybackResolveRequest request, {
    CancelToken? cancelToken,
  });

  /// Resolves a backend-returned relative or absolute `stream_url` without
  /// modifying query parameters or `?st=` signature tokens.
  Uri resolveStreamUri(String streamUrlOrPath);

  /// Fetches binary audio bytes using the exact `stream_url` returned by
  /// [resolveStream], supporting optional byte-range seeking and progress.
  Future<StreamAudioChunk> fetchResolvedStream(
    PlaybackResolution resolution, {
    String? rangeHeader,
    ProgressCallback? onReceiveProgress,
    CancelToken? cancelToken,
  });

  /// Fetches binary audio bytes from `GET /api/playback/stream/<id>/` using
  /// either an optional `?st=` stream ticket or authenticated Bearer header.
  Future<StreamAudioChunk> fetchStreamChunk(
    String providerSongId, {
    PlaybackQuality? quality,
    String? streamTicket,
    String? rangeHeader,
    ProgressCallback? onReceiveProgress,
    CancelToken? cancelToken,
  });

  Future<PlaybackTelemetryResponse> recordEvent(
    PlaybackTelemetryRequest request, {
    CancelToken? cancelToken,
  });

  Future<PlaybackTelemetryResponse> recordProgress(
    PlaybackTelemetryRequest request, {
    CancelToken? cancelToken,
  });
}

/// Django REST implementation of [PlaybackRepository].
class BackendPlaybackRepository implements PlaybackRepository {
  BackendPlaybackRepository({required ApiClient apiClient})
    : _apiClient = apiClient;

  final ApiClient _apiClient;

  @override
  Future<PlaybackResolution> resolveStream(
    PlaybackResolveRequest request, {
    CancelToken? cancelToken,
  }) async {
    JsonParsers.validateNonEmptyId(request.providerId, name: 'provider_id');
    final response = await _apiClient.post<PlaybackResolution>(
      ApiEndpoints.playbackResolve,
      data: request.toJson(),
      cancelToken: cancelToken,
      decoder: (json) => PlaybackResolution.fromJson(
        JsonParsers.requireMap(json, context: 'playbackResolve'),
      ),
    );
    return response.data.withResolvedUri(
      resolveStreamUri(response.data.streamUrl),
    );
  }

  @override
  Uri resolveStreamUri(String streamUrlOrPath) =>
      _apiClient.resolveUrl(streamUrlOrPath);

  @override
  Future<StreamAudioChunk> fetchResolvedStream(
    PlaybackResolution resolution, {
    String? rangeHeader,
    ProgressCallback? onReceiveProgress,
    CancelToken? cancelToken,
  }) async {
    final uri =
        resolution.resolvedStreamUri ?? resolveStreamUri(resolution.streamUrl);
    final hasTicket = uri.queryParameters.containsKey('st');
    final response = await _apiClient.requestRawUri<List<int>>(
      'GET',
      uri,
      requiresAuth: !hasTicket,
      headers: _rangeHeaders(rangeHeader),
      responseType: ResponseType.bytes,
      cancelToken: cancelToken,
      onReceiveProgress: onReceiveProgress,
    );
    return _toAudioChunk(response);
  }

  @override
  Future<StreamAudioChunk> fetchStreamChunk(
    String providerSongId, {
    PlaybackQuality? quality,
    String? streamTicket,
    String? rangeHeader,
    ProgressCallback? onReceiveProgress,
    CancelToken? cancelToken,
  }) async {
    final id = JsonParsers.validateNonEmptyId(
      providerSongId,
      name: 'provider_song_id',
    );
    final trimmedTicket = streamTicket?.trim();
    final hasTicket = trimmedTicket != null && trimmedTicket.isNotEmpty;

    final query = <String, dynamic>{
      if (quality != null) 'quality': quality.wireValue,
      if (hasTicket) 'st': trimmedTicket,
    };

    final response = await _apiClient.requestRaw<List<int>>(
      'GET',
      ApiEndpoints.playbackStream(id),
      queryParameters: query.isEmpty ? null : query,
      requiresAuth: !hasTicket,
      headers: _rangeHeaders(rangeHeader),
      responseType: ResponseType.bytes,
      cancelToken: cancelToken,
      onReceiveProgress: onReceiveProgress,
    );
    return _toAudioChunk(response);
  }

  @override
  Future<PlaybackTelemetryResponse> recordEvent(
    PlaybackTelemetryRequest request, {
    CancelToken? cancelToken,
  }) async {
    final response = await _apiClient.post<PlaybackTelemetryResponse>(
      ApiEndpoints.playbackEvents,
      data: request.toJson(),
      cancelToken: cancelToken,
      decoder: (json) => PlaybackTelemetryResponse.fromJson(
        JsonParsers.requireMap(json, context: 'playbackEvent'),
      ),
    );
    return response.data;
  }

  @override
  Future<PlaybackTelemetryResponse> recordProgress(
    PlaybackTelemetryRequest request, {
    CancelToken? cancelToken,
  }) async {
    final response = await _apiClient.post<PlaybackTelemetryResponse>(
      ApiEndpoints.playbackProgress,
      data: request.toJson(),
      cancelToken: cancelToken,
      decoder: (json) => PlaybackTelemetryResponse.fromJson(
        JsonParsers.requireMap(json, context: 'playbackProgress'),
      ),
    );
    return response.data;
  }

  static Map<String, dynamic>? _rangeHeaders(String? rangeHeader) {
    final trimmed = rangeHeader?.trim();
    if (trimmed == null || trimmed.isEmpty) {
      return null;
    }
    return <String, dynamic>{'Range': trimmed};
  }

  static StreamAudioChunk _toAudioChunk(Response<List<int>> response) {
    final data = response.data ?? const <int>[];
    final bytes = data is Uint8List ? data : Uint8List.fromList(data);
    return StreamAudioChunk(
      bytes: bytes,
      statusCode: response.statusCode ?? 200,
      contentType: response.headers.value('content-type'),
      contentLength: HttpHeaderUtils.parseContentLength(response.headers),
      contentRange: response.headers.value('content-range'),
      acceptRanges: response.headers.value('accept-ranges'),
    );
  }
}
