import 'dart:async';
import 'dart:convert';

import 'package:boycott_subscription/Bloc/bloc_model.dart';
import 'package:boycott_subscription/core/constants/api_constants.dart';
import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/errors/app_failure_mapper.dart';
import 'package:boycott_subscription/core/platform/platform_capabilities.dart';
import 'package:boycott_subscription/core/storage/preferences_storage.dart';
import 'package:boycott_subscription/features/account/models/user_preferences.dart';
import 'package:boycott_subscription/features/account/repositories/account_repository.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_cubit.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_state.dart';
import 'package:boycott_subscription/features/auth/models/auth_operation.dart';
import 'package:boycott_subscription/features/history/cubit/history_cubit.dart';
import 'package:boycott_subscription/features/home/cubit/home_cubit.dart';
import 'package:boycott_subscription/features/home/cubit/home_state.dart';
import 'package:boycott_subscription/features/playback/bloc/player_bloc.dart';
import 'package:boycott_subscription/features/playback/bloc/player_event.dart';
import 'package:boycott_subscription/features/playback/services/playback_telemetry_service.dart';
import 'package:boycott_subscription/features/search/cubit/search_cubit.dart';
import 'package:boycott_subscription/features/settings/cubit/settings_state.dart';
import 'package:boycott_subscription/features/settings/models/accent_color_mapper.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Centralized Cubit orchestrating settings, preferences synchronization,
/// local Hive caching, appearance bridging, and support reporting.
class SettingsCubit extends Cubit<SettingsState> {
  SettingsCubit({
    required AccountRepository accountRepository,
    PreferencesStorage? preferencesStorage,
    AuthCubit? authCubit,
    Apptheam? apptheam,
    ActiveColor? activeColor,
    PlayerBloc? playerBloc,
    PlaybackTelemetryService? telemetryService,
    HistoryCubit? historyCubit,
    HomeCubit? homeCubit,
    SearchCubit? searchCubit,
    PlatformCapabilities? capabilities,
  }) : _accountRepository = accountRepository,
       _preferencesStorage = preferencesStorage,
       _authCubit = authCubit,
       _apptheam = apptheam,
       _activeColor = activeColor,
       _playerBloc = playerBloc,
       _telemetryService = telemetryService,
       _historyCubit = historyCubit,
       _homeCubit = homeCubit,
       _searchCubit = searchCubit,
       _capabilities = capabilities ?? PlatformCapabilities.current(),
       super(const SettingsState()) {
    _hydrateFromLocalStorage();
    _listenToAuthChanges();
  }

  final AccountRepository _accountRepository;
  final PreferencesStorage? _preferencesStorage;
  final AuthCubit? _authCubit;
  final Apptheam? _apptheam;
  final ActiveColor? _activeColor;
  final PlayerBloc? _playerBloc;
  final PlaybackTelemetryService? _telemetryService;
  final HistoryCubit? _historyCubit;
  final HomeCubit? _homeCubit;
  final SearchCubit? _searchCubit;
  final PlatformCapabilities _capabilities;

  StreamSubscription<AuthState>? _authSubscription;
  CancelToken? _loadCancelToken;
  CancelToken? _saveCancelToken;
  CancelToken? _resetCancelToken;
  CancelToken? _supportCancelToken;

  Future<void>? _inFlightLoad;

  double? _lastSyncedDefaultVolume;
  PlaybackQuality? _lastSyncedQuality;
  bool? _lastSyncedPreload;
  bool? _lastSyncedSkipSilence;
  String? _lastSyncedEqPreset;
  List<num>? _lastSyncedEqBands;
  bool? _lastSyncedExplicitEnabled;
  String? _lastSyncedPrimaryLanguage;

