import 'package:boycott_subscription/core/constants/api_constants.dart';
import 'package:boycott_subscription/core/network/api_client.dart';
import 'package:boycott_subscription/core/network/auth_api_service.dart';
import 'package:boycott_subscription/core/network/models/auth_models.dart';
import 'package:boycott_subscription/core/network/models/catalog_models.dart';
import 'package:boycott_subscription/features/account/models/user_preferences.dart';
import 'package:dio/dio.dart';

/// Repository contract for `/api/auth/me/`, `/api/auth/preferences/`,
/// `/api/auth/change-password/`, and `/api/auth/support/report/`.
abstract interface class AccountRepository {
  Future<UserProfile> getMe({CancelToken? cancelToken});

  Future<UserProfile> updateMe({
    String? email,
    String? displayName,
    String? avatarUrl,
    CancelToken? cancelToken,
  });

  Future<DeleteAccountResponse> deleteAccount({
    required String password,
    CancelToken? cancelToken,
  });

  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
    CancelToken? cancelToken,
  });

  Future<UserPreferences> getPreferences({CancelToken? cancelToken});

  Future<UserPreferences> updatePreferences(
    UpdatePreferencesRequest request, {
    CancelToken? cancelToken,
  });

  Future<UserPreferences> resetPreferences({CancelToken? cancelToken});

  Future<SupportReportResponse> submitSupportReport(
    SupportReportRequest request, {
    CancelToken? cancelToken,
  });
}

/// Django REST implementation of [AccountRepository], delegating shared auth
/// profile operations directly to Phase 3.3's [AuthApiService].
class BackendAccountRepository implements AccountRepository {
  BackendAccountRepository({
    required ApiClient apiClient,
    required AuthApiService authApiService,
  }) : _apiClient = apiClient,
       _authApiService = authApiService;

  final ApiClient _apiClient;
  final AuthApiService _authApiService;

  @override
  Future<UserProfile> getMe({CancelToken? cancelToken}) =>
      _authApiService.getMe(cancelToken: cancelToken);

  @override
  Future<UserProfile> updateMe({
    String? email,
    String? displayName,
    String? avatarUrl,
    CancelToken? cancelToken,
  }) => _authApiService.updateMe(
    email: email,
    displayName: displayName,
    avatarUrl: avatarUrl,
    cancelToken: cancelToken,
  );

  @override
  Future<DeleteAccountResponse> deleteAccount({
    required String password,
    CancelToken? cancelToken,
  }) async {
    final response = await _apiClient.delete<DeleteAccountResponse>(
      ApiEndpoints.authMe,
      data: <String, dynamic>{'password': password},
      cancelToken: cancelToken,
      decoder: (json) => DeleteAccountResponse.fromJson(
        JsonParsers.requireMap(json, context: 'deleteAccount'),
      ),
    );
    await _apiClient.refreshCoordinator.clearLocalSession();
    return response.data;
  }

  @override
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
    CancelToken? cancelToken,
  }) => _authApiService.changePassword(
    currentPassword: currentPassword,
    newPassword: newPassword,
    cancelToken: cancelToken,
  );

  @override
  Future<UserPreferences> getPreferences({CancelToken? cancelToken}) async {
    final response = await _apiClient.get<UserPreferences>(
      ApiEndpoints.authPreferences,
      cancelToken: cancelToken,
      decoder: (json) => UserPreferences.fromJson(
        JsonParsers.requireMap(json, context: 'preferences'),
      ),
    );
    return response.data;
  }

  @override
  Future<UserPreferences> updatePreferences(
    UpdatePreferencesRequest request, {
    CancelToken? cancelToken,
  }) async {
    final response = await _apiClient.patch<UserPreferences>(
      ApiEndpoints.authPreferences,
      data: request.toJson(),
      cancelToken: cancelToken,
      decoder: (json) => UserPreferences.fromJson(
        JsonParsers.requireMap(json, context: 'preferences'),
      ),
    );
    return response.data;
  }

  @override
  Future<UserPreferences> resetPreferences({CancelToken? cancelToken}) async {
    final response = await _apiClient.post<UserPreferences>(
      ApiEndpoints.authPreferencesReset,
      cancelToken: cancelToken,
      decoder: (json) => UserPreferences.fromJson(
        JsonParsers.requireMap(json, context: 'preferencesReset'),
      ),
    );
    return response.data;
  }

  @override
  Future<SupportReportResponse> submitSupportReport(
    SupportReportRequest request, {
    CancelToken? cancelToken,
  }) async {
    final response = await _apiClient.post<SupportReportResponse>(
      ApiEndpoints.authSupportReport,
      data: request.toJson(),
      cancelToken: cancelToken,
      decoder: (json) => SupportReportResponse.fromJson(
        JsonParsers.requireMap(json, context: 'supportReport'),
      ),
    );
    return response.data;
  }
}
