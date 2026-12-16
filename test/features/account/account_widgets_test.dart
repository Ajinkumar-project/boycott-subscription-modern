import 'dart:io';

import 'package:boycott_subscription/Bloc/bloc_model.dart';
import 'package:boycott_subscription/Ui/account_page.dart';
import 'package:boycott_subscription/core/constants/api_constants.dart';
import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/network/auth_api_service.dart';
import 'package:boycott_subscription/core/network/models/auth_models.dart';
import 'package:boycott_subscription/features/account/models/user_preferences.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_cubit.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_state.dart';
import 'package:dio/dio.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:material_ui/material_ui.dart';

class _FakeAuthApiService implements AuthApiService {
  UserProfile currentUser = UserProfile(
    id: 42,
    email: 'user@example.com',
    username: 'user42',
    displayName: 'Original Listener',
    dateJoined: DateTime.utc(2025, 6, 15),
  );

  int updateMeCalls = 0;
  int changePasswordCalls = 0;
  int logoutCalls = 0;

  @override
  Future<UserProfile> updateMe({
    String? email,
    String? displayName,
    String? avatarUrl,
    CancelToken? cancelToken,
  }) async {
    updateMeCalls++;
    currentUser = UserProfile(
      id: currentUser.id,
      email: email ?? currentUser.email,
      username: currentUser.username,
      displayName: displayName ?? currentUser.displayName,
      avatarUrl: avatarUrl ?? currentUser.avatarUrl,
      dateJoined: currentUser.dateJoined,
    );
    return currentUser;
  }

  @override
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
    CancelToken? cancelToken,
  }) async {
    changePasswordCalls++;
    if (currentPassword != 'Secret123!') {
      throw const ValidationFailure(
        message: 'Current password is incorrect.',
        code: ApiErrorCodes.invalidPassword,
        statusCode: 400,
      );
    }
  }

  @override
  Future<void> logout({CancelToken? cancelToken}) async {
    logoutCalls++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late _FakeAuthApiService authApi;
  late AuthCubit authCubit;
  bool rejectDelete = false;
  int deleteCalls = 0;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('boycott_account_test_');
    Hive.init(tempDir.path);
    await Hive.openBox('settings');
    authApi = _FakeAuthApiService();
    rejectDelete = false;
    deleteCalls = 0;
    authCubit = AuthCubit(
      authApiService: authApi,
      clearLocalSession: () async {},
      deleteAccountHandler: ({required password, cancelToken}) async {
        deleteCalls++;
        if (rejectDelete || password != 'Secret123!') {
          throw const ValidationFailure(
            message: 'Invalid password.',
            code: ApiErrorCodes.invalidPassword,
            statusCode: 400,
          );
        }
        return const DeleteAccountResponse(deleted: true);
      },
    );
    authCubit.emit(AuthAuthenticated(user: authApi.currentUser));
  });

  tearDown(() async {
    await authCubit.close();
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
      child: MaterialApp(home: AccountPage(authCubit: authCubit)),
    );
  }

  group('AccountPage profile, password, and deletion flows', () {
    testWidgets('renders signed-in profile and updates display name', (
      tester,
    ) async {
      await tester.pumpWidget(buildSubject());
      await tester.pumpAndSettle();

      expect(find.text('Original Listener'), findsOneWidget);
      expect(find.text('user@example.com'), findsOneWidget);
      expect(find.text('Member since 2025-06'), findsOneWidget);

      await tester.tap(find.text('Edit Profile'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextField, 'Display Name'),
        'Updated Listener',
      );
      await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
      await tester.pumpAndSettle();

      expect(authApi.updateMeCalls, 1);
      expect(find.text('Updated Listener'), findsOneWidget);
      expect(find.text('Profile updated successfully.'), findsOneWidget);
    });

    testWidgets('validates and submits Change Password dialog', (tester) async {
      await tester.pumpWidget(buildSubject());
      await tester.pumpAndSettle();

      await tester.tap(find.text('Change Password'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextField, 'Current Password'),
        'Secret123!',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'New Password'),
        'NewStrong123!',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Confirm New Password'),
        'NewStrong123!',
      );

      await tester.tap(find.widgetWithText(ElevatedButton, 'Update Password'));
      await tester.pumpAndSettle();

      expect(authApi.changePasswordCalls, 1);
      expect(find.text('Password changed successfully.'), findsOneWidget);
    });

    testWidgets(
      'delete account stays signed in on wrong password and signs out on valid password',
      (tester) async {
        await tester.pumpWidget(buildSubject());
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.widgetWithText(OutlinedButton, 'Delete Account'),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        // Attempt 1: Wrong password
        await tester.tap(find.widgetWithText(OutlinedButton, 'Delete Account'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.widgetWithText(TextField, 'Current Password'),
          'WrongPassword',
        );
        await tester.tap(
          find.widgetWithText(ElevatedButton, 'Permanently Delete'),
        );
        await tester.pumpAndSettle();

        expect(deleteCalls, 1);
        expect(authCubit.state, isA<AuthAuthenticated>());
        expect(find.text('Invalid password.'), findsOneWidget);

        // Attempt 2: Correct password
        await tester.tap(find.widgetWithText(OutlinedButton, 'Delete Account'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.widgetWithText(TextField, 'Current Password'),
          'Secret123!',
        );
        await tester.tap(
          find.widgetWithText(ElevatedButton, 'Permanently Delete'),
        );
        await tester.pumpAndSettle();

        expect(deleteCalls, 2);
        expect(authCubit.state, isA<AuthUnauthenticated>());
        expect(find.text('Not Signed In'), findsOneWidget);
      },
    );
  });
}