  void _hydrateFromLocalStorage() {
    final storage = _preferencesStorage;
    if (storage == null) return;

    final isDark = storage.readBool('darkMode', defaultValue: false);
    final colorArgb = storage.readInt('color1', defaultValue: 0);
    final cachedQualityStr = storage.readString('playback_quality');
    final cachedDownloadQualityStr = storage.readString('download_quality');
    final cachedThemeStr = storage.readString('backend_theme');
    final cachedDefaultVolume = _readDoubleString(storage, 'default_volume');
    final cachedPreload = _readBoolString(storage, 'preload_next_track');
    final cachedSkipSilence = _readBoolString(storage, 'skip_silence');
    final cachedEqPreset = storage.readString('eq_preset');
    final cachedEqBands = _readNumListString(storage, 'eq_bands');
    final cachedPrivateMode = _readBoolString(
      storage,
      'private_listening_mode',
    );
    final cachedRecordHistory = _readBoolString(
      storage,
      'record_listening_history',
    );
    final cachedPersonalize = _readBoolString(
      storage,
      'personalize_recommendations',
    );
    final cachedShowLyrics = _readBoolString(storage, 'show_lyrics');
    final cachedShowVisualizers = _readBoolString(storage, 'show_visualizers');
    final cachedLayoutDensity = storage.readString('layout_density');
    final cachedExplicit = _readBoolString(storage, 'explicit_content_enabled');
    final cachedLanguages = _readStringList(storage, 'preferred_languages');

    final hasCachedData =
        cachedThemeStr != null ||
        isDark ||
        colorArgb != 0 ||
        cachedQualityStr != null ||
        cachedDownloadQualityStr != null ||
        cachedDefaultVolume != null ||
        cachedPreload != null ||
        cachedSkipSilence != null ||
        cachedEqPreset != null ||
        cachedEqBands != null ||
        cachedPrivateMode != null ||
        cachedRecordHistory != null ||
        cachedPersonalize != null ||
        cachedShowLyrics != null ||
        cachedShowVisualizers != null ||
        cachedLayoutDensity != null ||
        cachedExplicit != null ||
        cachedLanguages != null;

    if (!hasCachedData) {
      return;
    }

    final accentName = colorArgb != 0
        ? AccentColorMapper.fromArgb(colorArgb)
        : 'pink';

    final initialPreferences = UserPreferences(
      theme:
          ThemePreference.tryFromWire(cachedThemeStr) ??
          (isDark ? ThemePreference.dark : ThemePreference.light),
      playbackQuality: PlaybackQuality.tryFromWire(cachedQualityStr),
      preferredLanguages: cachedLanguages ?? const <String>[],
      explicitContentEnabled: cachedExplicit,
      settingsData: SettingsData(
        accentColor: accentName,
        layoutDensity: cachedLayoutDensity,
        downloadQuality: PlaybackQuality.tryFromWire(cachedDownloadQualityStr),
        defaultVolume: cachedDefaultVolume,
        preloadNextTrack: cachedPreload,
        skipSilence: cachedSkipSilence,
        eqPreset: cachedEqPreset,
        eqBands: cachedEqBands,
        privateListeningMode: cachedPrivateMode,
        recordListeningHistory: cachedRecordHistory,
        personalizeRecommendations: cachedPersonalize,
        showLyrics: cachedShowLyrics,
        showVisualizers: cachedShowVisualizers,
      ),
    );

    emit(
      state.copyWith(
        preferences: initialPreferences,
        status: SettingsStatus.initial,
      ),
    );
    _syncAppearanceCubits(initialPreferences);
    _syncRuntimePreferences(initialPreferences);
  }

  void _listenToAuthChanges() {
    final cubit = _authCubit;
    if (cubit == null) return;

    _authSubscription = cubit.stream.listen((authState) {
      if (authState is AuthUnauthenticated) {
        // Clear user-specific preferences state on logout or account deletion
        _resetToDefaultsLocal();
      } else if (authState is AuthAuthenticated) {
        // Automatically load preferences for newly authenticated user
        loadPreferences(force: true);
      }
    });
  }

