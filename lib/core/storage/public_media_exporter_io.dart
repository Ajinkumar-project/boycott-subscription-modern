import 'dart:io';

import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/platform/platform_capabilities.dart';
import 'package:boycott_subscription/core/storage/download_destination.dart';
import 'package:boycott_subscription/core/storage/download_filename_sanitizer.dart';
import 'package:boycott_subscription/core/storage/offline_media_storage.dart';
import 'package:boycott_subscription/core/storage/offline_media_storage_io.dart';
import 'package:boycott_subscription/core/storage/public_media_exporter.dart';
import 'package:flutter/services.dart';

/// Native Android exporter backed by the `boycott_sub/public_media_export`
/// MethodChannel in `MainActivity.kt`.
///
/// Supports both:
/// - Default scoped-storage export to `Music/Boycott Sub/` (`exportTrack`)
/// - User-selected destination via Android Storage Access Framework
///   (`exportTrackToUserFolder`, `exportLyricsToUserFolder`)
///
/// Copies audio files (preserving their real container extension) and matching
/// `.lrc` sidecars without deleting or modifying the app-private copy under
/// `<app_support>/offline_media/`.
class AndroidPublicMediaExporter implements PublicMediaExporter {
  AndroidPublicMediaExporter({
    required OfflineMediaStorage offlineStorage,
    required PlatformCapabilities capabilities,
    MethodChannel? channel,
  }) : _offlineStorage = offlineStorage,
       _capabilities = capabilities,
       _channel = channel ?? const MethodChannel(_channelName);

  static const String _channelName = 'boycott_sub/public_media_export';

  static const Set<String> _supportedAudioExtensions = <String>{
    'm4a',
    'mp4',
    'aac',
    'mp3',
    'flac',
    'ogg',
    'opus',
    'wav',
    'webm',
  };

  final OfflineMediaStorage _offlineStorage;
  final PlatformCapabilities _capabilities;
  final MethodChannel _channel;

  @override
  bool get isSupported => _capabilities.supportsMediaStoreExport;

  @override
  bool get supportsCustomDestinationPicker =>
      _capabilities.supportsMediaStoreExport;

  @override
  String get targetRelativePath => kPublicMusicExportRelativePath;

