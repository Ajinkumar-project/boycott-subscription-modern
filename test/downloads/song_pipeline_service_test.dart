import 'dart:io';
import 'dart:typed_data';

import 'package:boycott_subscription/Downloads/song_pipeline_service.dart';
import 'package:flutter_taglib/flutter_taglib.dart' as taglib;
import 'package:flutter_test/flutter_test.dart';

Uint8List _minimalMp3Bytes() {
  // Two valid MPEG-1 Layer III frames (44.1 kHz, 128 kbps, no padding = 417 bytes each).
  const frameLength = 417;
  final bytes = Uint8List(frameLength * 2);
  for (var frame = 0; frame < 2; frame++) {
    final offset = frame * frameLength;
    bytes[offset] = 0xFF;
    bytes[offset + 1] = 0xFB;
    bytes[offset + 2] = 0x90;
    bytes[offset + 3] = 0x00;
  }
  return bytes;
}

void main() {
  group('SongPipelineService & native audio metadata tagging', () {
    test('parseYear extracts 4-digit year cleanly', () {
      expect(parseYear('2024'), 2024);
      expect(parseYear('2007-11-23'), 2007);
      expect(parseYear(''), isNull);
      expect(parseYear(null), isNull);
      expect(parseYear('invalid'), isNull);
    });

    test(
      'writes and reads back genuine audio metadata and cover art',
      () async {
        expect(taglib.TagLibFile.isSupported, isTrue);

        final tempDir = Directory.systemTemp.createTempSync(
          'boycott_tag_test_',
        );
        addTearDown(() {
          if (tempDir.existsSync()) {
            tempDir.deleteSync(recursive: true);
          }
        });

        final audioFile = File('${tempDir.path}/sample.mp3');
        await audioFile.writeAsBytes(_minimalMp3Bytes(), flush: true);

        final coverBytes = Uint8List.fromList(<int>[
          0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, //
          0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
          0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
          0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
          0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
          0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
          0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
          0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
          0x42, 0x60, 0x82,
        ]);

        final service = SongPipelineService();
        await service.tagfile(
          title: 'Halla Bol',
          artist: 'Pritam',
          album: 'Goal',
          albumartist: 'Pritam',
          filePath: audioFile.path,
          genre: 'Hindi',
          track: 3,
          totaltrack: 6,
          artworkBytes: Picture(mimeType: 'image/png', data: coverBytes),
          year: 2007,
        );

        final verified = taglib.TagLibFile.open(audioFile.path);
        expect(verified, isNotNull);
        try {
          expect(verified!.title, 'Halla Bol');
          expect(verified.artist, 'Pritam');
          expect(verified.album, 'Goal');
          expect(verified.genre, 'Hindi');
          expect(verified.track, 3);
          expect(verified.year, 2007);
          expect(
            verified.properties[taglib.TagProperties.albumArtist],
            contains('Pritam'),
          );
          expect(
            verified.properties[taglib.TagProperties.trackTotal],
            contains('6'),
          );
          expect(verified.hasCover, isTrue);
          expect(verified.coverData, equals(coverBytes));
        } finally {
          verified?.close();
        }
      },
    );
  });
}
