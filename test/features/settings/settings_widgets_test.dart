import 'dart:io';

import 'package:boycott_subscription/Bloc/bloc_model.dart';
import 'package:boycott_subscription/Ui/settings_page.dart';
import 'package:boycott_subscription/core/network/auth_api_service.dart';
import 'package:boycott_subscription/core/network/models/auth_models.dart';
import 'package:boycott_subscription/core/platform/platform_capabilities.dart';
import 'package:boycott_subscription/features/account/models/user_preferences.dart';
import 'package:boycott_subscription/features/account/repositories/account_repository.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_cubit.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_state.dart';
import 'package:boycott_subscription/features/settings/cubit/settings_cubit.dart';
import 'package:dio/dio.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:material_ui/material_ui.dart';

class _FakeAccountRepository implements AccountRepository {
  UserPreferences prefs = const UserPreferences(
    theme: ThemePreference.dark,
    playbackQuality: PlaybackQuality.kbps320,
    settingsData: SettingsData(
      accentColor: 'pink',
      downloadQuality: PlaybackQuality.kbps320,
      smartQueueEnabled: true,
      autoplaySimilar: true,
      discoveryBalance: 50,
      crossfadeSeconds: 3,
      skipSilence: false,
      eqPreset: 'flat',
      layoutDensity: 'comfortable',
      showLyrics: true,
      showVisualizers: true,
      privateListeningMode: false,
      recordListeningHistory: true,
      personalizeRecommendations: true,
    ),
  );

  int updateCalls = 0;
  int resetCalls = 0;
  UpdatePreferencesRequest? lastUpdate;

  @override
  Future<UserPreferences> getPreferences({CancelToken? cancelToken}) async =>
      prefs;

  @override
  Future<UserPreferences> updatePreferences(
    UpdatePreferencesRequest request, {
    CancelToken? cancelToken,
  }) async {
    updateCalls++;
    lastUpdate = request;
    final currentSettings = prefs.settingsData ?? const SettingsData();
    final reqSettings = request.settingsData;
    prefs = prefs.copyWith(
      theme: request.theme ?? prefs.theme,
      playbackQuality: request.playbackQuality ?? prefs.playbackQuality,
      settingsData: reqSettings == null
          ? currentSettings
          : currentSettings.copyWith(
              smartQueueEnabled: reqSettings.smartQueueEnabled,
              autoplaySimilar: reqSettings.autoplaySimilar,
              discoveryBalance: reqSettings.discoveryBalance,
              crossfadeSeconds: reqSettings.crossfadeSeconds,
              skipSilence: reqSettings.skipSilence,
              eqPreset: reqSettings.eqPreset,
              accentColor: reqSettings.accentColor,
              layoutDensity: reqSettings.layoutDensity,
              showLyrics: reqSettings.showLyrics,
              showVisualizers: reqSettings.showVisualizers,
              downloadQuality: reqSettings.downloadQuality,
              privateListeningMode: reqSettings.privateListeningMode,
              recordListeningHistory: reqSettings.recordListeningHistory,
              personalizeRecommendations:
                  reqSettings.personalizeRecommendations,
            ),
    );
    return prefs;
  }

