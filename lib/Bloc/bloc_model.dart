import 'dart:async';

import 'package:boycott_subscription/Downloads/download_lookup.dart';
import 'package:boycott_subscription/Downloads/song_pipeline_service.dart';
import 'package:boycott_subscription/Lyrics/id&lrc_convertor.dart';
import 'package:boycott_subscription/Lyrics/lyric_provider.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/core/storage/offline_media_storage.dart';
import 'package:boycott_subscription/features/account/models/user_preferences.dart';
import 'package:boycott_subscription/features/downloads/services/offline_download_service.dart';
import 'package:boycott_subscription/features/lyrics/cubit/lyrics_state.dart';
import 'package:dio/dio.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:hive/hive.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';

class PlayIndex extends Cubit<int> {
  StreamSubscription<int?>? _sub;
  AudioPlayer? _boundPlayer;

  PlayIndex() : super(-1);
  void playindex(int playIndex) {
    if (!isClosed && state != playIndex) {
      emit(playIndex);
    }
  }

  void current(AudioPlayer player) {
    if (identical(_boundPlayer, player) && _sub != null) {
      return;
    }
    _sub?.cancel();
    _boundPlayer = player;
    _sub = player.currentIndexStream.listen((p) {
      if (!isClosed && p != null) {
        emit(p);
      }
    });
  }

  @override
  Future<void> close() async {
    await _sub?.cancel();
    _sub = null;
    _boundPlayer = null;
    return super.close();
  }
}

class Isplaying extends Cubit<bool> {
  Isplaying() : super(false);
  void isplaying(bool status) {
    if (!isClosed && state != status) {
      emit(status);
    }
  }
}

class Continueplaying extends Cubit<bool> {
  Continueplaying() : super(false);
  void continueplayingStatus(bool status) {
    if (!isClosed && state != status) {
      emit(status);
    }
  }
}

class Seeker extends Cubit<bool> {
  Seeker() : super(false);
  void isfav(String songid) {
    if (!Hive.isBoxOpen('favorite')) return;
    final box = Hive.box("favorite");
    bool stst = box.containsKey(songid);
    if (!isClosed && state != stst) {
      emit(stst);
    }
  }
}

class Position extends Cubit<Duration> {
  StreamSubscription<Duration>? _sub;
  AudioPlayer? _boundPlayer;

  Position() : super(Duration.zero);

  void syncValue(Duration value) {
    if (!isClosed && state != value) {
      emit(value);
    }
  }

  void position(AudioPlayer player) {
    if (identical(_boundPlayer, player) && _sub != null) {
      return;
    }
    _sub?.cancel();
    _boundPlayer = player;
    _sub = player.positionStream.listen((p) {
      if (!isClosed) {
        emit(p);
      }
    });
  }

  @override
  Future<void> close() async {
    await _sub?.cancel();
    _sub = null;
    _boundPlayer = null;
    return super.close();
  }
}

class SongDuration extends Cubit<Duration> {
  StreamSubscription<Duration?>? _sub;
  AudioPlayer? _boundPlayer;

  SongDuration() : super(Duration.zero);

  void syncValue(Duration value) {
    if (!isClosed && state != value) {
      emit(value);
    }
  }

  void duration(AudioPlayer player) {
    if (identical(_boundPlayer, player) && _sub != null) {
      return;
    }
    _sub?.cancel();
    _boundPlayer = player;
    _sub = player.durationStream.listen((d) {
      if (!isClosed) {
        emit(d ?? Duration.zero);
      }
    });
  }

  @override
  Future<void> close() async {
    await _sub?.cancel();
    _sub = null;
    _boundPlayer = null;
    return super.close();
  }
}

class Lyrices extends Cubit<List<LyricLine>> {
  Lyrices()
    : super([
        LyricLine(
          timestamp: Duration(minutes: 0, seconds: 2, milliseconds: 0),
          text: "Loading Lyrics...",
        ),
      ]);

  void syncFromState(LyricsState lyricsState) {
    if (!isClosed) {
      emit(lyricsState.toDisplayLines());
    }
  }