  /// Loads authenticated preferences (`GET /api/auth/preferences/`).
  Future<void> loadPreferences({bool force = false}) {
    if (!force && state.status == SettingsStatus.loaded) {
      return Future<void>.value();
    }
    final existing = _inFlightLoad;
    if (existing != null) {
      return existing;
    }

    late final Future<void> future;
    future = () async {
      _loadCancelToken?.cancel('Superseded by new load preferences');
      final cancelToken = CancelToken();
      _loadCancelToken = cancelToken;

      if (state.status != SettingsStatus.loaded) {
        emit(
          state.copyWith(status: SettingsStatus.loading, clearFailure: true),
        );
      }

      try {
        final prefs = await _accountRepository.getPreferences(
          cancelToken: cancelToken,
        );
        if (isClosed || cancelToken.isCancelled) return;

        _persistToLocalStorage(prefs);
        _syncAppearanceCubits(prefs);
        _syncRuntimePreferences(prefs, propagateHomeLanguage: true);

        emit(
          state.copyWith(
            status: SettingsStatus.loaded,
            preferences: prefs,
            isOfflineSynced: true,
            clearFailure: true,
          ),
        );
      } catch (error, stackTrace) {
        if (isClosed || cancelToken.isCancelled) return;

        final failure = AppFailureMapper.mapError(error, stackTrace);
        if (failure.code == 'REQUEST_CANCELLED') return;

        // If we already have local preferences, keep them loaded but mark un-synced
        if (state.preferences.settingsData != null ||
            state.preferences.theme != null) {
          emit(
            state.copyWith(
              status: SettingsStatus.loaded,
              isOfflineSynced: false,
              failure: failure,
            ),
          );
        } else {
          emit(
            state.copyWith(status: SettingsStatus.failure, failure: failure),
          );
        }
      } finally {
        if (identical(_loadCancelToken, cancelToken)) {
          _loadCancelToken = null;
        }
        if (identical(_inFlightLoad, future)) {
          _inFlightLoad = null;
        }
      }
    }();

    _inFlightLoad = future;
    return future;
  }

  /// Optimistically updates preferences (`PATCH /api/auth/preferences/`).
  ///
  /// Rolls back to previous preferences if backend update fails.
  Future<void> updatePreferences(UpdatePreferencesRequest request) async {
    final previousPreferences = state.preferences;
    final merged = _mergePreferences(previousPreferences, request);

    // Optimistic emission
    emit(
      state.copyWith(preferences: merged, isSaving: true, clearFailure: true),
    );

    _persistToLocalStorage(merged);
    _syncAppearanceCubits(merged);
    _syncRuntimePreferences(merged, propagateHomeLanguage: true);

    _saveCancelToken?.cancel('Superseded by newer preference update');
    final cancelToken = CancelToken();
    _saveCancelToken = cancelToken;

    try {
      final serverPrefs = await _accountRepository.updatePreferences(
        request,
        cancelToken: cancelToken,
      );
      if (isClosed || cancelToken.isCancelled) return;

      _persistToLocalStorage(serverPrefs);
      _syncAppearanceCubits(serverPrefs);
      _syncRuntimePreferences(serverPrefs, propagateHomeLanguage: true);

      emit(
        state.copyWith(
          preferences: serverPrefs,
          isSaving: false,
          isOfflineSynced: true,
        ),
      );
    } catch (error, stackTrace) {
      if (isClosed || cancelToken.isCancelled) return;

      final failure = AppFailureMapper.mapError(error, stackTrace);
      if (failure.code == 'REQUEST_CANCELLED') return;

      // Rollback to previous preferences
      _persistToLocalStorage(previousPreferences);
      _syncAppearanceCubits(previousPreferences);
      _syncRuntimePreferences(previousPreferences, propagateHomeLanguage: true);

      emit(
        state.copyWith(
          preferences: previousPreferences,
          isSaving: false,
          failure: failure,
        ),
      );
    } finally {
      if (identical(_saveCancelToken, cancelToken)) {
        _saveCancelToken = null;
      }
    }
  }

