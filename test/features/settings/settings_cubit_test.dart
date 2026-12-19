import 'dart:async';

import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/network/auth_api_service.dart';
import 'package:boycott_subscription/core/network/models/auth_models.dart';
import 'package:boycott_subscription/core/platform/platform_capabilities.dart';
import 'package:boycott_subscription/core/storage/preferences_storage.dart';
import 'package:boycott_subscription/features/account/models/user_preferences.dart';
import 'package:boycott_subscription/features/account/repositories/account_repository.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_cubit.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_state.dart';
import 'package:boycott_subscription/features/history/cubit/history_cubit.dart';
import 'package:boycott_subscription/features/history/repositories/history_repository.dart';
import 'package:boycott_subscription/features/home/cubit/home_cubit.dart';
import 'package:boycott_subscription/features/home/models/home_models.dart';
import 'package:boycott_subscription/features/home/repositories/home_repository.dart';
import 'package:boycott_subscription/features/playback/bloc/player_bloc.dart';
import 'package:boycott_subscription/features/playback/bloc/player_event.dart';
import 'package:boycott_subscription/features/playback/repositories/playback_repository.dart';
import 'package:boycott_subscription/features/playback/services/playback_telemetry_service.dart';
import 'package:boycott_subscription/features/search/cubit/search_cubit.dart';
import 'package:boycott_subscription/features/search/models/search_models.dart';
import 'package:boycott_subscription/features/search/repositories/search_repository.dart';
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
            preloadNextTrack: reqSettings.preloadNextTrack,
            defaultVolume: reqSettings.defaultVolume,
            crossfadeSeconds: reqSettings.crossfadeSeconds,
            skipSilence: reqSettings.skipSilence,
            eqPreset: reqSettings.eqPreset,
            eqBands: reqSettings.eqBands,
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
      preferredLanguages:
          request.preferredLanguages ?? currentPreferences.preferredLanguages,
      explicitContentEnabled:
          request.explicitContentEnabled ??
          currentPreferences.explicitContentEnabled,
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

class _SpyPlayerBloc implements PlayerBloc {
  final List<PlayerEvent> events = <PlayerEvent>[];

