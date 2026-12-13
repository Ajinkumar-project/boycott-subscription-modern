import 'package:boycott_subscription/Lyrics/id&lrc_convertor.dart';
import 'package:boycott_subscription/features/lyrics/cubit/lyrics_state.dart';
import 'package:boycott_subscription/features/lyrics/models/lyrics_models.dart'
    as api_lyrics;

/// Pure-Dart LRC and plain lyrics parser producing [LyricLine] collections
/// compatible with both `LyricsCubit` and existing lyrics UI widgets.
abstract final class LrcParser {
  static final RegExp _tagPattern = RegExp(
    r'\[(\d{1,3}):(\d{2})(?:\.(\d{1,3}))?\]',
  );
  static final RegExp _metaPattern = RegExp(
    r'^\[(ar|ti|al|au|by|offset|length|re|ve):.*\]$',
    caseSensitive: false,
  );

  /// Parses raw `.lrc` or `.txt` content into structured [ParsedLyricsResult].
  static ParsedLyricsResult parseRaw(String raw) {
    final normalized = raw.replaceAll('\r\n', '\n').trim();
    if (normalized.isEmpty) {
      return const ParsedLyricsResult(
        isSynced: false,
        lines: <LyricLine>[],
        plainText: '',
      );
    }

    final timedLines = <LyricLine>[];
    final plainLines = <LyricLine>[];

    for (final rawLine in normalized.split('\n')) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      if (_metaPattern.hasMatch(line)) continue;

      final matches = _tagPattern.allMatches(line).toList(growable: false);
      if (matches.isNotEmpty) {
        final text = line.replaceAll(_tagPattern, '').trim();
        for (final match in matches) {
          final minutes = int.parse(match.group(1)!);
          final seconds = int.parse(match.group(2)!);
          final fraction = match.group(3);
          final milliseconds = _parseMilliseconds(fraction);
          timedLines.add(
            LyricLine(
              timestamp: Duration(
                minutes: minutes,
                seconds: seconds,
                milliseconds: milliseconds,
              ),
              text: text,
            ),
          );
        }
      } else {
        plainLines.add(LyricLine(timestamp: Duration.zero, text: line));
      }
    }

    if (timedLines.isNotEmpty) {
      timedLines.sort((a, b) => a.timestamp.compareTo(b.timestamp));
      return ParsedLyricsResult(
        isSynced: true,
        lines: List<LyricLine>.unmodifiable(timedLines),
        plainText: timedLines.map((e) => e.text).join('\n'),
      );
    }

    return ParsedLyricsResult(
      isSynced: false,
      lines: List<LyricLine>.unmodifiable(plainLines),
      plainText: plainLines.map((e) => e.text).join('\n'),
    );
  }

  /// Converts a backend [api_lyrics.TrackLyrics] response into [ParsedLyricsResult].
  static ParsedLyricsResult fromTrackLyrics(
    api_lyrics.TrackLyrics trackLyrics,
  ) {
    if (trackLyrics.instrumental) {
      return const ParsedLyricsResult(
        isSynced: false,
        isInstrumental: true,
        lines: <LyricLine>[],
        plainText: '',
      );
    }

    if (trackLyrics.lines.isNotEmpty) {
      final parsed = <LyricLine>[];
      var hasTiming = false;
      for (final item in trackLyrics.lines) {
        final ms = item.timeMs ?? _parseTimestampMs(item.timestamp);
        if (ms != null) {
          hasTiming = true;
        }
        parsed.add(
          LyricLine(
            timestamp: Duration(milliseconds: ms ?? 0),
            text: item.text,
          ),
        );
      }
      if (hasTiming || trackLyrics.synced) {
        parsed.sort((a, b) => a.timestamp.compareTo(b.timestamp));
      }
      return ParsedLyricsResult(
        isSynced: hasTiming || trackLyrics.synced,
        lines: List<LyricLine>.unmodifiable(parsed),
        plainText:
            trackLyrics.plainLyrics ?? parsed.map((e) => e.text).join('\n'),
      );
    }

    final syncedRaw = trackLyrics.syncedLyrics?.trim();
    if (syncedRaw != null && syncedRaw.isNotEmpty) {
      final parsed = parseRaw(syncedRaw);
      if (parsed.lines.isNotEmpty) {
        return parsed;
      }
    }

    final plainRaw = trackLyrics.plainLyrics?.trim();
    if (plainRaw != null && plainRaw.isNotEmpty) {
      return parseRaw(plainRaw);
    }

    return const ParsedLyricsResult(
      isSynced: false,
      lines: <LyricLine>[],
      plainText: '',
    );
  }

  /// Returns the zero-based active line index for [position] when [isSynced]
  /// is `true`, or `-1` when not synced or [lines] is empty.
  static int activeLineIndexForPosition(
    List<LyricLine> lines,
    Duration position, {
    required bool isSynced,
  }) {
    if (!isSynced || lines.isEmpty) {
      return -1;
    }
    if (position < lines.first.timestamp) {
      return 0;
    }
    var low = 0;
    var high = lines.length - 1;
    var best = 0;
    while (low <= high) {
      final mid = (low + high) >> 1;
      if (lines[mid].timestamp <= position) {
        best = mid;
        low = mid + 1;
      } else {
        high = mid - 1;
      }
    }
    return best;
  }

  static int _parseMilliseconds(String? fraction) {
    if (fraction == null || fraction.isEmpty) return 0;
    if (fraction.length == 1) return int.parse(fraction) * 100;
    if (fraction.length == 2) return int.parse(fraction) * 10;
    return int.parse(fraction.substring(0, 3));
  }

  static int? _parseTimestampMs(String? timestamp) {
    if (timestamp == null || timestamp.trim().isEmpty) {
      return null;
    }
    final match = _tagPattern.firstMatch(timestamp.trim());
    if (match == null) {
      return null;
    }
    final minutes = int.parse(match.group(1)!);
    final seconds = int.parse(match.group(2)!);
    final ms = _parseMilliseconds(match.group(3));
    return Duration(
      minutes: minutes,
      seconds: seconds,
      milliseconds: ms,
    ).inMilliseconds;
  }
}

/// Structured output returned by [LrcParser].
class ParsedLyricsResult {
  const ParsedLyricsResult({
    required this.isSynced,
    this.isInstrumental = false,
    required this.lines,
    required this.plainText,
  });

  final bool isSynced;
  final bool isInstrumental;
  final List<LyricLine> lines;
  final String plainText;

  LyricsStatus toStatus() {
    if (isInstrumental) return LyricsStatus.instrumental;
    if (lines.isEmpty) return LyricsStatus.unavailable;
    return isSynced ? LyricsStatus.synced : LyricsStatus.plain;
  }
}
