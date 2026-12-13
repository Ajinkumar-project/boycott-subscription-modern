import 'package:boycott_subscription/Lyrics/id&lrc_convertor.dart';
import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:flutter/foundation.dart';

/// Availability and synchronization state of track lyrics.
enum LyricsStatus {
  initial,
  loading,
  synced,
  plain,
  instrumental,
  unavailable,
  error,
}

/// Immutable state managed by `LyricsCubit`.
@immutable
class LyricsState {
  LyricsState({
    this.providerId,
    this.status = LyricsStatus.initial,
    List<LyricLine> lines = const <LyricLine>[],
    this.rawText,
    this.source,
    this.isFromOfflineSidecar = false,
    this.activeLineIndex = -1,
    this.error,
  }) : lines = List<LyricLine>.unmodifiable(lines);

  factory LyricsState.initial() => LyricsState();

  final String? providerId;
  final LyricsStatus status;
  final List<LyricLine> lines;
  final String? rawText;
  final String? source;
  final bool isFromOfflineSidecar;
  final int activeLineIndex;
  final AppFailure? error;

  bool get isSynced => status == LyricsStatus.synced;
  bool get hasLines => lines.isNotEmpty;

  /// Converts state into legacy UI-compatible `List<LyricLine>` placeholders
  /// without mutating existing `CenterLyricsView` or `Fulllyx` contracts.
  List<LyricLine> toDisplayLines() {
    if (lines.isNotEmpty) {
      return lines;
    }
    return switch (status) {
      LyricsStatus.loading => <LyricLine>[
        LyricLine(timestamp: Duration.zero, text: 'Loading Lyrics...'),
      ],
      LyricsStatus.instrumental => <LyricLine>[
        LyricLine(timestamp: Duration.zero, text: 'Instrumental'),
      ],
      LyricsStatus.unavailable || LyricsStatus.error => const <LyricLine>[],
      LyricsStatus.initial ||
      LyricsStatus.synced ||
      LyricsStatus.plain => const <LyricLine>[],
    };
  }

  LyricsState copyWith({
    String? providerId,
    bool clearProviderId = false,
    LyricsStatus? status,
    List<LyricLine>? lines,
    String? rawText,
    bool clearRawText = false,
    String? source,
    bool clearSource = false,
    bool? isFromOfflineSidecar,
    int? activeLineIndex,
    AppFailure? error,
    bool clearError = false,
  }) {
    return LyricsState(
      providerId: clearProviderId ? null : (providerId ?? this.providerId),
      status: status ?? this.status,
      lines: lines ?? this.lines,
      rawText: clearRawText ? null : (rawText ?? this.rawText),
      source: clearSource ? null : (source ?? this.source),
      isFromOfflineSidecar: isFromOfflineSidecar ?? this.isFromOfflineSidecar,
      activeLineIndex: activeLineIndex ?? this.activeLineIndex,
      error: clearError ? null : (error ?? this.error),
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is LyricsState &&
            other.providerId == providerId &&
            other.status == status &&
            _linesEqual(other.lines, lines) &&
            other.rawText == rawText &&
            other.source == source &&
            other.isFromOfflineSidecar == isFromOfflineSidecar &&
            other.activeLineIndex == activeLineIndex &&
            other.error == error);
  }

  @override
  int get hashCode => Object.hash(
    providerId,
    status,
    lines.length,
    rawText,
    source,
    isFromOfflineSidecar,
    activeLineIndex,
    error,
  );

  static bool _linesEqual(List<LyricLine> a, List<LyricLine> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].timestamp != b[i].timestamp || a[i].text != b[i].text) {
        return false;
      }
    }
    return true;
  }
}
