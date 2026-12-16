import 'dart:async';

import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/network/auth_api_service.dart';
import 'package:boycott_subscription/core/network/models/auth_models.dart';
import 'package:boycott_subscription/core/storage/preferences_storage.dart';
import 'package:boycott_subscription/features/account/models/user_preferences.dart';
import 'package:boycott_subscription/features/account/repositories/account_repository.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_cubit.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_state.dart';
import 'package:boycott_subscription/features/settings/cubit/settings_cubit.dart';
import 'package:boycott_subscription/features/settings/cubit/settings_state.dart';
import 'package:boycott_subscription/features/settings/models/accent_color_mapper.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeAccountRepository implements AccountRepository {
  UserPreferences currentPreferences = const UserPreferences(
    theme: ThemePreference.dark,
    playbackQuality: PlaybackQuality.kbps320,
    settingsData: SettingsData(
      accentColor: 'indigo',
      downloadQuality: PlaybackQuality.kbps320,
      smartQueueEnabled: true,
      autoplaySimilar: true,
      discoveryBalance: 60,
      crossfadeSeconds: 4,
      skipSilence: true,
      eqPreset: 'rock',
      showLyrics: true,
      showVisualizers: true,
      privateListeningMode: false,
      recordListeningHistory: true,
      personalizeRecommendations: true,
    ),
  );

  bool failGetPreferences = false;
  bool failUpdatePreferences = false;
  bool failResetPreferences = false;
  bool failSubmitSupport = false;

  UpdatePreferencesRequest? lastUpdateRequest;
  SupportReportRequest? lastSupportRequest;

  @override
  Future<UserPreferences> getPreferences({CancelToken? cancelToken}) async {
    if (failGetPreferences) {
      throw const NetworkFailure(message: 'Network connection failed.');
    }
    return currentPreferences;
  }

  @override
  Future<UserPreferences> updatePreferences(
    UpdatePreferencesRequest request, {
    CancelToken? cancelToken,
  }) async {
    lastUpdateRequest = request;
    if (failUpdatePreferences) {
      throw const ServerFailure(
        message: 'Internal server error',
        statusCode: 500,
      );
    }
    final reqSettings = request.settingsData;
    final currentSettings =
        currentPreferences.settingsData ?? const SettingsData();
    final updatedSettings = reqSettings == null
        ? currentSettings
        : currentSettings.copyWith(
            accentColor: reqSettings.accentColor,
            downloadQuality: reqSettings.downloadQuality,
            smartQueueEnabled: reqSettings.smartQueueEnabled,
            autoplaySimilar: reqSettings.autoplaySimilar,
            discoveryBalance: reqSettings.discoveryBalance,
            crossfadeSeconds: reqSettings.crossfadeSeconds,
            skipSilence: reqSettings.skipSilence,
            eqPreset: reqSettings.eqPreset,
            layoutDensity: reqSettings.layoutDensity,
            showLyrics: reqSettings.showLyrics,
            showVisualizers: reqSettings.showVisualizers,
            privateListeningMode: reqSettings.privateListeningMode,
            recordListeningHistory: reqSettings.recordListeningHistory,
            personalizeRecommendations: reqSettings.personalizeRecommendations,
          );

    currentPreferences = currentPreferences.copyWith(
      theme: request.theme ?? currentPreferences.theme,
      playbackQuality:
          request.playbackQuality ?? currentPreferences.playbackQuality,
      settingsData: updatedSettings,
    );
    return currentPreferences;
  }

  @override
  Future<UserPreferences> resetPreferences({CancelToken? cancelToken}) async {
    if (failResetPreferences) {
      throw const NetworkFailure(message: 'Failed to reset preferences.');
    }
    currentPreferences = const UserPreferences(
      theme: ThemePreference.system,
      playbackQuality: PlaybackQuality.auto,
      settingsData: SettingsData(
        accentColor: 'pink',
        downloadQuality: PlaybackQuality.kbps320,
        smartQueueEnabled: true,
        autoplaySimilar: true,
        discoveryBalance: 50,
        crossfadeSeconds: 0,
        skipSilence: false,
        eqPreset: 'flat',
        layoutDensity: 'comfortable',
      ),
    );
    return currentPreferences;
  }

  @override
  Future<SupportReportResponse> submitSupportReport(
    SupportReportRequest request, {
    CancelToken? cancelToken,
  }) async {
    lastSupportRequest = request;
    if (failSubmitSupport) {
      throw const ServerFailure(
        message: 'Rate limit exceeded. Please wait a moment.',
        statusCode: 429,
        code: 'RATE_LIMIT_EXCEEDED',
      );
    }
    return const SupportReportResponse(
      submitted: true,
      referenceId: 'BS-TEST1234',
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _InMemoryPreferencesStorage implements PreferencesStorage {
  final Map<String, Object> _values = <String, Object>{};

  @override
  bool readBool(String key, {bool defaultValue = false}) {
    final value = _values[key];
    return value is bool ? value : defaultValue;
  }

  @override
  Future<void> writeBool(String key, bool value) async {
    _values[key] = value;
  }

  @override
  int readInt(String key, {int defaultValue = 0}) {
    final value = _values[key];
    return value is int ? value : defaultValue;
  }

  @override
  Future<void> writeInt(String key, int value) async {
    _values[key] = value;
  }

  @override
  String? readString(String key) {
    final value = _values[key];
    return value is String ? value : null;
  }

  @override
  Future<void> writeString(String key, String value) async {
    _values[key] = value;
  }

  @override
  Future<void> remove(String key) async {
    _values.remove(key);
  }

  @override
  Future<void> clear() async {
    _values.clear();
  }
}

class _MockAuthCubit extends AuthCubit {
  _MockAuthCubit() : super(authApiService: _MockAuthApiService());

  final _controller = StreamController<AuthState>.broadcast();

  @override
  Stream<AuthState> get stream => _controller.stream;

  void emitMockState(AuthState state) {
    _controller.add(state);
  }

  @override
  Future<void> close() async {
    await _controller.close();
    return super.close();
  }
}

class _MockAuthApiService implements AuthApiService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeAccountRepository accountRepo;
  late _InMemoryPreferencesStorage prefsStorage;
  late _MockAuthCubit authCubit;
  late SettingsCubit settingsCubit;

  setUp(() {
    accountRepo = _FakeAccountRepository();
    prefsStorage = _InMemoryPreferencesStorage();
    authCubit = _MockAuthCubit();
    settingsCubit = SettingsCubit(
      accountRepository: accountRepo,
      preferencesStorage: prefsStorage,
      authCubit: authCubit,
    );
  });

  tearDown(() async {
    await settingsCubit.close();
    await authCubit.close();
  });

  group('SettingsCubit preferences loading and hydration', () {
    test(
      'initial state hydrates from local PreferencesStorage if available',
      () async {
        final storage = _InMemoryPreferencesStorage();
        await storage.writeBool('darkMode', true);
        await storage.writeInt('color1', AccentColorMapper.toArgb('cyan'));
        await storage.writeString('playback_quality', '320');
        await storage.writeString('download_quality', '160');

        final cubit = SettingsCubit(
          accountRepository: accountRepo,
          preferencesStorage: storage,
        );

        expect(cubit.state.theme, ThemePreference.dark);
        expect(cubit.state.accentColor, 'cyan');
        expect(cubit.state.playbackQuality, PlaybackQuality.kbps320);
        expect(cubit.state.downloadQuality, PlaybackQuality.kbps160);

        await cubit.close();
      },
    );

    test(
      'loadPreferences successfully fetches and caches server preferences',
      () async {
        await settingsCubit.loadPreferences();

        expect(settingsCubit.state.status, SettingsStatus.loaded);
        expect(settingsCubit.state.isOfflineSynced, isTrue);
        expect(settingsCubit.state.theme, ThemePreference.dark);
        expect(settingsCubit.state.accentColor, 'indigo');
        expect(settingsCubit.state.discoveryBalance, 60);

        // Verify cached into PreferencesStorage
        expect(prefsStorage.readString('backend_theme'), 'dark');
        expect(
          prefsStorage.readInt('color1'),
          AccentColorMapper.toArgb('indigo'),
        );
        expect(prefsStorage.readString('playback_quality'), '320');
      },
    );

    test(
      'loadPreferences falls back to local cached preferences when offline',
      () async {
        await settingsCubit.loadPreferences();
        accountRepo.failGetPreferences = true;

        await settingsCubit.loadPreferences(force: true);

        expect(settingsCubit.state.status, SettingsStatus.loaded);
        expect(settingsCubit.state.isOfflineSynced, isFalse);
        expect(settingsCubit.state.failure, isA<NetworkFailure>());
        expect(settingsCubit.state.theme, ThemePreference.dark);
      },
    );

    test(
      'loadPreferences emits failure when no cached preferences exist and network fails',
      () async {
        final freshStorage = _InMemoryPreferencesStorage();
        final cubit = SettingsCubit(
          accountRepository: accountRepo,
          preferencesStorage: freshStorage,
        );
        accountRepo.failGetPreferences = true;

        await cubit.loadPreferences(force: true);

        expect(cubit.state.status, SettingsStatus.failure);
        expect(cubit.state.failure, isA<NetworkFailure>());

        await cubit.close();
      },
    );
  });

  group('SettingsCubit optimistic updates & error rollback', () {
    test(
      'updatePreferences optimistically updates state and adopts server response',
      () async {
        await settingsCubit.loadPreferences();

        final update = UpdatePreferencesRequest(
          theme: ThemePreference.light,
          playbackQuality: PlaybackQuality.kbps160,
          settingsData: const SettingsData(
            accentColor: 'crimson',
            discoveryBalance: 80,
            crossfadeSeconds: 10,
          ),
        );

        await settingsCubit.updatePreferences(update);

        expect(settingsCubit.state.theme, ThemePreference.light);
        expect(settingsCubit.state.playbackQuality, PlaybackQuality.kbps160);
        expect(settingsCubit.state.accentColor, 'crimson');
        expect(settingsCubit.state.discoveryBalance, 80);
        expect(settingsCubit.state.crossfadeSeconds, 10);
        expect(settingsCubit.state.isSaving, isFalse);
        expect(settingsCubit.state.isOfflineSynced, isTrue);

        // Check PreferencesStorage updated
        expect(prefsStorage.readString('backend_theme'), 'light');
        expect(
          prefsStorage.readInt('color1'),
          AccentColorMapper.toArgb('crimson'),
        );
      },
    );

    test(
      'updatePreferences rolls back to previous preferences on server error',
      () async {
        await settingsCubit.loadPreferences();
        final originalTheme = settingsCubit.state.theme;
        final originalAccent = settingsCubit.state.accentColor;

        accountRepo.failUpdatePreferences = true;

        final update = UpdatePreferencesRequest(
          theme: ThemePreference.light,
          settingsData: const SettingsData(accentColor: 'green'),
        );

        await settingsCubit.updatePreferences(update);

        // Verify rolled back
        expect(settingsCubit.state.theme, originalTheme);
        expect(settingsCubit.state.accentColor, originalAccent);
        expect(settingsCubit.state.isSaving, isFalse);
        expect(settingsCubit.state.failure, isA<ServerFailure>());

        // Verify PreferencesStorage rolled back
        expect(prefsStorage.readString('backend_theme'), 'dark');
        expect(
          prefsStorage.readInt('color1'),
          AccentColorMapper.toArgb(originalAccent),
        );
      },
    );
  });

  group('SettingsCubit reset preferences', () {
    test(
      'resetPreferences calls reset endpoint and restores default preferences',
      () async {
        await settingsCubit.loadPreferences();

        await settingsCubit.resetPreferences();

        expect(settingsCubit.state.theme, ThemePreference.system);
        expect(settingsCubit.state.accentColor, 'pink');
        expect(settingsCubit.state.discoveryBalance, 50);
        expect(settingsCubit.state.crossfadeSeconds, 0);
        expect(settingsCubit.state.isResetting, isFalse);
        expect(settingsCubit.state.isOfflineSynced, isTrue);
      },
    );

    test('resetPreferences surfaces failure on network error', () async {
      await settingsCubit.loadPreferences();
      accountRepo.failResetPreferences = true;

      await settingsCubit.resetPreferences();

      expect(settingsCubit.state.isResetting, isFalse);
      expect(settingsCubit.state.failure, isA<NetworkFailure>());
    });
  });

  group('SettingsCubit support reporting', () {
    test('submitSupportReport validates subject and message length', () async {
      await settingsCubit.submitSupportReport(
        const SupportReportRequest(
          category: SupportReportCategory.bug,
          subject: '',
          message: 'short',
        ),
      );

      expect(
        settingsCubit.state.supportStatus,
        SupportSubmissionStatus.failure,
      );
      expect(settingsCubit.state.supportFailure, isA<ValidationFailure>());
    });

    test(
      'submitSupportReport validates optional contact email format',
      () async {
        await settingsCubit.submitSupportReport(
          const SupportReportRequest(
            category: SupportReportCategory.bug,
            subject: 'Valid Subject',
            message: 'Valid message with sufficient length for validation.',
            contactEmail: 'invalid-email',
          ),
        );

        expect(
          settingsCubit.state.supportStatus,
          SupportSubmissionStatus.failure,
        );
        expect(settingsCubit.state.supportFailure, isA<ValidationFailure>());
      },
    );

    test('submitSupportReport succeeds and captures reference ID', () async {
      await settingsCubit.submitSupportReport(
        const SupportReportRequest(
          category: SupportReportCategory.playback,
          subject: 'Audio stuttering on high bitrate',
          message:
              'Playback stutters when streaming 320kbps tracks on mobile cellular network.',
          contactEmail: 'user@example.com',
        ),
      );

      expect(
        settingsCubit.state.supportStatus,
        SupportSubmissionStatus.success,
      );
      expect(settingsCubit.state.supportReferenceId, 'BS-TEST1234');

      settingsCubit.resetSupportReportStatus();
      expect(settingsCubit.state.supportStatus, SupportSubmissionStatus.idle);
      expect(settingsCubit.state.supportReferenceId, isNull);
    });

    test('submitSupportReport surfaces rate limit error', () async {
      accountRepo.failSubmitSupport = true;

      await settingsCubit.submitSupportReport(
        const SupportReportRequest(
          category: SupportReportCategory.feedback,
          subject: 'Love the app',
          message: 'Great modernization of the Flutter architecture!',
        ),
      );

      expect(
        settingsCubit.state.supportStatus,
        SupportSubmissionStatus.failure,
      );
      expect(settingsCubit.state.supportFailure?.statusCode, 429);
    });
  });

  group('SettingsCubit account isolation', () {
    test('resets preferences to default on unauthenticated event', () async {
      await settingsCubit.loadPreferences();
      expect(settingsCubit.state.status, SettingsStatus.loaded);

      authCubit.emitMockState(const AuthUnauthenticated());
      await Future<void>.delayed(Duration.zero);

      expect(settingsCubit.state.status, SettingsStatus.initial);
      expect(settingsCubit.state.preferences.settingsData, isNull);
    });

    test('reloads preferences on authenticated event', () async {
      authCubit.emitMockState(
        AuthAuthenticated(
          user: UserProfile(
            id: 1,
            email: 'newuser@example.com',
            username: 'newuser',
            dateJoined: DateTime.now(),
          ),
        ),
      );
      await Future<void>.delayed(Duration.zero);

      expect(settingsCubit.state.status, SettingsStatus.loaded);
      expect(settingsCubit.state.isOfflineSynced, isTrue);
    });
  });
}
