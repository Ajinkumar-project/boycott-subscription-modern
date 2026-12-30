import 'package:boycott_subscription/Ui/adaptive_shell.dart';
import 'package:boycott_subscription/Ui/glass_components.dart';
import 'package:boycott_subscription/Ui/glass_surface.dart';
import 'package:boycott_subscription/Ui/server_connection_page.dart';
import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/features/health/models/health_status.dart';
import 'package:boycott_subscription/features/health/repositories/health_repository.dart';
import 'package:boycott_subscription/features/settings/cubit/glass_appearance_cubit.dart';
import 'package:boycott_subscription/features/settings/models/glass_appearance.dart';
import 'package:dio/dio.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _FakeHealthRepository implements HealthRepository {
  _FakeHealthRepository(this._handler);

  final Future<HealthStatus> Function() _handler;

  @override
  Future<HealthStatus> checkHealth({CancelToken? cancelToken}) => _handler();
}

void main() {
  testWidgets('ServerConnectionPage transitions to connected when healthy', (
    WidgetTester tester,
  ) async {
    var connected = false;
    final repo = _FakeHealthRepository(
      () async => const HealthStatus(status: 'ok', database: 'connected'),
    );

    await tester.pumpWidget(
      BlocProvider<GlassAppearanceCubit>(
        create: (_) => GlassAppearanceCubit(),
        child: MaterialApp(
          theme: GlassTheme.build(
            brightness: Brightness.dark,
            accentColor: Colors.pinkAccent,
          ),
          home: ServerConnectionPage(
            healthRepository: repo,
            maxWait: const Duration(seconds: 5),
            pollInterval: const Duration(milliseconds: 20),
            onConnected: () => connected = true,
          ),
        ),
      ),
    );

    await tester.pump(const Duration(milliseconds: 900));
    expect(connected, isTrue);
    expect(find.text('Ready to play'), findsOneWidget);
  });

  testWidgets(
    'ServerConnectionPage shows network error, Retry, and Offline Library action',
    (WidgetTester tester) async {
      var offlineOpened = false;
      var attempts = 0;
      final repo = _FakeHealthRepository(() async {
        attempts++;
        throw const NetworkFailure(message: 'No internet connection detected.');
      });

      await tester.pumpWidget(
        BlocProvider<GlassAppearanceCubit>(
          create: (_) => GlassAppearanceCubit(),
          child: MaterialApp(
            theme: GlassTheme.build(
              brightness: Brightness.dark,
              accentColor: Colors.pinkAccent,
            ),
            home: ServerConnectionPage(
              healthRepository: repo,
              maxWait: const Duration(seconds: 5),
              pollInterval: const Duration(milliseconds: 20),
              onConnected: () {},
              onOpenOfflineLibrary: () => offlineOpened = true,
            ),
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('No network connection'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('connection_retry_button')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('connection_offline_button')));
      expect(offlineOpened, isTrue);

      await tester.tap(find.byKey(const ValueKey('connection_retry_button')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(attempts, greaterThanOrEqualTo(2));
    },
  );

  testWidgets('GlassAppearancePreviewCard displays live transparency summary', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: GlassTheme.build(
          brightness: Brightness.dark,
          accentColor: Colors.cyanAccent,
        ),
        home: const Scaffold(
          body: Center(
            child: GlassAppearancePreviewCard(
              appearance: GlassAppearance(
                transparency: 70,
                blurLevel: GlassBlurLevel.high,
              ),
              accentColor: Colors.cyanAccent,
              isDark: true,
            ),
          ),
        ),
      ),
    );

    expect(find.text('Liquid Glass Preview'), findsOneWidget);
    expect(find.text('70% · High blur'), findsOneWidget);
  });

  testWidgets('GlassBottomNavBar and GlassDesktopSidebar switch destinations', (
    WidgetTester tester,
  ) async {
    AdaptiveNavDestination? selected;
    var collapsed = false;

    await tester.pumpWidget(
      MaterialApp(
        theme: GlassTheme.build(
          brightness: Brightness.dark,
          accentColor: Colors.pinkAccent,
        ),
        home: Scaffold(
          body: Row(
            children: [
              GlassDesktopSidebar(
                selected: AdaptiveNavDestination.home,
                collapsed: collapsed,
                onToggleCollapse: () => collapsed = !collapsed,
                accentColor: Colors.pinkAccent,
                isDark: true,
                onSelected: (dest) => selected = dest,
              ),
              Expanded(
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: GlassBottomNavBar(
                    selected: AdaptiveNavDestination.home,
                    accentColor: Colors.pinkAccent,
                    isDark: true,
                    onSelected: (dest) => selected = dest,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    await tester.tap(find.text('Search').first);
    expect(selected, AdaptiveNavDestination.search);

    await tester.tap(find.byTooltip('Collapse sidebar'));
    expect(collapsed, isTrue);
  });
}
