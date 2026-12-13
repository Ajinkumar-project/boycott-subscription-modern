import 'dart:async';

import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/storage/offline_media_storage.dart';
import 'package:boycott_subscription/features/lyrics/cubit/lyrics_cubit.dart';
import 'package:boycott_subscription/features/lyrics/cubit/lyrics_state.dart';
import 'package:boycott_subscription/features/lyrics/models/lyrics_models.dart';
import 'package:boycott_subscription/features/lyrics/repositories/lyrics_repository.dart';
import 'package:boycott_subscription/features/lyrics/utils/lrc_parser.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

class _InMemoryOfflineLyricsStorage implements OfflineMediaStorage {
  final Map<String, String> lyricsById = <String, String>{};

  @override
  bool get isSupported => true;

  @override
  bool get hasNativeFilesystemGuarantees => true;

  @override
  Future<String?> readLyrics(String providerId) async => lyricsById[providerId];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubLyricsRepository implements LyricsRepository {
  final List<(String id, CancelToken? token)> requested =
      <(String, CancelToken?)>[];
  Future<TrackLyrics> Function(String providerSongId, CancelToken? cancelToken)?
  onGet;

  @override
  Future<TrackLyrics> getSongLyrics(
    String providerSongId, {
    CancelToken? cancelToken,
  }) async {
    requested.add((providerSongId, cancelToken));
    if (onGet != null) {
      return onGet!(providerSongId, cancelToken);
    }
    return TrackLyrics(
      songId: providerSongId,
      synced: true,
      syncedLyrics: '[00:01.00]Default line',
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('LrcParser', () {
    test(
      'parses [mm:ss.xx], [mm:ss.xxx], multi-tags, and metadata headers',
      () {
        const raw = '''
[ti:Ocean Echoes]
[ar:Singer]
[00:12.500][00:02.10]Chorus line
[00:05.25]Verse one
''';
        final parsed = LrcParser.parseRaw(raw);

        expect(parsed.isSynced, isTrue);
        expect(parsed.toStatus(), LyricsStatus.synced);
        expect(parsed.lines, hasLength(3));
        expect(
          parsed.lines[0].timestamp,
          const Duration(seconds: 2, milliseconds: 100),
        );
        expect(parsed.lines[0].text, 'Chorus line');
        expect(
          parsed.lines[1].timestamp,
          const Duration(seconds: 5, milliseconds: 250),
        );
        expect(parsed.lines[1].text, 'Verse one');
        expect(
          parsed.lines[2].timestamp,
          const Duration(seconds: 12, milliseconds: 500),
        );
        expect(parsed.lines[2].text, 'Chorus line');
      },
    );

    test('falls back to plain lyrics when no LRC timestamps exist', () {
      const raw = 'First plain line\nSecond plain line';
      final parsed = LrcParser.parseRaw(raw);

      expect(parsed.isSynced, isFalse);
      expect(parsed.toStatus(), LyricsStatus.plain);
      expect(parsed.lines.map((e) => e.text).toList(), <String>[
        'First plain line',
        'Second plain line',
      ]);
    });

    test('computes active line index cleanly including final line', () {
      final lines = LrcParser.parseRaw(
        '[00:02.00]Line 0\n[00:05.00]Line 1\n[00:09.00]Line 2',
      ).lines;

      expect(
        LrcParser.activeLineIndexForPosition(
          lines,
          const Duration(seconds: 1),
          isSynced: true,
        ),
        0,
      );
      expect(
        LrcParser.activeLineIndexForPosition(
          lines,
          const Duration(seconds: 5),
          isSynced: true,
        ),
        1,
      );
      expect(
        LrcParser.activeLineIndexForPosition(
          lines,
          const Duration(seconds: 25),
          isSynced: true,
        ),
        2,
      );
      expect(
        LrcParser.activeLineIndexForPosition(
          lines,
          const Duration(seconds: 5),
          isSynced: false,
        ),
        -1,
      );
    });
  });

  group('LyricsCubit', () {
    late _InMemoryOfflineLyricsStorage offlineStorage;
    late _StubLyricsRepository lyricsRepo;
    late LyricsCubit cubit;

    setUp(() {
      offlineStorage = _InMemoryOfflineLyricsStorage();
      lyricsRepo = _StubLyricsRepository();
      cubit = LyricsCubit(
        lyricsRepository: lyricsRepo,
        offlineStorage: offlineStorage,
      );
    });

    tearDown(() async {
      await cubit.close();
    });

    test(
      'prefers local offline sidecar with zero backend network calls',
      () async {
        offlineStorage.lyricsById['song_local'] = '[00:01.00]Offline lyric';

        await cubit.loadLyricsForTrack('song_local');

        expect(lyricsRepo.requested, isEmpty);
        expect(cubit.state.status, LyricsStatus.synced);
        expect(cubit.state.isFromOfflineSidecar, isTrue);
        expect(cubit.state.source, 'offline');
        expect(cubit.state.lines.single.text, 'Offline lyric');
      },
    );

    test(
      'handles backend synced, plain, instrumental, and 404 unavailable states',
      () async {
        lyricsRepo.onGet = (id, _) async {
          switch (id) {
            case 'plain_id':
              return const TrackLyrics(
                songId: 'plain_id',
                synced: false,
                plainLyrics: 'Plain line A\nPlain line B',
                source: 'backend',
              );
            case 'inst_id':
              return const TrackLyrics(
                songId: 'inst_id',
                instrumental: true,
                source: 'backend',
              );
            case 'missing_id':
              throw const NotFoundFailure(
                message: 'Not found',
                statusCode: 404,
              );
            default:
              return const TrackLyrics(
                songId: 'synced_id',
                synced: true,
                source: 'lrclib_proxy',
                lines: <LyricsLine>[
                  LyricsLine(timeMs: 1000, text: 'Alpha'),
                  LyricsLine(timeMs: 4000, text: 'Beta'),
                ],
              );
          }
        };

        await cubit.loadLyricsForTrack('synced_id');
        expect(cubit.state.status, LyricsStatus.synced);
        expect(cubit.state.activeLineIndex, 0);
        cubit.syncPosition(const Duration(seconds: 5));
        expect(cubit.state.activeLineIndex, 1);

        await cubit.loadLyricsForTrack('plain_id');
        expect(cubit.state.status, LyricsStatus.plain);
        expect(cubit.state.lines, hasLength(2));

        await cubit.loadLyricsForTrack('inst_id');
        expect(cubit.state.status, LyricsStatus.instrumental);
        expect(cubit.state.toDisplayLines().single.text, 'Instrumental');

        await cubit.loadLyricsForTrack('missing_id');
        expect(cubit.state.status, LyricsStatus.unavailable);
        expect(cubit.state.lines, isEmpty);
      },
    );

    test(
      'cancels outdated requests on rapid track changes and prevents stale overwrite',
      () async {
        final slowCompleter = Completer<TrackLyrics>();
        final fastCompleter = Completer<TrackLyrics>();
        CancelToken? firstToken;

        lyricsRepo.onGet = (id, token) {
          if (id == 'track_a') {
            firstToken = token;
            return slowCompleter.future;
          }
          return fastCompleter.future;
        };

        final futureA = cubit.loadLyricsForTrack('track_a');
        await Future<void>.delayed(Duration.zero);
        final futureB = cubit.loadLyricsForTrack('track_b');

        expect(firstToken?.isCancelled, isTrue);

        fastCompleter.complete(
          const TrackLyrics(
            songId: 'track_b',
            synced: true,
            syncedLyrics: '[00:01.00]Track B lyrics',
          ),
        );
        await futureB;

        // Complete slow A after B -> must be ignored.
        slowCompleter.complete(
          const TrackLyrics(
            songId: 'track_a',
            synced: true,
            syncedLyrics: '[00:01.00]Stale Track A lyrics',
          ),
        );
        await futureA;

        expect(cubit.state.providerId, 'track_b');
        expect(cubit.state.lines.single.text, 'Track B lyrics');
      },
    );
  });
}