  void setLyrics(String title, String album, music) async {
    final lyx = await fetchLyricsFromQuery(title);
    final lyx1 = await fetchLyricLinesFromTitleArtist2(title, music);
    if (!isClosed) {
      emit(lyx1 ?? lyx);
    }
  }

  void empty() {
    if (!isClosed) {
      emit([
        LyricLine(
          timestamp: Duration(minutes: 0, seconds: 2, milliseconds: 0),
          text: "Loading Lyrics...",
        ),
      ]);
    }
  }
}

enum DownloadState { notDownloaded, downloading, downloaded, failed }

class SongDownloadStatus {
  final DownloadState status;
  final double? progress;
  final String? errorMessage;
  final String? activeProviderId;

  const SongDownloadStatus({
    required this.status,
    this.progress,
    this.errorMessage,
    this.activeProviderId,
  });

  factory SongDownloadStatus.initial() {
    return const SongDownloadStatus(status: DownloadState.notDownloaded);
  }
}

class SongDownloads extends Cubit<SongDownloadStatus> {
  final SongPipelineService service;
  final OfflineMediaStorage? offlineStorage;
  final OfflineDownloadCoordinator? downloadCoordinator;

  CancelToken? _activeCancelToken;
  final Set<String> _inFlightKeys = <String>{};

  SongDownloads(this.service, {this.offlineStorage, this.downloadCoordinator})
    : super(SongDownloadStatus.initial());

  OfflineMediaStorage get _storage => offlineStorage ?? service.offlineStorage;

  /// Checks if song already exists in app-managed [OfflineMediaStorage] or
  /// non-destructive legacy storage.
  Future<void> checkIfDownloaded(String title, {String? providerId}) async {
    if (state.status == DownloadState.downloading) {
      return;
    }
    final exists = await isTrackDownloadedLocally(
      title,
      providerId: providerId,
      storage: _storage,
    );
    if (isClosed || exists == null) {
      return;
    }
    final nextStatus = exists
        ? DownloadState.downloaded
        : DownloadState.notDownloaded;
    if (state.status != nextStatus) {
      emit(SongDownloadStatus(status: nextStatus));
    }
  }

  /// Cancels any active in-flight download and cleans up staged `.part` data.
  void cancelActiveDownload() {
    _activeCancelToken?.cancel('Cancelled by user.');
    _activeCancelToken = null;
  }

  /// Downloads backend-managed track + optional lyrics sidecar via
  /// [OfflineDownloadCoordinator].
  Future<void> downloadBackendTrack({
    required String providerId,
    PlaybackQuality? quality,
    NormalizedSong? fallbackSong,
  }) async {
    final coordinator = downloadCoordinator;
    if (coordinator == null) {
      throw StateError(
        'OfflineDownloadCoordinator is not configured for SongDownloads.',
      );
    }
    if (_inFlightKeys.contains(providerId)) {
      return;
    }
    _inFlightKeys.add(providerId);
    final cancelToken = CancelToken();
    _activeCancelToken = cancelToken;

    try {
      emit(
        SongDownloadStatus(
          status: DownloadState.downloading,
          progress: 0,
          activeProviderId: providerId,
        ),
      );
      await coordinator.downloadTrack(
        providerId: providerId,
        quality: quality,
        fallbackSong: fallbackSong,
        cancelToken: cancelToken,
        onProgress: (progress) {
          if (!isClosed) {
            emit(
              SongDownloadStatus(
                status: DownloadState.downloading,
                progress: progress,
                activeProviderId: providerId,
              ),
            );
          }
        },
      );
      if (!isClosed) {
        emit(
          SongDownloadStatus(
            status: DownloadState.downloaded,
            progress: 1,
            activeProviderId: providerId,
          ),
        );
      }
    } catch (error) {
      if (!isClosed) {
        final nextStatus = cancelToken.isCancelled
            ? DownloadState.notDownloaded
            : DownloadState.failed;
        emit(
          SongDownloadStatus(
            status: nextStatus,
            errorMessage: cancelToken.isCancelled ? null : error.toString(),
            activeProviderId: providerId,
          ),
        );
      }
    } finally {
      _inFlightKeys.remove(providerId);
      if (identical(_activeCancelToken, cancelToken)) {
        _activeCancelToken = null;
      }
    }
  }

