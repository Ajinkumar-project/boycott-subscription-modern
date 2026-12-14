import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/storage/offline_media_storage.dart';
import 'package:boycott_subscription/features/lyrics/cubit/lyrics_state.dart';
import 'package:boycott_subscription/features/lyrics/repositories/lyrics_repository.dart';
import 'package:boycott_subscription/features/lyrics/utils/lrc_parser.dart';
import 'package:dio/dio.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Manages track lyrics loading (local offline sidecar first, then Django
/// `/api/songs/<id>/lyrics/`) and position synchronization.
///
/// Never calls LRCLIB, JioSaavn, or Paxsenix directly.
class LyricsCubit extends Cubit<LyricsState> {
  LyricsCubit({
    required LyricsRepository lyricsRepository,
    required OfflineMediaStorage offlineStorage,
  }) : _lyricsRepository = lyricsRepository,
       _offlineStorage = offlineStorage,
       super(LyricsState.initial());

  final LyricsRepository _lyricsRepository;
  final OfflineMediaStorage _offlineStorage;

  CancelToken? _activeCancelToken;
  int _requestEpoch = 0;
  Duration _latestPosition = Duration.zero;

  /// Loads lyrics for [providerId], cancelling any outdated in-flight request.
  Future<void> loadLyricsForTrack(
    String providerId, {
    bool forceRefresh = false,
  }) async {
    final normalizedId = providerId.trim();
    if (normalizedId.isEmpty) {
      clear();
      return;
    }

    if (!forceRefresh &&
        state.providerId == normalizedId &&
        (state.status == LyricsStatus.loading ||
            state.status == LyricsStatus.synced ||
            state.status == LyricsStatus.plain ||
            state.status == LyricsStatus.instrumental)) {
      return;
    }

    _cancelInFlight();
    final epoch = ++_requestEpoch;
    final cancelToken = CancelToken();
    _activeCancelToken = cancelToken;

    _safeEmit(
      LyricsState(providerId: normalizedId, status: LyricsStatus.loading),
    );

    // 1. Offline sidecar first (zero network required).
    try {
      final localLyrics = await _offlineStorage.readLyrics(normalizedId);
      if (isClosed || epoch != _requestEpoch) return;
      if (localLyrics != null && localLyrics.trim().isNotEmpty) {
        final parsed = LrcParser.parseRaw(localLyrics);
        final status = parsed.toStatus();
        final activeIdx = LrcParser.activeLineIndexForPosition(
          parsed.lines,
          _latestPosition,
          isSynced: parsed.isSynced,
        );
        _safeEmit(
          LyricsState(
            providerId: normalizedId,
            status: status,
            lines: parsed.lines,
            rawText: parsed.plainText,
            source: 'offline',
            isFromOfflineSidecar: true,
            activeLineIndex: activeIdx,
          ),
        );
        return;
      }
    } catch (_) {
      // Fall back to backend API if local sidecar cannot be read.
    }

    // 2. Backend lyrics repository (`GET /api/songs/<id>/lyrics/`).
    try {
      final trackLyrics = await _lyricsRepository.getSongLyrics(
        normalizedId,
        cancelToken: cancelToken,
      );
      if (isClosed || epoch != _requestEpoch) return;

      final parsed = LrcParser.fromTrackLyrics(trackLyrics);
      final status = parsed.toStatus();
      final activeIdx = LrcParser.activeLineIndexForPosition(
        parsed.lines,
        _latestPosition,
        isSynced: parsed.isSynced,
      );

      _safeEmit(
        LyricsState(
          providerId: normalizedId,
          status: status,
          lines: parsed.lines,
          rawText: parsed.plainText,
          source: trackLyrics.source,
          isFromOfflineSidecar: false,
          activeLineIndex: activeIdx,
        ),
      );
    } on NotFoundFailure {
      if (isClosed || epoch != _requestEpoch) return;
      _safeEmit(
        LyricsState(providerId: normalizedId, status: LyricsStatus.unavailable),
      );
    } on DioException catch (dioError) {
      if (CancelToken.isCancel(dioError) ||
          isClosed ||
          epoch != _requestEpoch) {
        return;
      }
      if (await _hasOfflineAudioSafely(normalizedId)) {
        if (isClosed || epoch != _requestEpoch) return;
        _safeEmit(
          LyricsState(
            providerId: normalizedId,
            status: LyricsStatus.unavailable,
          ),
        );
        return;
      }
      _safeEmit(
        LyricsState(
          providerId: normalizedId,
          status: LyricsStatus.error,
          error: UnexpectedFailure(
            message: dioError.message ?? 'Unable to load lyrics.',
            cause: dioError,
          ),
        ),
      );
    } on AppFailure catch (failure) {
      if (isClosed || epoch != _requestEpoch) return;
      if (failure is NetworkFailure &&
          await _hasOfflineAudioSafely(normalizedId)) {
        if (isClosed || epoch != _requestEpoch) return;
        _safeEmit(
          LyricsState(
            providerId: normalizedId,
            status: LyricsStatus.unavailable,
          ),
        );
        return;
      }
      _safeEmit(
        LyricsState(
          providerId: normalizedId,
          status: LyricsStatus.error,
          error: failure,
        ),
      );
    } catch (error, stackTrace) {
      if (isClosed || epoch != _requestEpoch) return;
      _safeEmit(
        LyricsState(
          providerId: normalizedId,
          status: LyricsStatus.error,
          error: UnexpectedFailure(
            message: 'Unable to load lyrics.',
            cause: error,
            stackTrace: stackTrace,
          ),
        ),
      );
    }
  }

  /// Synchronizes the highlighted lyric line with [position] without emitting
  /// redundant identical states.
  void syncPosition(Duration position) {
    _latestPosition = position;
    if (isClosed || !state.isSynced || state.lines.isEmpty) {
      return;
    }
    final nextIndex = LrcParser.activeLineIndexForPosition(
      state.lines,
      position,
      isSynced: state.isSynced,
    );
    if (nextIndex != state.activeLineIndex) {
      _safeEmit(state.copyWith(activeLineIndex: nextIndex));
    }
  }

  /// Cancels any active request and resets to initial state.
  void clear() {
    _cancelInFlight();
    _requestEpoch++;
    _latestPosition = Duration.zero;
    _safeEmit(LyricsState.initial());
  }

  Future<bool> _hasOfflineAudioSafely(String providerId) async {
    try {
      return await _offlineStorage.hasAudio(providerId);
    } catch (_) {
      return false;
    }
  }

  void _cancelInFlight() {
    if (_activeCancelToken != null && !_activeCancelToken!.isCancelled) {
      _activeCancelToken!.cancel('Track changed');
    }
    _activeCancelToken = null;
  }

  void _safeEmit(LyricsState next) {
    if (!isClosed) {
      emit(next);
    }
  }

  @override
  Future<void> close() {
    _cancelInFlight();
    return super.close();
  }
}
