import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:boycott_subscription/Bloc/bloc_model.dart';
import 'package:boycott_subscription/Downloads/song_pipeline_service.dart';
import 'package:boycott_subscription/Ui/player_page.dart';
import 'package:boycott_subscription/Ui/settings_page.dart';
import 'package:boycott_subscription/core/config/app_config.dart';
import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/network/api_client.dart';
import 'package:boycott_subscription/core/network/models/auth_models.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/core/platform/platform_capabilities.dart';
import 'package:boycott_subscription/core/storage/auth_session_storage.dart';
import 'package:boycott_subscription/core/storage/download_destination.dart';
import 'package:boycott_subscription/core/storage/download_filename_sanitizer.dart';
import 'package:boycott_subscription/core/storage/offline_media_storage.dart';
import 'package:boycott_subscription/core/storage/offline_media_storage_io.dart';
import 'package:boycott_subscription/core/storage/preferences_storage.dart';
import 'package:boycott_subscription/core/storage/public_media_exporter.dart';
import 'package:boycott_subscription/core/storage/public_media_exporter_io.dart';
import 'package:boycott_subscription/features/account/models/user_preferences.dart';
import 'package:boycott_subscription/features/account/repositories/account_repository.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_cubit.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_state.dart';
import 'package:boycott_subscription/features/catalog/utils/catalog_item_helpers.dart';
import 'package:boycott_subscription/features/downloads/cubit/downloads_cubit.dart';
import 'package:boycott_subscription/features/downloads/repositories/downloads_repository.dart';
import 'package:boycott_subscription/features/downloads/services/offline_download_service.dart';
import 'package:boycott_subscription/features/lyrics/repositories/lyrics_repository.dart';
import 'package:boycott_subscription/features/playback/bloc/player_bloc.dart';
import 'package:boycott_subscription/features/playback/bloc/player_event.dart';
import 'package:boycott_subscription/features/playback/models/playback_models.dart';
import 'package:boycott_subscription/features/playback/models/queue_item.dart';
import 'package:boycott_subscription/features/playback/repositories/playback_repository.dart';
import 'package:boycott_subscription/features/playback/services/audio_playback_driver.dart';
import 'package:boycott_subscription/features/playback/services/boycott_audio_handler.dart';
import 'package:boycott_subscription/features/playback/services/playback_source_resolver.dart';
import 'package:boycott_subscription/features/playback/services/playback_telemetry_service.dart';
import 'package:boycott_subscription/features/settings/cubit/settings_cubit.dart';
import 'package:boycott_subscription/core/network/auth_api_service.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:material_ui/material_ui.dart';

class _InMemoryPrefs implements PreferencesStorage {
  final Map<String, Object?> _data = <String, Object?>{};

  @override
  bool readBool(String key, {bool defaultValue = false}) =>
      _data[key] is bool ? _data[key] as bool : defaultValue;

  @override
  Future<void> writeBool(String key, bool value) async => _data[key] = value;

  @override
  int readInt(String key, {int defaultValue = 0}) =>
      _data[key] is int ? _data[key] as int : defaultValue;

  @override
  Future<void> writeInt(String key, int value) async => _data[key] = value;

  @override
  String? readString(String key) =>
      _data[key] is String ? _data[key] as String : null;

  @override
  Future<void> writeString(String key, String value) async =>
      _data[key] = value;

  @override
  Future<void> remove(String key) async => _data.remove(key);

  @override
  Future<void> clear() async => _data.clear();
}

class _InMemoryOfflineMediaStorage implements OfflineMediaStorage {
  final Map<String, Uint8List> _staged = <String, Uint8List>{};
  final Map<String, OfflineTrackRecord> _tracks =
      <String, OfflineTrackRecord>{};
  final Map<String, Uint8List> _audioBytes = <String, Uint8List>{};
  final Map<String, String> _lyrics = <String, String>{};
  int _stageCounter = 0;

  @override
  bool get isSupported => true;

  @override
  bool get hasNativeFilesystemGuarantees => true;

  @override
  Future<OfflineTrackRecord?> getTrack(String providerId) async =>
      _tracks[providerId];

  @override
  Future<bool> hasAudio(String providerId) async =>
      _tracks.containsKey(providerId) && _audioBytes.containsKey(providerId);

  @override
  Future<bool> hasTrackByTitle(String title) async =>
      (await resolveAudioLocationByTitle(title)) != null;

  @override
  Future<String?> resolveAudioLocation(String providerId) async =>
      _tracks[providerId]?.audioLocation;

  @override
  Future<String?> resolveAudioLocationByTitle(String title) async {
    final normalized = title.trim().toLowerCase();
    for (final track in _tracks.values) {
      if (track.title.trim().toLowerCase() == normalized) {
        return track.audioLocation;
      }
    }
    return null;
  }

  @override
  Future<String?> readLyrics(String providerId) async => _lyrics[providerId];

  @override
  Future<List<OfflineTrackRecord>> listTracks() async =>
      List<OfflineTrackRecord>.unmodifiable(_tracks.values);