  /// Download audio + metadata + lyrics
  Future<void> downloadSong(
    String decryptedMediaUrl, {
    required String audioUrl,
    required String title,
    required String primaryArtist,
    required String album,
    required String featuredArtist,
    required String language,
    required String year,
    required String imageUrl,
    String? providerId,
  }) async {
    final trackKey = (providerId != null && providerId.trim().isNotEmpty)
        ? providerId.trim()
        : OfflinePathSanitizer.safeTrackId(title);

    if (_inFlightKeys.contains(trackKey)) {
      return;
    }

    final alreadyDownloaded = await isTrackDownloadedLocally(
      title,
      providerId: providerId,
      storage: _storage,
    );
    if (alreadyDownloaded == true) {
      if (!isClosed && state.status != DownloadState.downloaded) {
        emit(
          SongDownloadStatus(
            status: DownloadState.downloaded,
            progress: 1,
            activeProviderId: trackKey,
          ),
        );
      }
      return;
    }

    _inFlightKeys.add(trackKey);
    final cancelToken = CancelToken();
    _activeCancelToken = cancelToken;

    try {
      emit(
        SongDownloadStatus(
          status: DownloadState.downloading,
          progress: 0,
          activeProviderId: trackKey,
        ),
      );

      // 1️⃣ Audio + metadata
      await service.processSong(
        audioUrl: audioUrl,
        filename: title,
        title: title,
        artist: primaryArtist,
        album: album,
        albumArtist: featuredArtist,
        genre: language,
        year: parseYear(year),
        artworkUrl: imageUrl,
        providerId: trackKey,
        cancelToken: cancelToken,
        onReceiveProgress: (received, total) {
          if (!isClosed && total > 0) {
            emit(
              SongDownloadStatus(
                status: DownloadState.downloading,
                progress: received / total,
                activeProviderId: trackKey,
              ),
            );
          }
        },
      );

      // 2️⃣ Lyrics (missing lyrics never fail audio download)
      try {
        Future<dynamic> fetchlrc() async {
          final lrc = await fetchLyricLinesFromTitleArtist3(
            title,
            primaryArtist.length >= 15 ? language : primaryArtist,
          );
          if (lrc.toString() == "null") {
            final lyx = await fetchLyricsFromQuery1(title);
            return lyx;
          }
          return lrc;
        }

        final lrc = await fetchlrc();
        if (lrc is String && lrc.trim().isNotEmpty) {
          await service.writeLrcToTemp(
            title: title,
            lrcContent: lrc,
            providerId: trackKey,
          );
        }
      } catch (_) {
        // Gracefully skip lyrics when unavailable.
      }

      if (!isClosed) {
        emit(
          SongDownloadStatus(
            status: DownloadState.downloaded,
            progress: 1,
            activeProviderId: trackKey,
          ),
        );
      }
    } catch (e) {
      if (!isClosed) {
        emit(
          SongDownloadStatus(
            status: cancelToken.isCancelled
                ? DownloadState.notDownloaded
                : DownloadState.failed,
            errorMessage: cancelToken.isCancelled ? null : e.toString(),
            activeProviderId: trackKey,
          ),
        );
      }
    } finally {
      _inFlightKeys.remove(trackKey);
      if (identical(_activeCancelToken, cancelToken)) {
        _activeCancelToken = null;
      }
    }
  }

  @override
  Future<void> close() {
    cancelActiveDownload();
    return super.close();
  }
}

class Apptheam extends Cubit<bool> {
  final Box box = Hive.box('settings');

  Apptheam() : super(Hive.box('settings').get('darkMode', defaultValue: false));

  void darkmode(bool value) {
    box.put('darkMode', value);
    emit(value);
  }
}

class ActiveColor extends Cubit<int> {
  final Box box = Hive.box('settings');
  ActiveColor()
    : super(
        Hive.box(
          'settings',
        ).get('color1', defaultValue: Colors.pinkAccent.toARGB32()),
      );
  void activeColor(int color) {
    box.put('color1', color);
    emit(color);
  }
}