  /// Resets preferences to server defaults (`POST /api/auth/preferences/reset/`).
  Future<void> resetPreferences() async {
    _resetCancelToken?.cancel('Superseded by newer reset');
    final cancelToken = CancelToken();
    _resetCancelToken = cancelToken;

    emit(state.copyWith(isResetting: true, clearFailure: true));

    try {
      final resetPrefs = await _accountRepository.resetPreferences(
        cancelToken: cancelToken,
      );
      if (isClosed || cancelToken.isCancelled) return;

      _persistToLocalStorage(resetPrefs);
      _syncAppearanceCubits(resetPrefs);
      _syncRuntimePreferences(
        resetPrefs,
        propagateHomeLanguage: true,
        forceVolumeSync: true,
      );

      emit(
        state.copyWith(
          status: SettingsStatus.loaded,
          preferences: resetPrefs,
          isResetting: false,
          isOfflineSynced: true,
        ),
      );
    } catch (error, stackTrace) {
      if (isClosed || cancelToken.isCancelled) return;

      final failure = AppFailureMapper.mapError(error, stackTrace);
      if (failure.code == 'REQUEST_CANCELLED') return;

      emit(state.copyWith(isResetting: false, failure: failure));
    } finally {
      if (identical(_resetCancelToken, cancelToken)) {
        _resetCancelToken = null;
      }
    }
  }

  /// Submits a support or feedback report (`POST /api/auth/support/report/`).
  Future<void> submitSupportReport(SupportReportRequest request) async {
    // Client-side validation
    final trimmedSubject = request.subject.trim();
    final trimmedMessage = request.message.trim();
    final contactEmail = request.contactEmail?.trim();

    final details = <String, List<String>>{};
    if (trimmedSubject.isEmpty) {
      details['subject'] = const <String>['Subject is required.'];
    } else if (trimmedSubject.length > 120) {
      details['subject'] = const <String>[
        'Subject must be 120 characters or fewer.',
      ];
    }

    if (trimmedMessage.isEmpty) {
      details['message'] = const <String>['Message is required.'];
    } else if (trimmedMessage.length < 10) {
      details['message'] = const <String>[
        'Message must be at least 10 characters long.',
      ];
    } else if (trimmedMessage.length > 2000) {
      details['message'] = const <String>[
        'Message must be 2000 characters or fewer.',
      ];
    }

    if (contactEmail != null &&
        contactEmail.isNotEmpty &&
        !AuthInputValidator.isValidEmail(contactEmail)) {
      details['contact_email'] = const <String>['Enter a valid email address.'];
    }

    if (details.isNotEmpty) {
      emit(
        state.copyWith(
          supportStatus: SupportSubmissionStatus.failure,
          supportFailure: ValidationFailure(
            message: details.values.first.first,
            code: ApiErrorCodes.validationError,
            statusCode: 400,
            details: details,
          ),
        ),
      );
      return;
    }

    _supportCancelToken?.cancel('Superseded by new report');
    final cancelToken = CancelToken();
    _supportCancelToken = cancelToken;

    emit(
      state.copyWith(
        supportStatus: SupportSubmissionStatus.submitting,
        clearSupportFailure: true,
      ),
    );

    try {
      final response = await _accountRepository.submitSupportReport(
        request,
        cancelToken: cancelToken,
      );
      if (isClosed || cancelToken.isCancelled) return;

      emit(
        state.copyWith(
          supportStatus: SupportSubmissionStatus.success,
          supportReferenceId: response.referenceId,
        ),
      );
    } catch (error, stackTrace) {
      if (isClosed || cancelToken.isCancelled) return;

      final failure = AppFailureMapper.mapError(error, stackTrace);
      if (failure.code == 'REQUEST_CANCELLED') return;

      emit(
        state.copyWith(
          supportStatus: SupportSubmissionStatus.failure,
          supportFailure: failure,
        ),
      );
    } finally {
      if (identical(_supportCancelToken, cancelToken)) {
        _supportCancelToken = null;
      }
    }
  }