  @override
  Future<OfflineStageHandle> beginStagedAudio(
    String providerId, {
    String extension = 'm4a',
  }) async {
    _stageCounter++;
    return OfflineStageHandle(
      providerId: providerId,
      stagingLocation: 'mem://staging/${providerId}_$_stageCounter.part',
      extension: extension,
    );
  }

  @override
  Future<void> writeStagedAudioBytes(
    OfflineStageHandle handle,
    Uint8List bytes,
  ) async {
    _staged[handle.stagingLocation] = Uint8List.fromList(bytes);
  }

  @override
  Future<OfflineTrackRecord> commitStagedAudio(
    OfflineStageHandle handle, {
    required OfflineTrackMetadata metadata,
    OfflineLyricsPayload? lyrics,
  }) async {
    final bytes = _staged.remove(handle.stagingLocation);
    if (bytes == null || bytes.isEmpty) {
      throw const StorageFailure(
        message: 'Staged offline audio missing.',
        code: 'OFFLINE_STAGE_MISSING',
      );
    }
    final pid = metadata.providerId;
    _audioBytes[pid] = bytes;
    String? lyricsLocation;
    OfflineLyricsFormat? lyricsFormat;
    if (lyrics != null && lyrics.content.trim().isNotEmpty) {
      _lyrics[pid] = lyrics.content;
      lyricsLocation = 'mem://lyrics/$pid.${lyrics.format.extension}';
      lyricsFormat = lyrics.format;
    }
    final record = OfflineTrackRecord(
      providerId: pid,
      title: metadata.title,
      audioLocation: Uri.dataFromBytes(bytes, mimeType: 'audio/mp4').toString(),
      lyricsLocation: lyricsLocation,
      lyricsFormat: lyricsFormat,
      quality: metadata.quality,
      fileSizeBytes: bytes.length,
      artist: metadata.artist,
      album: metadata.album,
      artworkUrl: metadata.artworkUrl,
      durationSeconds: metadata.durationSeconds,
      ownerUserId: metadata.ownerUserId,
      container: metadata.container,
      codec: metadata.codec,
      baseFilename: metadata.baseFilename ?? metadata.title,
      createdAt: metadata.createdAt ?? DateTime.now().toUtc(),
      updatedAt: metadata.updatedAt ?? DateTime.now().toUtc(),
      isPersistentFile: true,
    );
    _tracks[pid] = record;
    return record;
  }

  @override
  Future<void> abortStagedAudio(OfflineStageHandle handle) async {
    _staged.remove(handle.stagingLocation);
  }

  @override
  Future<void> saveLyricsSidecar(
    String providerId,
    OfflineLyricsPayload lyrics,
  ) async {
    _lyrics[providerId] = lyrics.content;
  }

  @override
  Future<OfflineTrackRecord> renameTrack(
    String providerId,
    String newTitle,
  ) async {
    final existing = _tracks[providerId]!;
    final updated = existing.copyWith(
      title: newTitle.trim(),
      baseFilename: newTitle.trim(),
      updatedAt: DateTime.now().toUtc(),
    );
    _tracks[providerId] = updated;
    return updated;
  }

  @override
  Future<void> deleteTrackMedia(String providerId) async {
    _tracks.remove(providerId);
    _audioBytes.remove(providerId);
    _lyrics.remove(providerId);
  }

  @override
  Future<int> computeTotalSizeBytes() async =>
      _audioBytes.values.fold<int>(0, (sum, b) => sum + b.length);

  @override
  Future<int> cleanupOrphanedStagingFiles() async {
    final count = _staged.length;
    _staged.clear();
    return count;
  }
}

class _FakeExporter implements PublicMediaExporter {
  DownloadDestination? nextPick;
  bool persistedAccessValid = true;
  AppFailure? exportError;
  int pickCalls = 0;
  int validateCalls = 0;
  final List<({OfflineTrackRecord record, DownloadDestination destination})>
  exportedCalls =
      <({OfflineTrackRecord record, DownloadDestination destination})>[];
  final Set<String> existingNames = <String>{};

  @override
  bool get isSupported => true;

  @override
  bool get supportsCustomDestinationPicker => true;

  @override
  String get targetRelativePath => kPublicMusicExportRelativePath;

  @override
  Future<DownloadDestination?> pickDownloadFolder() async {
    pickCalls++;
    return nextPick;
  }

  @override
  Future<bool> hasPersistedFolderAccess(String treeUri) async {
    validateCalls++;
    return persistedAccessValid;
  }

