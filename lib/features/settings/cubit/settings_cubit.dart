import 'dart:async';

import 'package:boycott_subscription/Bloc/bloc_model.dart';
import 'package:boycott_subscription/core/constants/api_constants.dart';
import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/errors/app_failure_mapper.dart';
import 'package:boycott_subscription/core/storage/preferences_storage.dart';
import 'package:boycott_subscription/features/account/models/user_preferences.dart';
import 'package:boycott_subscription/features/account/repositories/account_repository.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_cubit.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_state.dart';
import 'package:boycott_subscription/features/auth/models/auth_operation.dart';
import 'package:boycott_subscription/features/settings/cubit/settings_state.dart';
import 'package:boycott_subscription/features/settings/models/accent_color_mapper.dart';
import 'package:dio/dio.dart';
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
  }) : _accountRepository = accountRepository,
       _preferencesStorage = preferencesStorage,
       _authCubit = authCubit,
       _apptheam = apptheam,
       _activeColor = activeColor,
       super(const SettingsState()) {
    _hydrateFromLocalStorage();
    _listenToAuthChanges();
  }

  final AccountRepository _accountRepository;
  final PreferencesStorage? _preferencesStorage;
  final AuthCubit? _authCubit;
  final Apptheam? _apptheam;
  final ActiveColor? _activeColor;

  StreamSubscription<AuthState>? _authSubscription;
  CancelToken? _loadCancelToken;
  CancelToken? _saveCancelToken;
  CancelToken? _resetCancelToken;
  CancelToken? _supportCancelToken;

  Future<void>? _inFlightLoad;

  void _hydrateFromLocalStorage() {
    final storage = _preferencesStorage;
    if (storage == null) return;

    final isDark = storage.readBool('darkMode', defaultValue: false);
    final colorArgb = storage.readInt('color1', defaultValue: 0);
    final cachedQualityStr = storage.readString('playback_quality');
    final cachedDownloadQualityStr = storage.readString('download_quality');
    final cachedThemeStr = storage.readString('backend_theme');

    final hasCachedData =
        cachedThemeStr != null ||
        isDark ||
        colorArgb != 0 ||
        cachedQualityStr != null ||
        cachedDownloadQualityStr != null;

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
      settingsData: SettingsData(
        accentColor: accentName,
        downloadQuality: PlaybackQuality.tryFromWire(cachedDownloadQualityStr),
      ),
    );

    emit(
      state.copyWith(
        preferences: initialPreferences,
        status: SettingsStatus.initial,
      ),
    );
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

    final accent = prefs.settingsData?.accentColor;
    if (accent != null) {
      final argb = AccentColorMapper.toArgb(accent);
      storage.writeInt('color1', argb);
    }

    if (prefs.playbackQuality != null) {
      storage.writeString('playback_quality', prefs.playbackQuality!.wireValue);
    }

    final dlQuality = prefs.settingsData?.downloadQuality;
    if (dlQuality != null) {
      storage.writeString('download_quality', dlQuality.wireValue);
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

  void _resetToDefaultsLocal() {
    emit(
      const SettingsState(
        status: SettingsStatus.initial,
        preferences: UserPreferences(),
      ),
    );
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