  void resetSupportReportStatus() {
    emit(
      state.copyWith(
        supportStatus: SupportSubmissionStatus.idle,
        clearSupportReferenceId: true,
        clearSupportFailure: true,
      ),
    );
  }

  void _persistToLocalStorage(UserPreferences prefs) {
    final storage = _preferencesStorage;
    if (storage == null) return;

    if (prefs.theme != null) {
      storage.writeString('backend_theme', prefs.theme!.wireValue);
      if (prefs.theme == ThemePreference.dark) {
        storage.writeBool('darkMode', true);
      } else if (prefs.theme == ThemePreference.light) {
        storage.writeBool('darkMode', false);
      }
    }

    final s = prefs.settingsData;
    final accent = s?.accentColor;
    if (accent != null) {
      final argb = AccentColorMapper.toArgb(accent);
      storage.writeInt('color1', argb);
    }

    if (prefs.playbackQuality != null) {
      storage.writeString('playback_quality', prefs.playbackQuality!.wireValue);
    }

    if (prefs.preferredLanguages.isNotEmpty) {
      storage.writeString(
        'preferred_languages',
        jsonEncode(prefs.preferredLanguages),
      );
    }

    if (prefs.explicitContentEnabled != null) {
      storage.writeString(
        'explicit_content_enabled',
        prefs.explicitContentEnabled!.toString(),
      );
    }

    final dlQuality = s?.downloadQuality;
    if (dlQuality != null) {
      storage.writeString('download_quality', dlQuality.wireValue);
    }
    if (s?.defaultVolume != null) {
      storage.writeString('default_volume', s!.defaultVolume!.toString());
    }
    if (s?.preloadNextTrack != null) {
      storage.writeString(
        'preload_next_track',
        s!.preloadNextTrack!.toString(),
      );
    }
    if (s?.skipSilence != null) {
      storage.writeString('skip_silence', s!.skipSilence!.toString());
    }
    if (s?.eqPreset != null) {
      storage.writeString('eq_preset', s!.eqPreset!);
    }
    if (s?.eqBands != null) {
      storage.writeString('eq_bands', jsonEncode(s!.eqBands!));
    }
    if (s?.privateListeningMode != null) {
      storage.writeString(
        'private_listening_mode',
        s!.privateListeningMode!.toString(),
      );
    }
    if (s?.recordListeningHistory != null) {
      storage.writeString(
        'record_listening_history',
        s!.recordListeningHistory!.toString(),
      );
    }
    if (s?.personalizeRecommendations != null) {
      storage.writeString(
        'personalize_recommendations',
        s!.personalizeRecommendations!.toString(),
      );
    }
    if (s?.showLyrics != null) {
      storage.writeString('show_lyrics', s!.showLyrics!.toString());
    }
    if (s?.showVisualizers != null) {
      storage.writeString('show_visualizers', s!.showVisualizers!.toString());
    }
    if (s?.layoutDensity != null) {
      storage.writeString('layout_density', s!.layoutDensity!);
    }
  }

  void _syncAppearanceCubits(UserPreferences prefs) {
    // Sync Apptheam
    if (_apptheam != null && prefs.theme != null) {
      if (prefs.theme == ThemePreference.dark && !_apptheam.state) {
        _apptheam.darkmode(true);
      } else if (prefs.theme == ThemePreference.light && _apptheam.state) {
        _apptheam.darkmode(false);
      }
    }

    // Sync ActiveColor
    if (_activeColor != null && prefs.settingsData?.accentColor != null) {
      final targetArgb = AccentColorMapper.toArgb(
        prefs.settingsData!.accentColor,
      );
      if (_activeColor.state != targetArgb) {
        _activeColor.activeColor(targetArgb);
      }
    }
  }

