import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_taglib/flutter_taglib.dart' as taglib;
import 'package:media_store_plus/media_store_plus.dart';
import 'package:path_provider/path_provider.dart';

class Picture {
  const Picture({required this.mimeType, required this.data});

  final String mimeType;
  final Uint8List data;
}

class SongPipelineService {
  final Dio _dio = Dio();
  final MediaStore _mediaStore = MediaStore();

  Future<String> downloadToTemp(String url, String filename) async {
    final tempDir = await getTemporaryDirectory();
    final path = '${tempDir.path}/$filename.m4a';

    await _dio.download(
      url,
      path,
      options: Options(
        followRedirects: true,
        receiveTimeout: const Duration(minutes: 5),
        sendTimeout: const Duration(minutes: 5),
      ),
    );

    return path;
  }

  Future<Picture?> fetchArtworkBytes(String? imageurl) async {
    if (imageurl == null || imageurl.isEmpty) {
      return null;
    } else {
      final responce = await _dio.get(
        imageurl,
        options: Options(responseType: ResponseType.bytes),
      );
      final bytes = Uint8List.fromList(responce.data);
      return Picture(mimeType: _detectImageMimeType(bytes), data: bytes);
    }
  }

  Future<void> tagfile({
    required String title,
    required String artist,
    required String album,
    required String albumartist,
    required String filePath,
    required String genre,
    int? track,
    int? totaltrack,
    required Picture? artworkBytes,
    int? year,
  }) async {
    final file = taglib.TagLibFile.open(filePath);
    if (file == null) {
      throw StateError('Failed to open audio file for tagging: $filePath');
    }
    try {
      final properties = Map<String, List<String>>.from(file.properties);
      if (albumartist.isNotEmpty) {
        properties[taglib.TagProperties.albumArtist] = <String>[albumartist];
      }
      if (totaltrack != null && totaltrack > 0) {
        properties[taglib.TagProperties.trackTotal] = <String>['$totaltrack'];
      }
      if (properties.isNotEmpty) {
        file.setProperties(properties);
      }

      file.title = title;
      file.artist = artist;
      file.album = album;
      file.genre = genre;
      if (track != null && track > 0) {
        file.track = track;
      }
      if (year != null && year > 0) {
        file.year = year;
      }
      if (artworkBytes != null && artworkBytes.data.isNotEmpty) {
        file.setCover(data: artworkBytes.data, mimeType: artworkBytes.mimeType);
      }

      if (!file.save()) {
        throw StateError(
          taglib.TagLibFile.lastError ??
              'Failed to save metadata tags for $filePath',
        );
      }
    } finally {
      file.close();
    }
  }

  Future<String> saveToDownloads(String filePath) async {
    final uri = await _mediaStore.saveFile(
      tempFilePath: filePath,
      dirType: DirType.download,
      dirName: DirName.download, // optional subfolder
    );

    return uri.toString();
  }

  Future<String> writeLrcToTemp({
    required String title,
    required String lrcContent,
  }) async {
    final tempDir = await getTemporaryDirectory();

    final lrcPath = '${tempDir.path}/$title.lrc';

    final file = File(lrcPath);
    await file.writeAsString(lrcContent, flush: true);
    debugPrint('LRC path: $lrcPath');
    debugPrint('LRC size: ${await File(lrcPath).length()}');

    return saveLrcToMusicFolder(lrcPath);
  }

  Future<String> saveLrcToMusicFolder(String tempLrcPath) async {
    final uri = await _mediaStore.saveFile(
      tempFilePath: tempLrcPath,
      dirType: DirType.download,
      dirName: DirName.download,
      relativePath: 'Boycott Music',
    );

    return uri.toString();
  }

  Future<String> processSong({
    required String audioUrl,
    required String filename,
    required String title,
    required String artist,
    required String album,
    required String albumArtist,
    required String genre,
    int? year,
    int? track,
    int? totalTrack,
    required String artworkUrl,
  }) async {
    final tempPath = await downloadToTemp(audioUrl, filename);

    print(tempPath);
    final artwork = await fetchArtworkBytes(artworkUrl);
    await tagfile(
      title: title,
      artist: artist,
      album: album,
      albumartist: albumArtist,
      filePath: tempPath,
      genre: genre,
      track: track,
      totaltrack: totalTrack,
      artworkBytes: artwork,
      year: year,
    );
    return await saveToDownloads(tempPath);
  }
}

String _detectImageMimeType(Uint8List bytes) {
  if (bytes.length >= 8 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47) {
    return 'image/png';
  }
  if (bytes.length >= 12 &&
      bytes[0] == 0x52 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46 &&
      bytes[3] == 0x46 &&
      bytes[8] == 0x57 &&
      bytes[9] == 0x45 &&
      bytes[10] == 0x42 &&
      bytes[11] == 0x50) {
    return 'image/webp';
  }
  return 'image/jpeg';
}

int? parseYear(String? year) {
  if (year == null || year.isEmpty) return null;

  final match = RegExp(r'\d{4}').firstMatch(year);
  if (match == null) return null;

  return int.tryParse(match.group(0)!);
}
