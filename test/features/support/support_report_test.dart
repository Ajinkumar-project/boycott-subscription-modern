import 'dart:io';

import 'package:boycott_subscription/Bloc/bloc_model.dart';
import 'package:boycott_subscription/Ui/support_report_page.dart';
import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/features/account/models/user_preferences.dart';
import 'package:boycott_subscription/features/account/repositories/account_repository.dart';
import 'package:boycott_subscription/features/settings/cubit/settings_cubit.dart';
import 'package:dio/dio.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:material_ui/material_ui.dart';

class _FakeSupportRepository implements AccountRepository {
  bool failWithRateLimit = false;
  int submitCalls = 0;
  SupportReportRequest? lastRequest;

  @override
  Future<SupportReportResponse> submitSupportReport(
    SupportReportRequest request, {
    CancelToken? cancelToken,
  }) async {
    submitCalls++;
    lastRequest = request;
    if (failWithRateLimit) {
      throw const ServerFailure(
        message: 'Too many requests. Please wait before submitting again.',
        statusCode: 429,
        code: 'RATE_LIMIT_EXCEEDED',
      );
    }
    return const SupportReportResponse(
      submitted: true,
      referenceId: 'BS-4A91F2C0',
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late _FakeSupportRepository repo;
  late SettingsCubit settingsCubit;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('boycott_support_test_');
    Hive.init(tempDir.path);
    await Hive.openBox('settings');
    repo = _FakeSupportRepository();
    settingsCubit = SettingsCubit(accountRepository: repo);
  });

  tearDown(() async {
    await settingsCubit.close();
    await Hive.close();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  Widget buildSubject() {
    return MultiBlocProvider(
      providers: [
        BlocProvider<ActiveColor>(create: (_) => ActiveColor()),
        BlocProvider<Apptheam>(create: (_) => Apptheam()),
      ],
      child: MaterialApp(home: SupportReportPage(settingsCubit: settingsCubit)),
    );
  }

  group('SupportReportPage validation and submission', () {
    testWidgets('validates required subject and minimum message length', (
      tester,
    ) async {
      await tester.pumpWidget(buildSubject());
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Submit Report'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Submit Report'));
      await tester.pumpAndSettle();

      expect(find.text('Subject is required.'), findsOneWidget);
      expect(find.text('Message is required.'), findsOneWidget);
      expect(repo.submitCalls, 0);

      await tester.enterText(
        find.byType(TextFormField).at(0),
        'Playback skips',
      );
      await tester.enterText(find.byType(TextFormField).at(1), 'short');

      await tester.scrollUntilVisible(
        find.text('Submit Report'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Submit Report'));
      await tester.pumpAndSettle();

      expect(
        find.text('Please provide at least 10 characters.'),
        findsOneWidget,
      );
      expect(repo.submitCalls, 0);
    });

    testWidgets('submits report and displays reference ID confirmation card', (
      tester,
    ) async {
      await tester.pumpWidget(buildSubject());
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byType(TextFormField).at(0),
        'Offline cache refresh bug',
      );
      await tester.enterText(
        find.byType(TextFormField).at(1),
        'Downloaded songs do not display artwork when offline on desktop.',
      );
      await tester.enterText(
        find.byType(TextFormField).at(2),
        'reporter@example.com',
      );

      await tester.scrollUntilVisible(
        find.text('Submit Report'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Submit Report'));
      await tester.pumpAndSettle();

      expect(repo.submitCalls, 1);
      expect(repo.lastRequest?.category, SupportReportCategory.bug);
      expect(repo.lastRequest?.subject, 'Offline cache refresh bug');
      expect(repo.lastRequest?.contactEmail, 'reporter@example.com');

      expect(find.text('Report Submitted!'), findsOneWidget);
      expect(find.text('BS-4A91F2C0'), findsOneWidget);
    });

    testWidgets('surfaces rate-limiting error cleanly via SnackBar', (
      tester,
    ) async {
      repo.failWithRateLimit = true;
      await tester.pumpWidget(buildSubject());
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byType(TextFormField).at(0),
        'Frequent feedback',
      );
      await tester.enterText(
        find.byType(TextFormField).at(1),
        'Trying to submit another report immediately after the previous one.',
      );

      await tester.scrollUntilVisible(
        find.text('Submit Report'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Submit Report'));
      await tester.pumpAndSettle();

      expect(repo.submitCalls, 1);
      expect(
        find.text('Too many requests. Please wait before submitting again.'),
        findsOneWidget,
      );
      expect(find.text('Report Submitted!'), findsNothing);
    });
  });
}