  @override
  Future<UserPreferences> resetPreferences({CancelToken? cancelToken}) async {
    resetCalls++;
    prefs = const UserPreferences(
      theme: ThemePreference.system,
      playbackQuality: PlaybackQuality.auto,
      settingsData: SettingsData(accentColor: 'pink'),
    );
    return prefs;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubAuthApiService implements AuthApiService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late _FakeAccountRepository repo;
  late SettingsCubit settingsCubit;
  late AuthCubit authCubit;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('boycott_settings_test_');
    Hive.init(tempDir.path);
    final settingsBox = await Hive.openBox('settings');
    await settingsBox.put('darkMode', true);
    repo = _FakeAccountRepository();
    authCubit = AuthCubit(authApiService: _StubAuthApiService());
    authCubit.emit(
      AuthAuthenticated(
        user: UserProfile(
          id: 1,
          email: 'listener@example.com',
          displayName: 'Test Listener',
          dateJoined: DateTime.utc(2026, 1, 1),
        ),
      ),
    );
    settingsCubit = SettingsCubit(accountRepository: repo);
    await settingsCubit.loadPreferences();
  });

  tearDown(() async {
    await settingsCubit.close();
    await authCubit.close();
    await Hive.close().timeout(
      const Duration(seconds: 2),
      onTimeout: () => <void>[],
    );
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  Widget buildSubject({required PlatformCapabilities capabilities}) {
    return MultiBlocProvider(
      providers: [
        BlocProvider<ActiveColor>(create: (_) => ActiveColor()),
        BlocProvider<Apptheam>(create: (_) => Apptheam()),
      ],
      child: MaterialApp(
        home: SettingsPage(
          settingsCubit: settingsCubit,
          authCubit: authCubit,
          capabilities: capabilities,
        ),
      ),
    );
  }

  group('SettingsPage rendering & capability gating', () {
    testWidgets('renders account summary and disables native DSP on Web', (
      tester,
    ) async {
      await tester.pumpWidget(
        buildSubject(
          capabilities: PlatformCapabilities.forPlatform(AppTargetPlatform.web),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Settings & Preferences'), findsOneWidget);
      expect(find.text('Test Listener'), findsOneWidget);
      expect(find.text('listener@example.com'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Equalizer Preset'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      // Web capability badges should be displayed
      expect(find.text('Unavailable on Web'), findsNWidgets(2));
      expect(find.text('Native DSP unavailable on Web'), findsOneWidget);

      // Skip Silence switch on Web should have null onChanged (disabled)
      final skipSilenceTile = tester.widget<SwitchListTile>(
        find.widgetWithText(SwitchListTile, 'Skip Silence'),
      );
      expect(skipSilenceTile.onChanged, isNull);
    });

    testWidgets('enables Crossfade, Skip Silence, and Equalizer on Android', (
      tester,
    ) async {
      await tester.pumpWidget(
        buildSubject(
          capabilities: PlatformCapabilities.forPlatform(
            AppTargetPlatform.android,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Equalizer Preset'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      expect(find.text('Unavailable on Web'), findsNothing);
      expect(find.text('Native DSP unavailable on Web'), findsNothing);

      await tester.scrollUntilVisible(
        find.widgetWithText(SwitchListTile, 'Skip Silence'),
        -150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(
        find.widgetWithText(SwitchListTile, 'Skip Silence'),
      );
      await tester.pumpAndSettle();

      final skipSilenceTile = tester.widget<SwitchListTile>(
        find.widgetWithText(SwitchListTile, 'Skip Silence'),
      );
      expect(skipSilenceTile.onChanged, isNotNull);

      await tester.tap(find.widgetWithText(SwitchListTile, 'Skip Silence'));
      await tester.pumpAndSettle();

      expect(repo.updateCalls, 1);
      expect(repo.lastUpdate?.settingsData?.skipSilence, isTrue);
    });

    testWidgets('toggling Smart Queue and resetting preferences calls cubit', (
      tester,
    ) async {
      await tester.pumpWidget(
        buildSubject(
          capabilities: PlatformCapabilities.forPlatform(
            AppTargetPlatform.android,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Smart Queue'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(SwitchListTile, 'Smart Queue'));
      await tester.pumpAndSettle();

      expect(repo.lastUpdate?.settingsData?.smartQueueEnabled, isFalse);

      // Scroll to reset button
      await tester.scrollUntilVisible(
        find.text('Reset Preferences to Defaults'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Reset Preferences to Defaults'));
      await tester.pumpAndSettle();

      expect(find.text('Reset Preferences?'), findsOneWidget);
      await tester.tap(find.widgetWithText(ElevatedButton, 'Reset'));
      await tester.pumpAndSettle();

      expect(repo.resetCalls, 1);
    });
  });
}