  @override
  Future<PublicMediaExportResult> exportTrackToDestination(
    OfflineTrackRecord record, {
    required DownloadDestination destination,
  }) async {
    exportedCalls.add((record: record, destination: destination));
    if (exportError != null) {
      throw exportError!;
    }
    final ext = record.container ?? 'm4a';
    final rawBase = DownloadFilenameSanitizer.sanitizeBaseName(
      record.title,
      fallback: record.providerId,
    );
    final uniqueBase = DownloadFilenameSanitizer.resolveUniqueBaseName(
      rawBase,
      existingNames,
      audioExtension: ext,
    );
    final audioName = '$uniqueBase.$ext';
    final hasLrc =
        record.lyricsFormat == OfflineLyricsFormat.lrc &&
        (record.lyricsLocation?.trim().isNotEmpty ?? false);
    final lyricsName = hasLrc ? '$uniqueBase.lrc' : null;
    existingNames.add(audioName);
    if (lyricsName != null) {
      existingNames.add(lyricsName);
    }
    return PublicMediaExportResult(
      providerId: record.providerId,
      audioFilename: audioName,
      audioRelativePath: destination.displayPath,
      audioUri: 'content://saf/audio/${record.providerId}',
      lyricsExported: hasLrc,
      lyricsFilename: lyricsName,
      lyricsRelativePath: hasLrc ? destination.displayPath : null,
      lyricsUri: hasLrc ? 'content://saf/lyrics/${record.providerId}' : null,
    );
  }

  @override
  Future<PublicMediaExportResult> exportTrack(OfflineTrackRecord record) =>
      exportTrackToDestination(
        record,
        destination: DownloadDestination.defaultDestination,
      );

  @override
  Future<PublicMediaExportResult> exportTrackToUserFolder(
    OfflineTrackRecord record,
  ) => exportTrackToDestination(
    record,
    destination:
        nextPick ??
        const DownloadDestination(
          type: DownloadDestinationType.customSaf,
          treeUri: 'content://saf/tree/user',
          displayPath: 'Music/Picked',
        ),
  );

  @override
  Future<PublicMediaExportResult> exportLyricsToUserFolder(
    OfflineTrackRecord record,
  ) async {
    return PublicMediaExportResult(
      providerId: record.providerId,
      audioFilename: '',
      audioRelativePath: 'Music/Picked',
      audioUri: '',
      lyricsExported: true,
      lyricsFilename:
          '${DownloadFilenameSanitizer.sanitizeBaseName(record.title)}.lrc',
      lyricsRelativePath: 'Music/Picked',
      lyricsUri: 'content://saf/lyrics/${record.providerId}',
    );
  }
}

class _StubAdapter implements HttpClientAdapter {
  _StubAdapter(this._handler);
  final Future<ResponseBody> Function(RequestOptions options) _handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) => _handler(options);

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonBody(Map<String, dynamic> data, {int statusCode = 200}) {
  return ResponseBody.fromString(
    jsonEncode(data),
    statusCode,
    headers: <String, List<String>>{
      Headers.contentTypeHeader: <String>['application/json'],
    },
  );
}

class _FakeDriver implements AudioPlaybackDriver {
  final _snap = StreamController<DriverPlaybackSnapshot>.broadcast();
  final _pos = StreamController<Duration>.broadcast();
  final _dur = StreamController<Duration?>.broadcast();
  final _buf = StreamController<Duration>.broadcast();
  final _vol = StreamController<double>.broadcast();
  final _err = StreamController<DriverPlaybackError>.broadcast();
  final List<Uri> loadedUris = <Uri>[];
  bool _playing = false;

  @override
  Stream<DriverPlaybackSnapshot> get playbackSnapshotStream => _snap.stream;
  @override
  Stream<Duration> get positionStream => _pos.stream;
  @override
  Stream<Duration?> get durationStream => _dur.stream;
  @override
  Stream<Duration> get bufferedPositionStream => _buf.stream;
  @override
  Stream<double> get volumeStream => _vol.stream;
  @override
  Stream<DriverPlaybackError> get errorStream => _err.stream;
  @override
  bool get playing => _playing;
  @override
  Duration get position => Duration.zero;
  @override
  Duration? get duration => const Duration(seconds: 180);

  @override
  Future<void> setAudioSource({
    required Uri uri,
    required MediaItem mediaItem,
    Duration initialPosition = Duration.zero,
    bool preload = true,
  }) async {
    loadedUris.add(uri);
    _snap.add(
      const DriverPlaybackSnapshot(
        playing: false,
        processingState: DriverProcessingState.ready,
      ),
    );
  }

  @override
  Future<void> play() async {
    _playing = true;
    _snap.add(
      const DriverPlaybackSnapshot(
        playing: true,
        processingState: DriverProcessingState.ready,
      ),
    );
  }

  @override
  Future<void> pause() async {
    _playing = false;
    _snap.add(
      const DriverPlaybackSnapshot(
        playing: false,
        processingState: DriverProcessingState.ready,
      ),
    );
  }

  @override
  Future<void> stop() async => pause();
  @override
  Future<void> seek(Duration position) async => _pos.add(position);
  @override
  Future<void> setVolume(double volume) async => _vol.add(volume);
  @override
  Future<void> setSkipSilence(bool enabled) async {}
  @override
  Future<void> setEqualizerPreset(String preset, {List<num>? bands}) async {}
  @override
  Future<void> dispose() async {
    await _snap.close();
    await _pos.close();
    await _dur.close();
    await _buf.close();
    await _vol.close();
    await _err.close();
  }
}

class _NoopPlaybackRepo implements PlaybackRepository {
  @override
  Future<PlaybackResolution> resolveStream(
    PlaybackResolveRequest request, {
    CancelToken? cancelToken,
  }) async => PlaybackResolution(
    provider: 'jiosaavn',
    providerId: request.providerId,
    streamUrl: '/api/playback/stream/${request.providerId}/',
    resolvedStreamUri: Uri.parse(
      'https://example.com/api/playback/stream/${request.providerId}/',
    ),
    selectedQuality: '160',
  );