  @override
  void add(PlayerEvent event) {
    events.add(event);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubPlaybackRepo implements PlaybackRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubHistoryRepo implements HistoryRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeHomeRepo implements HomeRepository {
  final List<String?> homeFeedLanguages = <String?>[];

  @override
  Future<HomeFeedResponse> getHomeFeed({
    String? language,
    CancelToken? cancelToken,
  }) async {
    homeFeedLanguages.add(language);
    return HomeFeedResponse(language: language ?? 'hindi');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubSearchRepo implements SearchRepository {
  @override
  Future<SearchSuggestions> getSuggestions({
    String query = '',
    CancelToken? cancelToken,
  }) async => const SearchSuggestions();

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

  group('Phase 3.11 runtime preference synchronization', () {
    test(
      'hydrates and persists extended runtime fields (defaultVolume, preload, eq, privacy, discovery)',
      () async {
        final storage = _InMemoryPreferencesStorage();
        await storage.writeString('default_volume', '0.65');
        await storage.writeString('preload_next_track', 'true');
        await storage.writeString('skip_silence', 'true');
        await storage.writeString('eq_preset', 'bass_boost');
        await storage.writeString('eq_bands', '[4,2,0,-1,-2]');
        await storage.writeString('private_listening_mode', 'true');
        await storage.writeString('record_listening_history', 'false');
        await storage.writeString('show_lyrics', 'false');
        await storage.writeString('show_visualizers', 'false');
        await storage.writeString('explicit_content_enabled', 'false');
        await storage.writeString('preferred_languages', '["tamil","english"]');

        final cubit = SettingsCubit(
          accountRepository: accountRepo,
          preferencesStorage: storage,
        );

        expect(cubit.state.defaultVolume, 0.65);
        expect(cubit.state.preloadNextTrack, isTrue);
        expect(cubit.state.skipSilence, isTrue);
        expect(cubit.state.eqPreset, 'bass_boost');
        expect(cubit.state.eqBands, <num>[4, 2, 0, -1, -2]);
        expect(cubit.state.privateListeningMode, isTrue);
        expect(cubit.state.recordListeningHistory, isFalse);
        expect(cubit.state.showLyrics, isFalse);
        expect(cubit.state.showVisualizers, isFalse);
        expect(cubit.state.explicitContentEnabled, isFalse);
        expect(cubit.state.preferredLanguages, <String>['tamil', 'english']);

        await cubit.close();
      },
    );

    test(
      'syncs volume without clobbering on unrelated updates, syncs DSP on Android only, enforces privacy, and propagates discovery filters',
      () async {
        final playerSpy = _SpyPlayerBloc();
        final telemetry = PlaybackTelemetryService(
          playbackRepository: _StubPlaybackRepo(),
        );
        final historyCubit = HistoryCubit(
          historyRepository: _StubHistoryRepo(),
          telemetryService: telemetry,
        );
        final homeRepo = _FakeHomeRepo();
        final homeCubit = HomeCubit(homeRepository: homeRepo);
        await homeCubit.loadInitial();
        expect(homeRepo.homeFeedLanguages, <String?>[null]);

        final searchCubit = SearchCubit(searchRepository: _StubSearchRepo());

        accountRepo.currentPreferences = const UserPreferences(
          theme: ThemePreference.dark,
          playbackQuality: PlaybackQuality.kbps160,
          preferredLanguages: <String>['tamil'],
          explicitContentEnabled: false,
          settingsData: SettingsData(
            defaultVolume: 0.75,
            preloadNextTrack: true,
            skipSilence: true,
            eqPreset: 'rock',
            privateListeningMode: true,
            recordListeningHistory: true,
          ),
        );

        final androidSettings = SettingsCubit(
          accountRepository: accountRepo,
          preferencesStorage: _InMemoryPreferencesStorage(),
          playerBloc: playerSpy,
          telemetryService: telemetry,
          historyCubit: historyCubit,
          homeCubit: homeCubit,
          searchCubit: searchCubit,
          capabilities: PlatformCapabilities.forPlatform(
            AppTargetPlatform.android,
          ),
        );

        await androidSettings.loadPreferences();
        await Future<void>.delayed(const Duration(milliseconds: 20));

        expect(
          playerSpy.events.whereType<QualityChanged>().single.quality,
          PlaybackQuality.kbps160,
        );
        expect(playerSpy.events.whereType<VolumeChanged>().single.volume, 0.75);
        expect(
          playerSpy.events.whereType<PreloadNextTrackChanged>().single.enabled,
          isTrue,
        );
        expect(
          playerSpy.events.whereType<SkipSilenceChanged>().single.enabled,
          isTrue,
        );
        expect(
          playerSpy.events.whereType<EqualizerChanged>().single.preset,
          'rock',
        );

        expect(telemetry.isLocallyPrivacySuppressed, isTrue);
        expect(historyCubit.state.isTelemetryPrivacySuppressed, isTrue);
        expect(searchCubit.explicitContentEnabled, isFalse);
        expect(homeRepo.homeFeedLanguages, contains('tamil'));

        // Unrelated theme update must NOT emit another VolumeChanged event.
        playerSpy.events.clear();
        await androidSettings.updatePreferences(
          UpdatePreferencesRequest(theme: ThemePreference.light),
        );
        expect(playerSpy.events.whereType<VolumeChanged>(), isEmpty);

        // Reset syncs defaultVolume back to 1.0 even if previous was 0.75.
        await androidSettings.resetPreferences();
        expect(playerSpy.events.whereType<VolumeChanged>().single.volume, 1.0);

        await androidSettings.close();

        // Non-Android platform (Web) must NOT dispatch SkipSilenceChanged or EqualizerChanged.
        final webPlayerSpy = _SpyPlayerBloc();
        final webSettings = SettingsCubit(
          accountRepository: accountRepo,
          preferencesStorage: _InMemoryPreferencesStorage(),
          playerBloc: webPlayerSpy,
          capabilities: PlatformCapabilities.forPlatform(AppTargetPlatform.web),
        );
        await webSettings.loadPreferences();
        expect(webPlayerSpy.events.whereType<SkipSilenceChanged>(), isEmpty);
        expect(webPlayerSpy.events.whereType<EqualizerChanged>(), isEmpty);

        await webSettings.close();
        await searchCubit.close();
        await homeCubit.close();
        await historyCubit.close();
      },
    );
  });
}