  void _syncRuntimePreferences(
    UserPreferences prefs, {
    bool propagateHomeLanguage = false,
    bool forceVolumeSync = false,
  }) {
    final s = prefs.settingsData;

    // Playback quality
    final nextQuality = prefs.playbackQuality;
    if (nextQuality != null && nextQuality != _lastSyncedQuality) {
      _lastSyncedQuality = nextQuality;
      _playerBloc?.add(QualityChanged(nextQuality));
    }

    // Default volume (only applied when defaultVolume changes or on hydration/reset)
    final rawVolume = s?.defaultVolume;
    if (rawVolume != null || forceVolumeSync) {
      final targetVolume = (rawVolume ?? 1.0).clamp(0.0, 1.0).toDouble();
      if (_lastSyncedDefaultVolume != targetVolume || forceVolumeSync) {
        _lastSyncedDefaultVolume = targetVolume;
        _playerBloc?.add(VolumeChanged(targetVolume));
      }
    }

    // Next-track preload
    final nextPreload = s?.preloadNextTrack;
    if (nextPreload != null && nextPreload != _lastSyncedPreload) {
      _lastSyncedPreload = nextPreload;
      _playerBloc?.add(PreloadNextTrackChanged(nextPreload));
    }

    // Skip silence (Android only via PlatformCapabilities; driver also degrades safely)
    if (_capabilities.supportsSkipSilence) {
      final nextSkipSilence = s?.skipSilence;
      if (nextSkipSilence != null &&
          nextSkipSilence != _lastSyncedSkipSilence) {
        _lastSyncedSkipSilence = nextSkipSilence;
        _playerBloc?.add(SkipSilenceChanged(nextSkipSilence));
      }
    }

    // Equalizer preset/bands (Android hardware EQ only)
    if (_capabilities.supportsEqualizer) {
      final nextPreset = s?.eqPreset;
      final nextBands = s?.eqBands;
      if (nextPreset != null &&
          (nextPreset != _lastSyncedEqPreset ||
              !listEquals(nextBands, _lastSyncedEqBands))) {
        _lastSyncedEqPreset = nextPreset;
        _lastSyncedEqBands = nextBands;
        _playerBloc?.add(EqualizerChanged(nextPreset, bands: nextBands));
      }
    }

    // Privacy & telemetry suppression
    final privateMode = s?.privateListeningMode ?? false;
    final recordHistory = s?.recordListeningHistory ?? true;
    final suppressed = privateMode || !recordHistory;
    _telemetryService?.setLocalPrivacySuppression(suppressed);
    _historyCubit?.applyLocalPrivacyPreferences(
      privateListeningMode: privateMode,
      recordListeningHistory: recordHistory,
      isTelemetryPrivacySuppressed: suppressed,
    );

    // Discovery: explicit filter in SearchCubit
    final explicitEnabled = prefs.explicitContentEnabled ?? true;
    if (_lastSyncedExplicitEnabled != explicitEnabled) {
      _lastSyncedExplicitEnabled = explicitEnabled;
      _searchCubit?.setExplicitContentEnabled(explicitEnabled);
    }

    // Discovery: primary preferred language in HomeCubit
    final primaryLang = prefs.preferredLanguages.isNotEmpty
        ? prefs.preferredLanguages.first.trim().toLowerCase()
        : null;
    if (primaryLang != null && primaryLang.isNotEmpty) {
      if (propagateHomeLanguage && primaryLang != _lastSyncedPrimaryLanguage) {
        _lastSyncedPrimaryLanguage = primaryLang;
        final home = _homeCubit;
        if (home != null &&
            !home.isClosed &&
            (home.state.status == HomeStatus.loaded ||
                home.state.status == HomeStatus.empty)) {
          unawaited(home.selectLanguage(primaryLang));
        }
      } else {
        _lastSyncedPrimaryLanguage ??= primaryLang;
      }
    }
  }