  @override
  Uri resolveStreamUri(String streamUrlOrPath) =>
      Uri.parse('https://example.com').resolve(streamUrlOrPath);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAudioPlayer implements AudioPlayer {
  final _ps = StreamController<PlayerState>.broadcast();
  final _idx = StreamController<int?>.broadcast();
  final _pos = StreamController<Duration>.broadcast();
  final _dur = StreamController<Duration?>.broadcast();
  final _pl = StreamController<bool>.broadcast();

  @override
  Stream<PlayerState> get playerStateStream => _ps.stream;
  @override
  Stream<int?> get currentIndexStream => _idx.stream;
  @override
  Stream<Duration> get positionStream => _pos.stream;
  @override
  Stream<Duration?> get durationStream => _dur.stream;
  @override
  Stream<bool> get playingStream => _pl.stream;
  @override
  bool get playing => false;
  @override
  Future<void> seekToNext() async {}
  @override
  Future<void> dispose() async {
    await _ps.close();
    await _idx.close();
    await _pos.close();
    await _dur.close();
    await _pl.close();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubAccountRepo implements AccountRepository {
  @override
  Future<UserPreferences> getPreferences({CancelToken? cancelToken}) async =>
      const UserPreferences(
        theme: ThemePreference.dark,
        playbackQuality: PlaybackQuality.auto,
        settingsData: SettingsData(downloadQuality: PlaybackQuality.auto),
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubAuthApiService implements AuthApiService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('DownloadFilenameSanitizer', () {
    test('cleans reported Jailer2 title, escaped quotes, and stray spaces', () {
      expect(
        DownloadFilenameSanitizer.sanitizeBaseName(
          'Ala Bolelo (From "Jailer2 ")',
        ),
        equals('Ala Bolelo (From Jailer2)'),
      );
      expect(
        DownloadFilenameSanitizer.sanitizeBaseName(
          r'Ala Bolelo (From \"Jailer2 \")  ',
        ),
        equals('Ala Bolelo (From Jailer2)'),
      );
      expect(
        DownloadFilenameSanitizer.sanitizeBaseName(
          'Ala Bolelo (From &quot;Jailer2 &quot;)',
        ),
        equals('Ala Bolelo (From Jailer2)'),
      );
      expect(
        DownloadFilenameSanitizer.buildAudioFilename(
          'Ala Bolelo (From "Jailer2 ")',
          'm4a',
        ),
        equals('Ala Bolelo (From Jailer2).m4a'),
      );
      expect(
        DownloadFilenameSanitizer.buildLyricsFilename(
          'Ala Bolelo (From "Jailer2 ")',
        ),
        equals('Ala Bolelo (From Jailer2).lrc'),
      );
    });

    test(
      'replaces invalid chars, preserves readability, handles reserved & empty titles',
      () {
        expect(
          DownloadFilenameSanitizer.sanitizeBaseName('Song: One/Demo'),
          equals('Song_ One_Demo'),
        );
        expect(
          DownloadFilenameSanitizer.sanitizeBaseName(
            'Track*Name?With<Bad>|Chars\\Test',
          ),
          equals('Track_Name_With_Bad_Chars_Test'),
        );
        expect(
          DownloadFilenameSanitizer.sanitizeBaseName('   ""  '),
          equals('track'),
        );
        expect(
          DownloadFilenameSanitizer.sanitizeBaseName('', fallback: 'abc123'),
          equals('abc123'),
        );
        expect(
          DownloadFilenameSanitizer.sanitizeBaseName('CON'),
          equals('CON_track'),
        );
        expect(
          DownloadFilenameSanitizer.sanitizeBaseName('Title...   '),
          equals('Title'),
        );
      },
    );

    test(
      'resolves duplicate filename collisions keeping audio and LRC paired',
      () {
        final first = DownloadFilenameSanitizer.resolveUniqueBaseName(
          'Intro',
          const <String>[],
          audioExtension: 'm4a',
        );
        expect(first, equals('Intro'));

        final second = DownloadFilenameSanitizer.resolveUniqueBaseName(
          'Intro',
          const <String>['Intro.m4a', 'Intro.lrc'],
          audioExtension: 'm4a',
        );
        expect(second, equals('Intro (2)'));

        final third = DownloadFilenameSanitizer.resolveUniqueBaseName(
          'Intro',
          const <String>['Intro.m4a', 'Intro (2).lrc'],
          audioExtension: 'm4a',
        );
        expect(third, equals('Intro (3)'));
      },
    );
  });

  group('DownloadDestination & DownloadsCubit auto-save UX', () {
    late Directory tempDir;
    late Directory hiveDir;
    late NativeOfflineMediaStorage storage;
    late _InMemoryPrefs prefs;
    late _FakeExporter exporter;
    late ApiClient apiClient;
    late OfflineDownloadCoordinator coordinator;
    late _FakeDriver driver;
    late BoycottAudioHandler audioHandler;
    late PlayerBloc playerBloc;
    bool includeLyrics = true;

    setUp(() async {
      includeLyrics = true;
      tempDir = Directory.systemTemp.createTempSync('boycott_dl_ux_');
      hiveDir = Directory.systemTemp.createTempSync('boycott_dl_hive_');
      Hive.init(hiveDir.path);
      await Hive.openBox('favorite');
      await Hive.openBox('settings');
      storage = NativeOfflineMediaStorage(baseDirectoryPath: tempDir.path);
      prefs = _InMemoryPrefs();
      exporter = _FakeExporter();

      final adapter = _StubAdapter((options) async {
        final path = options.uri.path;
        if (path == '/api/downloads/resolve/') {
          final id = (options.data as Map)['provider_id'] as String;
          return _jsonBody(<String, dynamic>{
            'permitted': true,
            'selected_quality': '320',
            'recommended_quality': '320',
            'available_qualities': <String>['160', '320'],
            'container': 'm4a',
            'song': <String, dynamic>{
              'id': id,
              'provider_id': id,
              'title': id == 'dup2'
                  ? 'Ala Bolelo (From "Jailer2 ")'
                  : (id == 'nolrc'
                        ? 'No Lyrics Track'
                        : 'Ala Bolelo (From "Jailer2 ")'),
              'artists': <Map<String, dynamic>>[
                <String, dynamic>{'id': 'a1', 'name': 'Anirudh'},
              ],
            },
          });
        }
        if (path.startsWith('/api/downloads/direct/')) {
          return ResponseBody.fromBytes(idBytes(path), 200);
        }
        if (path.endsWith('/lyrics/download/')) {
          if (!includeLyrics || path.contains('/nolrc/')) {
            return _jsonBody(<String, dynamic>{
              'error': <String, dynamic>{
                'code': 'LYRICS_NOT_FOUND',
                'message': 'No lyrics',
              },
            }, statusCode: 404);
          }
          return ResponseBody.fromString(
            '[00:01.00]Ala Bolelo\n[00:05.00]Jailer2',
            200,
            headers: <String, List<String>>{
              Headers.contentTypeHeader: <String>['text/plain; charset=utf-8'],
              'content-disposition': <String>[
                'attachment; filename="Ala Bolelo.lrc"',
              ],
            },
          );
        }
        return _jsonBody(<String, dynamic>{}, statusCode: 404);
      });

      apiClient = ApiClient(
        config: AppConfig.validated(
          environmentRaw: 'development',
          apiBaseUrlRaw: 'https://example.com',
          enableHttpLogging: false,
        ),
        capabilities: PlatformCapabilities.forPlatform(
          AppTargetPlatform.android,
        ),
        accessTokenStore: InMemoryAccessTokenStore()
          ..writeAccessToken('jwt-test'),
        credentialStorage: InMemoryAuthCredentialStorage(),
        httpClientAdapter: adapter,
      );

      coordinator = OfflineDownloadCoordinator(
        downloadsRepository: BackendDownloadsRepository(apiClient: apiClient),
        lyricsRepository: BackendLyricsRepository(apiClient: apiClient),
        offlineStorage: storage,
        audioReadabilityVerifier: (_) async => true,
      );

      driver = _FakeDriver();
      audioHandler = BoycottAudioHandler(driver: driver);
      playerBloc = PlayerBloc(
        audioHandler: audioHandler,
        sourceResolver: PlaybackSourceResolver(
          offlineStorage: storage,
          playbackRepository: _NoopPlaybackRepo(),
        ),
        telemetryService: PlaybackTelemetryService(
          playbackRepository: _NoopPlaybackRepo(),
        ),
      );
    });

    tearDown(() async {
      await playerBloc.close();
      await audioHandler.dispose();
      apiClient.close();
      await Hive.close();
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
      if (hiveDir.existsSync()) {
        hiveDir.deleteSync(recursive: true);
      }
    });

    DownloadsCubit makeCubit() => DownloadsCubit(
      coordinator: coordinator,
      offlineStorage: storage,
      publicMediaExporter: exporter,
      preferencesStorage: prefs,
      playerBloc: playerBloc,
    );

    test(
      'defaults to Music/Boycott Sub, persists SAF folder across restart, and handles cancel',
      () async {
        final cubit1 = makeCubit();
        expect(cubit1.state.downloadDestination.isDefault, isTrue);
        expect(
          cubit1.state.downloadDestination.displayPath,
          equals('Music/Boycott Sub'),
        );

        // Cancel keeps default unchanged.
        exporter.nextPick = null;
        final cancelled = await cubit1.selectDownloadFolder();
        expect(cancelled, isNull);
        expect(cubit1.state.downloadDestination.isDefault, isTrue);

        // Pick valid custom folder -> persists across simulated restart.
        const picked = DownloadDestination(
          type: DownloadDestinationType.customSaf,
          treeUri:
              'content://com.android.externalstorage.documents/tree/primary%3AMusic%2FMy%20Songs',
          displayPath: 'Music/My Songs',
        );
        exporter.nextPick = picked;
        final selected = await cubit1.selectDownloadFolder();
        expect(selected, equals(picked));
        await cubit1.close();

        final cubit2 = makeCubit();
        expect(cubit2.state.downloadDestination.isCustomSaf, isTrue);
        expect(
          cubit2.state.downloadDestination.treeUri,
          equals(picked.treeUri),
        );
        expect(
          cubit2.state.downloadDestination.displayPath,
          equals('Music/My Songs'),
        );

        // Reset reverts back to default and persists.
        await cubit2.resetDownloadDestinationToDefault();
        await cubit2.close();

        final cubit3 = makeCubit();
        expect(cubit3.state.downloadDestination.isDefault, isTrue);
        await cubit3.close();
      },
    );

    test(
      'auto-saves audio + synced LRC to configured folder with no extra picker, handles audio-only, duplicates, collisions, and offline playback',
      () async {
        const customFolder = DownloadDestination(
          type: DownloadDestinationType.customSaf,
          treeUri: 'content://saf/tree/custom',
          displayPath: 'Music/Favorites',
        );
        await DownloadDestinationStore.save(prefs, customFolder);

        final cubit = makeCubit();
        const song1 = NormalizedSong(
          id: 'jiosaavn:song:j1',
          provider: 'jiosaavn',
          providerId: 'j1',
          title: 'Ala Bolelo (From "Jailer2 ")',
        );

        await cubit.enqueueDownload(song1, quality: PlaybackQuality.kbps320);
        await _waitFor(() => cubit.state.isTrackDownloaded('j1'));

        // Never opened picker when destination already configured.
        expect(exporter.pickCalls, equals(0));
        expect(exporter.exportedCalls, hasLength(1));
        expect(
          exporter.exportedCalls.first.destination.displayPath,
          equals('Music/Favorites'),
        );
        expect(
          cubit.state.lastExportMessage,
          equals(
            'Saved Ala Bolelo (From Jailer2).m4a and Ala Bolelo (From Jailer2).lrc to Music/Favorites',
          ),
        );
        // Original UI title was NOT mutated.
        final offline1 = cubit.state.findOfflineTrack('j1')!;
        expect(offline1.title, equals('Ala Bolelo (From "Jailer2 ")'));

        // Duplicate enqueue does NOT re-download or re-export.
        await cubit.enqueueDownload(song1, quality: PlaybackQuality.kbps320);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(exporter.exportedCalls, hasLength(1));

        // Second unrelated song with identical sanitized title gets paired " (2)".
        const songDup = NormalizedSong(
          id: 'jiosaavn:song:dup2',
          provider: 'jiosaavn',
          providerId: 'dup2',
          title: 'Ala Bolelo (From "Jailer2 ")',
        );
        await cubit.enqueueDownload(songDup, quality: PlaybackQuality.kbps320);
        await _waitFor(() => cubit.state.isTrackDownloaded('dup2'));
        expect(
          cubit.state.lastExportMessage,
          equals(
            'Saved Ala Bolelo (From Jailer2) (2).m4a and Ala Bolelo (From Jailer2) (2).lrc to Music/Favorites',
          ),
        );

        // Audio-only download when lyrics are unavailable -> no empty/fake LRC.
        includeLyrics = false;
        const songNoLrc = NormalizedSong(
          id: 'jiosaavn:song:nolrc',
          provider: 'jiosaavn',
          providerId: 'nolrc',
          title: 'No Lyrics Track',
        );
        await cubit.enqueueDownload(
          songNoLrc,
          quality: PlaybackQuality.kbps320,
        );
        await _waitFor(() => cubit.state.isTrackDownloaded('nolrc'));
        expect(
          cubit.state.lastExportMessage,
          equals('Saved No Lyrics Track.m4a to Music/Favorites'),
        );
        expect(cubit.state.findOfflineTrack('nolrc')!.lyricsLocation, isNull);

        // Offline playback works immediately after download.
        cubit.playTrack(offline1);
        await Future<void>.delayed(const Duration(milliseconds: 80));
        expect(driver.loadedUris, isNotEmpty);
        expect(driver.loadedUris.last.scheme, equals('file'));

        await cubit.close();
      },
    );

    test(
      'handles revoked folder access gracefully during validation and auto-save without losing offline copy',
      () async {
        const customFolder = DownloadDestination(
          type: DownloadDestinationType.customSaf,
          treeUri: 'content://saf/tree/revoked',
          displayPath: 'Music/Revoked',
        );
        await DownloadDestinationStore.save(prefs, customFolder);
        exporter.persistedAccessValid = false;

        final cubit = makeCubit();
        await cubit.validateDownloadDestination();
        expect(cubit.state.downloadDestination.isAccessValid, isFalse);
        expect(cubit.state.downloadDestination.statusMessage, isNotNull);

        exporter.exportError = const AuthorizationFailure(
          message: 'Folder access revoked.',
          code: 'DESTINATION_INACCESSIBLE',
          statusCode: 403,
        );
        const song = NormalizedSong(
          id: 'jiosaavn:song:rev1',
          provider: 'jiosaavn',
          providerId: 'rev1',
          title: 'Revoked Folder Track',
        );
        await cubit.enqueueDownload(song, quality: PlaybackQuality.kbps320);
        await _waitFor(() => cubit.state.isTrackDownloaded('rev1'));

        // Offline copy is STILL saved & playable!
        expect(cubit.state.isTrackDownloaded('rev1'), isTrue);
        expect(cubit.state.downloadDestination.isAccessValid, isFalse);
        expect(
          cubit.state.lastExportWarning,
          contains(
            'Saved in Offline Library, but could not write to Music/Revoked',
          ),
        );
        await cubit.close();
      },
    );

    testWidgets(
      'PlayerPage download completes with auto-save feedback without extra export step',
      (tester) async {
        final localStorage = _InMemoryOfflineMediaStorage();
        final localCoordinator = OfflineDownloadCoordinator(
          downloadsRepository: BackendDownloadsRepository(apiClient: apiClient),
          lyricsRepository: BackendLyricsRepository(apiClient: apiClient),
          offlineStorage: localStorage,
          audioReadabilityVerifier: (_) async => true,
        );
        final localDriver = _FakeDriver();
        final localAudioHandler = BoycottAudioHandler(driver: localDriver);
        final localPlayerBloc = PlayerBloc(
          audioHandler: localAudioHandler,
          sourceResolver: PlaybackSourceResolver(
            offlineStorage: localStorage,
            playbackRepository: _NoopPlaybackRepo(),
          ),
          telemetryService: PlaybackTelemetryService(
            playbackRepository: _NoopPlaybackRepo(),
          ),
        );
        final cubit = DownloadsCubit(
          coordinator: localCoordinator,
          offlineStorage: localStorage,
          publicMediaExporter: exporter,
          preferencesStorage: prefs,
          playerBloc: localPlayerBloc,
        );
        final fakePlayer = _FakeAudioPlayer();
        addTearDown(() async {
          await localPlayerBloc.close();
          await localAudioHandler.dispose();
        });

        const track = NormalizedSong(
          id: 'jiosaavn:song:p1',
          provider: 'jiosaavn',
          providerId: 'p1',
          title: 'Ala Bolelo (From "Jailer2 ")',
          artists: <SongArtistRef>[SongArtistRef(id: 'a1', name: 'Anirudh')],
        );
        final legacySongs = [CatalogItemHelpers.toLegacySong(track)];
        localPlayerBloc.add(
          SetQueueRequested(
            queue: <QueueItem>[QueueItem.fromNormalizedSong(track)],
            initialIndex: 0,
            autoPlay: false,
          ),
        );

        await tester.pumpWidget(
          MultiBlocProvider(
            providers: [
              BlocProvider<ActiveColor>(create: (_) => ActiveColor()),
              BlocProvider<Apptheam>(create: (_) => Apptheam()),
              BlocProvider<PlayIndex>(create: (_) => PlayIndex()),
              BlocProvider<Seeker>(create: (_) => Seeker()),
              BlocProvider<Lyrices>(create: (_) => Lyrices()),
              BlocProvider<SongDownloads>(
                create: (_) => SongDownloads(
                  SongPipelineService(offlineStorage: localStorage),
                ),
              ),
              BlocProvider<PlayerBloc>.value(value: localPlayerBloc),
              BlocProvider<DownloadsCubit>.value(value: cubit),
            ],
            child: MaterialApp(
              home: PlayerPage(songdata: legacySongs, player: fakePlayer),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pumpAndSettle();

        expect(localPlayerBloc.state.currentTrack, isNotNull);
        final dlBtn = find.byTooltip('Download Offline');
        expect(dlBtn, findsOneWidget);
        await tester.ensureVisible(dlBtn);
        await tester.tap(dlBtn);
        await tester.pumpAndSettle();
        final confirmBtn = find.widgetWithText(ElevatedButton, 'Download');
        await tester.tap(confirmBtn);
        await tester.pump();

        for (var i = 0; i < 60; i++) {
          await tester.pump(const Duration(milliseconds: 25));
          if (cubit.state.isTrackDownloaded('p1')) {
            break;
          }
        }
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(cubit.state.isTrackDownloaded('p1'), isTrue);
        expect(exporter.pickCalls, equals(0));
        expect(exporter.exportedCalls, hasLength(1));
        expect(
          find.text(
            'Saved Ala Bolelo (From Jailer2).m4a and Ala Bolelo (From Jailer2).lrc to Music/Boycott Sub',
          ),
          findsOneWidget,
        );

        await tester.pumpWidget(const SizedBox.shrink());
        await fakePlayer.dispose();
        await cubit.close();
      },
    );

    testWidgets(
      'SettingsPage displays Download Song Path, Change Folder, Use Default, and honest manual path notice',
      (tester) async {
        final authCubit = AuthCubit(authApiService: _StubAuthApiService());
        authCubit.emit(
          AuthAuthenticated(
            user: UserProfile(
              id: 1,
              email: 'u@example.com',
              displayName: 'User',
              dateJoined: DateTime.utc(2026, 1, 1),
            ),
          ),
        );
        final settingsCubit = SettingsCubit(
          accountRepository: _StubAccountRepo(),
        );
        await settingsCubit.loadPreferences();
        final cubit = makeCubit();
        addTearDown(() async {
          await settingsCubit.close();
          await authCubit.close();
          await cubit.close();
        });

        exporter.nextPick = const DownloadDestination(
          type: DownloadDestinationType.customSaf,
          treeUri: 'content://saf/tree/custom_ui',
          displayPath: 'Music/Custom UI',
        );

        await tester.pumpWidget(
          MultiBlocProvider(
            providers: [
              BlocProvider<ActiveColor>(create: (_) => ActiveColor()),
              BlocProvider<Apptheam>(create: (_) => Apptheam()),
              BlocProvider<SettingsCubit>.value(value: settingsCubit),
              BlocProvider<AuthCubit>.value(value: authCubit),
              BlocProvider<DownloadsCubit>.value(value: cubit),
            ],
            child: MaterialApp(
              home: SettingsPage(
                settingsCubit: settingsCubit,
                authCubit: authCubit,
                downloadsCubit: cubit,
                capabilities: PlatformCapabilities.forPlatform(
                  AppTargetPlatform.android,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('Download Song Path'),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(find.text('Music/Boycott Sub (default)'), findsOneWidget);

        await tester.tap(find.text('Change Folder'));
        await tester.pumpAndSettle();
        expect(find.text('Music/Custom UI'), findsOneWidget);
        expect(find.text('Use Default'), findsOneWidget);

        // Manual typed path never pretends authorization succeeded.
        await tester.tap(find.text('Enter Path'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), '/sdcard/MyMusic');
        await tester.tap(find.text('Check Access'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining(
            'cannot be authorized just by typing it on Android',
          ),
          findsOneWidget,
        );
        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Use Default'));
        await tester.pumpAndSettle();
        expect(find.text('Music/Boycott Sub (default)'), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );
  });

  group('AndroidPublicMediaExporter channel contract', () {
    const channel = MethodChannel('boycott_sub/public_media_export');

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test(
      'calls pickDownloadFolder, validateDownloadFolder, and exportTrackToConfiguredFolder cleanly',
      () async {
        final tempDir = Directory.systemTemp.createTempSync('boycott_chan_');
        final storage = NativeOfflineMediaStorage(
          baseDirectoryPath: tempDir.path,
        );
        final stage = await storage.beginStagedAudio('c1');
        await storage.writeStagedAudioBytes(
          stage,
          Uint8List.fromList(<int>[1, 2, 3, 4]),
        );
        final record = await storage.commitStagedAudio(
          stage,
          metadata: const OfflineTrackMetadata(
            providerId: 'c1',
            title: 'Ala Bolelo (From "Jailer2 ")',
            container: 'm4a',
          ),
          lyrics: const OfflineLyricsPayload(
            content: '[00:01.00]Line',
            format: OfflineLyricsFormat.lrc,
          ),
        );

        final calls = <MethodCall>[];
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              calls.add(call);
              if (call.method == 'pickDownloadFolder') {
                return <String, dynamic>{
                  'cancelled': false,
                  'treeUri': 'content://saf/tree/123',
                  'displayPath': 'Music/Jailer',
                  'hasPersistablePermission': true,
                };
              }
              if (call.method == 'validateDownloadFolder') {
                return <String, dynamic>{'valid': true};
              }
              if (call.method == 'exportTrackToConfiguredFolder') {
                final args = call.arguments as Map<dynamic, dynamic>;
                return <String, dynamic>{
                  'audioUri': 'content://saf/audio/123',
                  'audioFilename': args['audioFilename'],
                  'audioRelativePath': 'Music/Jailer',
                  'alreadyExported': false,
                  'lyricsExported': true,
                  'lyricsUri': 'content://saf/lyrics/123',
                  'lyricsFilename': args['lyricsFilename'],
                  'lyricsRelativePath': 'Music/Jailer',
                };
              }
              return null;
            });

        final exporter = AndroidPublicMediaExporter(
          offlineStorage: storage,
          capabilities: PlatformCapabilities.forPlatform(
            AppTargetPlatform.android,
          ),
        );
        final picked = await exporter.pickDownloadFolder();
        expect(picked?.displayPath, equals('Music/Jailer'));
        expect(
          await exporter.hasPersistedFolderAccess(picked!.treeUri!),
          isTrue,
        );

        final result = await exporter.exportTrackToDestination(
          record,
          destination: picked,
        );
        expect(result.audioFilename, equals('Ala Bolelo (From Jailer2).m4a'));
        expect(result.lyricsFilename, equals('Ala Bolelo (From Jailer2).lrc'));
        expect(
          calls.map((c) => c.method).toList(),
          equals(<String>[
            'pickDownloadFolder',
            'validateDownloadFolder',
            'exportTrackToConfiguredFolder',
          ]),
        );

        tempDir.deleteSync(recursive: true);
      },
    );
  });
}

List<int> idBytes(String path) => utf8.encode('audio:$path');

Future<void> _waitFor(bool Function() condition) async {
  for (var i = 0; i < 80; i++) {
    if (condition()) {
      return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 25));
  }
  fail('Timed out waiting for condition.');
}