  @override
  Future<DownloadDestination?> pickDownloadFolder() async {
    if (!supportsCustomDestinationPicker) {
      throw const ConfigurationFailure(
        message: 'Choosing a download folder is only supported on Android.',
        code: 'PUBLIC_EXPORT_UNSUPPORTED',
      );
    }
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'pickDownloadFolder',
      );
      if (raw == null || (raw['cancelled'] as bool?) == true) {
        return null;
      }
      final treeUri = (raw['treeUri'] as String?)?.trim() ?? '';
      if (treeUri.isEmpty) {
        return null;
      }
      final displayPath = (raw['displayPath'] as String?)?.trim() ?? '';
      final hasPersistable = (raw['hasPersistablePermission'] as bool?) ?? true;
      return DownloadDestination(
        type: DownloadDestinationType.customSaf,
        treeUri: treeUri,
        displayPath: displayPath.isNotEmpty ? displayPath : 'Selected folder',
        isAccessValid: hasPersistable,
        statusMessage: hasPersistable
            ? null
            : 'Folder provider did not grant persistent access. Please reselect if downloads fail after restart.',
      );
    } on PlatformException catch (error) {
      throw mapPlatformException(error);
    }
  }

  @override
  Future<bool> hasPersistedFolderAccess(String treeUri) async {
    if (!supportsCustomDestinationPicker || treeUri.trim().isEmpty) {
      return false;
    }
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'validateDownloadFolder',
        <String, dynamic>{'treeUri': treeUri.trim()},
      );
      return (raw?['valid'] as bool?) ?? false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<PublicMediaExportResult> exportTrackToDestination(
    OfflineTrackRecord record, {
    required DownloadDestination destination,
  }) async {
    if (!destination.isCustomSaf) {
      return exportTrack(record);
    }

    if (!isSupported) {
      throw const ConfigurationFailure(
        message: 'Public Music export is only supported on Android.',
        code: 'PUBLIC_EXPORT_UNSUPPORTED',
      );
    }

    final audioFile = await _requireExistingAudioFile(record);
    final extension = resolveAudioExtension(record);
    _assertSupportedAudioExtension(extension, record.title);
    final baseName = _resolveBaseName(record);
    final audioFilename = '$baseName.$extension';
    final audioMimeType = mimeTypeForExtension(extension);

    final preparedLyrics = await _prepareLrcLyrics(record, baseName);

    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'exportTrackToConfiguredFolder',
        <String, dynamic>{
          'treeUri': destination.treeUri!.trim(),
          'sourceAudioPath': audioFile.path,
          'audioFilename': audioFilename,
          'audioMimeType': audioMimeType,
          'existingAudioUri': record.exportedAudioUri,
          'sourceLyricsPath': preparedLyrics.path,
          'lyricsFilename': preparedLyrics.filename,
          'existingLyricsUri': record.exportedLyricsUri,
        },
      );

      if (raw == null) {
        throw const StorageFailure(
          message: 'Android folder save returned no result.',
          code: 'PUBLIC_EXPORT_EMPTY_RESULT',
        );
      }

      final audioUri = (raw['audioUri'] as String?) ?? '';
      final savedAudioFilename =
          (raw['audioFilename'] as String?) ?? audioFilename;
      final audioRelativePath =
          (raw['audioRelativePath'] as String?) ?? destination.displayPath;
      final alreadyExported = (raw['alreadyExported'] as bool?) ?? false;
      final lyricsExported = (raw['lyricsExported'] as bool?) ?? false;
      final savedLyricsFilename = raw['lyricsFilename'] as String?;
      final savedLyricsRelativePath = raw['lyricsRelativePath'] as String?;
      final lyricsUri = raw['lyricsUri'] as String?;
      final lyricsWarning = raw['lyricsWarning'] as String?;

      final storage = _offlineStorage;
      if (storage is NativeOfflineMediaStorage) {
        await storage.updateExportMetadata(
          record.providerId,
          exportedAudioUri: audioUri,
          exportedLyricsUri: lyricsUri,
          exportedFilename: savedAudioFilename,
          exportedLyricsRelativePath: savedLyricsRelativePath,
        );
      }

      return PublicMediaExportResult(
        providerId: record.providerId,
        audioFilename: savedAudioFilename,
        audioRelativePath: audioRelativePath,
        audioUri: audioUri,
        alreadyExported: alreadyExported,
        lyricsExported: lyricsExported,
        lyricsFilename: savedLyricsFilename,
        lyricsRelativePath: savedLyricsRelativePath,
        lyricsUri: lyricsUri,
        lyricsWarning: lyricsWarning,
      );
    } on PlatformException catch (error) {
      throw mapPlatformException(error);
    } finally {
      await _cleanupTempLyrics(preparedLyrics);
    }
  }

  @override
  Future<PublicMediaExportResult> exportTrack(OfflineTrackRecord record) async {
    if (!isSupported) {
      throw const ConfigurationFailure(
        message: 'Public Music export is only supported on Android.',
        code: 'PUBLIC_EXPORT_UNSUPPORTED',
      );
    }

    final audioFile = await _requireExistingAudioFile(record);
    final extension = resolveAudioExtension(record);
    _assertSupportedAudioExtension(extension, record.title);
    final baseName = _resolveBaseName(record);
    final audioFilename = '$baseName.$extension';
    final audioMimeType = mimeTypeForExtension(extension);

    final preparedLyrics = await _prepareLrcLyrics(record, baseName);

    try {
      final raw = await _channel
          .invokeMapMethod<String, dynamic>('exportTrack', <String, dynamic>{
            'sourceAudioPath': audioFile.path,
            'audioFilename': audioFilename,
            'audioMimeType': audioMimeType,
            'title': record.title,
            'artist': record.artist ?? '',
            'album': record.album ?? '',
            'folderName': kPublicMusicExportFolder,
            'relativePath': kPublicMusicExportRelativePath,
            'existingAudioUri': record.exportedAudioUri,
            'sourceLyricsPath': preparedLyrics.path,
            'lyricsFilename': preparedLyrics.filename,
            'existingLyricsUri': record.exportedLyricsUri,
            'existingLyricsRelativePath': record.exportedLyricsRelativePath,
          });

      if (raw == null) {
        throw const StorageFailure(
          message: 'Android export returned no result.',
          code: 'PUBLIC_EXPORT_EMPTY_RESULT',
        );
      }

      final audioUri = (raw['audioUri'] as String?) ?? '';
      final savedAudioFilename =
          (raw['audioFilename'] as String?) ?? audioFilename;
      final audioRelativePath =
          (raw['audioRelativePath'] as String?) ??
          kPublicMusicExportRelativePath;
      final alreadyExported = (raw['alreadyExported'] as bool?) ?? false;
      final lyricsExported = (raw['lyricsExported'] as bool?) ?? false;
      final savedLyricsFilename = raw['lyricsFilename'] as String?;
      final savedLyricsRelativePath = raw['lyricsRelativePath'] as String?;
      final lyricsUri = raw['lyricsUri'] as String?;
      final lyricsWarning = raw['lyricsWarning'] as String?;

      final storage = _offlineStorage;
      if (storage is NativeOfflineMediaStorage) {
        await storage.updateExportMetadata(
          record.providerId,
          exportedAudioUri: audioUri,
          exportedLyricsUri: lyricsUri,
          exportedFilename: savedAudioFilename,
          exportedLyricsRelativePath: savedLyricsRelativePath,
        );
      }

      return PublicMediaExportResult(
        providerId: record.providerId,
        audioFilename: savedAudioFilename,
        audioRelativePath: audioRelativePath,
        audioUri: audioUri,
        alreadyExported: alreadyExported,
        lyricsExported: lyricsExported,
        lyricsFilename: savedLyricsFilename,
        lyricsRelativePath: savedLyricsRelativePath,
        lyricsUri: lyricsUri,
        lyricsWarning: lyricsWarning,
      );
    } on PlatformException catch (error) {
      throw mapPlatformException(error);
    } finally {
      await _cleanupTempLyrics(preparedLyrics);
    }
  }

  @override
  Future<PublicMediaExportResult> exportTrackToUserFolder(
    OfflineTrackRecord record,
  ) async {
    if (!supportsCustomDestinationPicker) {
      throw const ConfigurationFailure(
        message: 'Choosing an export folder is only supported on Android.',
        code: 'PUBLIC_EXPORT_UNSUPPORTED',
      );
    }

    final audioFile = await _requireExistingAudioFile(record);
    final extension = resolveAudioExtension(record);
    _assertSupportedAudioExtension(extension, record.title);
    final baseName = _resolveBaseName(record);
    final audioFilename = '$baseName.$extension';
    final audioMimeType = mimeTypeForExtension(extension);

    final preparedLyrics = await _prepareLrcLyrics(record, baseName);

    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'exportTrackToPickedFolder',
        <String, dynamic>{
          'sourceAudioPath': audioFile.path,
          'audioFilename': audioFilename,
          'audioMimeType': audioMimeType,
          'sourceLyricsPath': preparedLyrics.path,
          'lyricsFilename': preparedLyrics.filename,
        },
      );

      if (raw == null || (raw['cancelled'] as bool?) == true) {
        return PublicMediaExportResult(
          providerId: record.providerId,
          audioFilename: audioFilename,
          audioRelativePath: 'selected folder',
          audioUri: '',
          cancelled: true,
        );
      }

      final audioUri = (raw['audioUri'] as String?) ?? '';
      final savedAudioFilename =
          (raw['audioFilename'] as String?) ?? audioFilename;
      final audioRelativePath =
          (raw['audioRelativePath'] as String?) ?? 'selected folder';
      final alreadyExported = (raw['alreadyExported'] as bool?) ?? false;
      final lyricsExported = (raw['lyricsExported'] as bool?) ?? false;
      final savedLyricsFilename = raw['lyricsFilename'] as String?;
      final savedLyricsRelativePath = raw['lyricsRelativePath'] as String?;
      final lyricsUri = raw['lyricsUri'] as String?;
      final lyricsWarning = raw['lyricsWarning'] as String?;

      return PublicMediaExportResult(
        providerId: record.providerId,
        audioFilename: savedAudioFilename,
        audioRelativePath: audioRelativePath,
        audioUri: audioUri,
        alreadyExported: alreadyExported,
        lyricsExported: lyricsExported,
        lyricsFilename: savedLyricsFilename,
        lyricsRelativePath: savedLyricsRelativePath,
        lyricsUri: lyricsUri,
        lyricsWarning: lyricsWarning,
      );
    } on PlatformException catch (error) {
      throw mapPlatformException(error);
    } finally {
      await _cleanupTempLyrics(preparedLyrics);
    }
  }

  @override
  Future<PublicMediaExportResult> exportLyricsToUserFolder(
    OfflineTrackRecord record,
  ) async {
    if (!supportsCustomDestinationPicker) {
      throw const ConfigurationFailure(
        message: 'Exporting lyrics to a folder is only supported on Android.',
        code: 'PUBLIC_EXPORT_UNSUPPORTED',
      );
    }

    final baseName = _resolveBaseName(record);
    final preparedLyrics = await _prepareLrcLyrics(record, baseName);
    if (preparedLyrics.path == null || preparedLyrics.filename == null) {
      throw NotFoundFailure(
        message:
            'No synced .lrc lyrics are available locally for "${record.title}".',
        code: 'LYRICS_NOT_FOUND',
        statusCode: 404,
      );
    }

    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'exportLyricsToPickedFolder',
        <String, dynamic>{
          'sourceLyricsPath': preparedLyrics.path,
          'lyricsFilename': preparedLyrics.filename,
        },
      );

      if (raw == null || (raw['cancelled'] as bool?) == true) {
        return PublicMediaExportResult(
          providerId: record.providerId,
          audioFilename: '',
          audioRelativePath: 'selected folder',
          audioUri: '',
          cancelled: true,
        );
      }

      final lyricsExported = (raw['lyricsExported'] as bool?) ?? false;
      final savedLyricsFilename =
          (raw['lyricsFilename'] as String?) ?? preparedLyrics.filename;
      final savedLyricsRelativePath =
          (raw['lyricsRelativePath'] as String?) ?? 'selected folder';
      final lyricsUri = raw['lyricsUri'] as String?;
      final alreadyExported = (raw['alreadyExported'] as bool?) ?? false;
      final lyricsWarning = raw['lyricsWarning'] as String?;

      return PublicMediaExportResult(
        providerId: record.providerId,
        audioFilename: '',
        audioRelativePath: savedLyricsRelativePath,
        audioUri: '',
        alreadyExported: alreadyExported,
        lyricsExported: lyricsExported,
        lyricsFilename: savedLyricsFilename,
        lyricsRelativePath: savedLyricsRelativePath,
        lyricsUri: lyricsUri,
        lyricsWarning: lyricsWarning,
      );
    } on PlatformException catch (error) {
      throw mapPlatformException(error);
    } finally {
      await _cleanupTempLyrics(preparedLyrics);
    }
  }

  Future<File> _requireExistingAudioFile(OfflineTrackRecord record) async {
    final audioFile = File(record.audioLocation);
    if (record.audioLocation.trim().isEmpty || !await audioFile.exists()) {
      throw NotFoundFailure(
        message: 'Offline audio file for "${record.title}" was not found.',
        code: 'OFFLINE_SOURCE_NOT_FOUND',
        statusCode: 404,
      );
    }
    return audioFile;
  }

  void _assertSupportedAudioExtension(String extension, String title) {
    if (!_supportedAudioExtensions.contains(extension.toLowerCase())) {
      throw ValidationFailure(
        message: 'Unsupported audio format ".$extension" for "$title".',
        code: 'UNSUPPORTED_FORMAT',
        statusCode: 400,
      );
    }
  }

  String _resolveBaseName(OfflineTrackRecord record) {
    return sanitizeExportBaseName(
      record.title.trim().isNotEmpty
          ? record.title
          : (record.baseFilename ?? record.providerId),
      fallback: OfflinePathSanitizer.safeTrackId(record.providerId),
    );
  }

  Future<({String? path, String? filename, bool isTemp})> _prepareLrcLyrics(
    OfflineTrackRecord record,
    String baseName,
  ) async {
    String? lyricsPath;
    String? lyricsFilename;
    bool isTempLyricsFile = false;

    final existingLyricsPath = record.lyricsLocation?.trim();
    if (existingLyricsPath != null && existingLyricsPath.isNotEmpty) {
      final candidate = File(existingLyricsPath);
      if (await candidate.exists()) {
        final content = await candidate.readAsString();
        if (content.trim().isNotEmpty) {
          final isLrc =
              record.lyricsFormat == OfflineLyricsFormat.lrc ||
              existingLyricsPath.toLowerCase().endsWith('.lrc');
          if (isLrc) {
            lyricsPath = candidate.path;
            lyricsFilename = '$baseName.lrc';
          }
        }
      }
    }

    if (lyricsPath == null) {
      final rawLyrics = await _offlineStorage.readLyrics(record.providerId);
      if (rawLyrics != null &&
          rawLyrics.trim().isNotEmpty &&
          record.lyricsFormat == OfflineLyricsFormat.lrc) {
        final tempDir = await Directory.systemTemp.createTemp('boycott_lrc_');
        final tempFile = File('${tempDir.path}/$baseName.lrc');
        await tempFile.writeAsString(rawLyrics, flush: true);
        lyricsPath = tempFile.path;
        lyricsFilename = '$baseName.lrc';
        isTempLyricsFile = true;
      }
    }

    return (
      path: lyricsPath,
      filename: lyricsFilename,
      isTemp: isTempLyricsFile,
    );
  }

  Future<void> _cleanupTempLyrics(
    ({String? path, String? filename, bool isTemp}) prepared,
  ) async {
    final tempLyricsPath = prepared.isTemp ? prepared.path : null;
    if (tempLyricsPath != null) {
      try {
        final parent = File(tempLyricsPath).parent;
        if (await parent.exists()) {
          await parent.delete(recursive: true);
        }
      } catch (_) {}
    }
  }

  /// Maps Android plugin exceptions to typed [AppFailure] instances.
  static AppFailure mapPlatformException(PlatformException error) {
    final code = error.code.toUpperCase();
    final message = error.message ?? 'Failed to export audio file.';
    final lower = '$code $message'.toLowerCase();

    if (code == 'INSUFFICIENT_STORAGE' ||
        lower.contains('no space') ||
        lower.contains('enospc') ||
        lower.contains('not enough space')) {
      return StorageFailure(
        message: 'Insufficient device storage to export this file.',
        code: 'INSUFFICIENT_STORAGE',
        cause: error,
        isInsufficientSpace: true,
      );
    }

    if (code == 'PERMISSION_DENIED' ||
        code == 'DESTINATION_INACCESSIBLE' ||
        lower.contains('securityexception') ||
        lower.contains('permission denied')) {
      return AuthorizationFailure(
        message: code == 'DESTINATION_INACCESSIBLE'
            ? (error.message?.trim().isNotEmpty == true
                  ? error.message!.trim()
                  : 'Access to the selected download folder was revoked. Please choose a folder again in Settings.')
            : 'Storage permission was denied while exporting this track.',
        code: code == 'DESTINATION_INACCESSIBLE'
            ? 'DESTINATION_INACCESSIBLE'
            : 'EXPORT_PERMISSION_DENIED',
        statusCode: 403,
        cause: error,
      );
    }

    if (code == 'SOURCE_NOT_FOUND' || code == 'LYRICS_NOT_FOUND') {
      return NotFoundFailure(
        message: message,
        code: code == 'LYRICS_NOT_FOUND'
            ? 'LYRICS_NOT_FOUND'
            : 'OFFLINE_SOURCE_NOT_FOUND',
        statusCode: 404,
        cause: error,
      );
    }

    if (code == 'UNSUPPORTED_FORMAT' || code == 'DESTINATION_INVALID') {
      return ValidationFailure(
        message: message,
        code: code,
        statusCode: 400,
        cause: error,
      );
    }

    if (code == 'EXPORT_BUSY') {
      return ValidationFailure(
        message: 'Another export folder picker is already open.',
        code: 'EXPORT_BUSY',
        statusCode: 409,
        cause: error,
      );
    }

    return StorageFailure(
      message: message,
      code: 'PUBLIC_EXPORT_FAILED',
      cause: error,
    );
  }

  /// Preserves the actual container extension from [record] or its audio path.
  static String resolveAudioExtension(OfflineTrackRecord record) {
    final container = record.container?.trim().toLowerCase() ?? '';
    if (container.isNotEmpty) {
      return container.replaceFirst(RegExp(r'^\.'), '');
    }
    final dot = record.audioLocation.lastIndexOf('.');
    if (dot >= 0 && dot < record.audioLocation.length - 1) {
      final ext = record.audioLocation.substring(dot + 1).trim().toLowerCase();
      if (RegExp(r'^[a-z0-9]{2,5}$').hasMatch(ext)) {
        return ext;
      }
    }
    return 'm4a';
  }

  static String mimeTypeForExtension(String ext) {
    return switch (ext.toLowerCase()) {
      'm4a' || 'mp4' || 'aac' => 'audio/mp4',
      'mp3' => 'audio/mpeg',
      'flac' => 'audio/flac',
      'ogg' || 'opus' => 'audio/ogg',
      'wav' => 'audio/wav',
      'webm' => 'audio/webm',
      _ => 'audio/mp4',
    };
  }

  static String sanitizeExportBaseName(
    String raw, {
    String fallback = 'track',
  }) {
    return DownloadFilenameSanitizer.sanitizeBaseName(raw, fallback: fallback);
  }
}

PublicMediaExporter createPlatformPublicMediaExporter({
  required OfflineMediaStorage offlineStorage,
  required PlatformCapabilities capabilities,
}) {
  return AndroidPublicMediaExporter(
    offlineStorage: offlineStorage,
    capabilities: capabilities,
  );
}