  void _resetToDefaultsLocal() {
    _lastSyncedDefaultVolume = null;
    _lastSyncedQuality = null;
    _lastSyncedPreload = null;
    _lastSyncedSkipSilence = null;
    _lastSyncedEqPreset = null;
    _lastSyncedEqBands = null;
    _lastSyncedExplicitEnabled = null;
    _lastSyncedPrimaryLanguage = null;

    _telemetryService?.setLocalPrivacySuppression(false);
    _searchCubit?.setExplicitContentEnabled(true);
    _playerBloc?.add(const PreloadNextTrackChanged(false));
    if (_capabilities.supportsSkipSilence) {
      _playerBloc?.add(const SkipSilenceChanged(false));
    }
    if (_capabilities.supportsEqualizer) {
      _playerBloc?.add(const EqualizerChanged('flat'));
    }

    emit(
      const SettingsState(
        status: SettingsStatus.initial,
        preferences: UserPreferences(),
      ),
    );
  }

  static bool? _readBoolString(PreferencesStorage storage, String key) {
    final raw = storage.readString(key)?.trim().toLowerCase();
    if (raw == 'true') return true;
    if (raw == 'false') return false;
    return null;
  }

  static double? _readDoubleString(PreferencesStorage storage, String key) {
    final raw = storage.readString(key)?.trim();
    if (raw == null || raw.isEmpty) return null;
    return double.tryParse(raw);
  }

  static List<num>? _readNumListString(PreferencesStorage storage, String key) {
    final raw = storage.readString(key)?.trim();
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded.whereType<num>().toList(growable: false);
      }
    } catch (_) {}
    return null;
  }

  static List<String>? _readStringList(PreferencesStorage storage, String key) {
    final raw = storage.readString(key)?.trim();
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList(growable: false);
      }
    } catch (_) {}
    return null;
  }

  UserPreferences _mergePreferences(
    UserPreferences current,
    UpdatePreferencesRequest update,
  ) {
    final currentSettings = current.settingsData ?? const SettingsData();
    final updateSettings = update.settingsData;

    final mergedSettings = updateSettings == null
        ? currentSettings
        : currentSettings.copyWith(
            smartQueueEnabled: updateSettings.smartQueueEnabled,
            autoplaySimilar: updateSettings.autoplaySimilar,
            discoveryBalance: updateSettings.discoveryBalance,
            excludeRecentInSmartQueue: updateSettings.excludeRecentInSmartQueue,
            preloadNextTrack: updateSettings.preloadNextTrack,
            crossfadeSeconds: updateSettings.crossfadeSeconds,
            skipSilence: updateSettings.skipSilence,
            silenceThresholdDb: updateSettings.silenceThresholdDb,
            silenceSafetyMarginMs: updateSettings.silenceSafetyMarginMs,
            eqPreset: updateSettings.eqPreset,
            eqBands: updateSettings.eqBands,
            defaultVolume: updateSettings.defaultVolume,
            accentColor: updateSettings.accentColor,
            layoutDensity: updateSettings.layoutDensity,
            showLyrics: updateSettings.showLyrics,
            showVisualizers: updateSettings.showVisualizers,
            downloadQuality: updateSettings.downloadQuality,
            downloadQualityRaw: updateSettings.downloadQualityRaw,
            privateListeningMode: updateSettings.privateListeningMode,
            recordListeningHistory: updateSettings.recordListeningHistory,
            personalizeRecommendations:
                updateSettings.personalizeRecommendations,
          );

    return current.copyWith(
      preferredLanguages: update.preferredLanguages,
      playbackQuality: update.playbackQuality,
      theme: update.theme,
      explicitContentEnabled: update.explicitContentEnabled,
      settingsData: mergedSettings,
      recommendationNotes:
          update.recommendationNotes ?? current.recommendationNotes,
    );
  }

  @override
  Future<void> close() async {
    await _authSubscription?.cancel();
    _loadCancelToken?.cancel('SettingsCubit closed');
    _saveCancelToken?.cancel('SettingsCubit closed');
    _resetCancelToken?.cancel('SettingsCubit closed');
    _supportCancelToken?.cancel('SettingsCubit closed');
    return super.close();
  }
}
