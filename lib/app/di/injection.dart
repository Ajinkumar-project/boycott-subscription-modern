import 'dart:async';

import 'package:boycott_subscription/Downloads/song_pipeline_service.dart';
import 'package:boycott_subscription/core/config/app_config.dart';
import 'package:boycott_subscription/core/network/api_client.dart';
import 'package:boycott_subscription/core/network/auth_api_service.dart';
import 'package:boycott_subscription/core/network/auth_refresh_coordinator.dart';
import 'package:boycott_subscription/core/platform/platform_capabilities.dart';
import 'package:boycott_subscription/core/storage/auth_credential_storage_factory.dart';
import 'package:boycott_subscription/core/storage/auth_session_storage.dart';
import 'package:boycott_subscription/core/storage/preferences_storage.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_cubit.dart';
import 'package:dio/dio.dart';
import 'package:just_audio/just_audio.dart';

/// Application-wide dependency-injection locator instance.
final ServiceLocator sl = ServiceLocator.instance;

/// Lightweight, zero-dependency typed service locator.
///
/// Evaluated as a temporary zero-lockfile-drift entry point until Phase 3.2
/// or a subsequent phase switches to `get_it` if needed.
class ServiceLocator {
  ServiceLocator._();

  static final ServiceLocator instance = ServiceLocator._();

  final Map<Type, _Registration<dynamic>> _registrations = {};

  bool isRegistered<T extends Object>() => _registrations.containsKey(T);

  void registerSingleton<T extends Object>(
    T instance, {
    FutureOr<void> Function(T instance)? onDispose,
  }) {
    _assertNotRegistered<T>();
    _registrations[T] = _SingletonRegistration<T>(
      instance,
      onDispose: onDispose,
    );
  }

  void registerLazySingleton<T extends Object>(
    T Function() factory, {
    FutureOr<void> Function(T instance)? onDispose,
  }) {
    _assertNotRegistered<T>();
    _registrations[T] = _LazySingletonRegistration<T>(
      factory,
      onDispose: onDispose,
    );
  }

  void registerFactory<T extends Object>(T Function() factory) {
    _assertNotRegistered<T>();
    _registrations[T] = _FactoryRegistration<T>(factory);
  }

  T get<T extends Object>() {
    final registration = _registrations[T];
    if (registration == null) {
      throw StateError(
        'Dependency of type $T is not registered in ServiceLocator. '
        'Ensure configureDependencies() was called before resolving $T.',
      );
    }
    return registration.resolve() as T;
  }

  T call<T extends Object>() => get<T>();

  Future<void> reset() async {
    final values = _registrations.values.toList().reversed;
    _registrations.clear();
    for (final registration in values) {
      await registration.dispose();
    }
  }

  void _assertNotRegistered<T extends Object>() {
    if (_registrations.containsKey(T)) {
      throw StateError('Dependency of type $T is already registered.');
    }
  }
}

sealed class _Registration<T extends Object> {
  T resolve();
  FutureOr<void> dispose() {}
}

final class _SingletonRegistration<T extends Object> extends _Registration<T> {
  _SingletonRegistration(this._instance, {this.onDispose});

  final T _instance;
  final FutureOr<void> Function(T instance)? onDispose;

  @override
  T resolve() => _instance;

  @override
  FutureOr<void> dispose() => onDispose?.call(_instance);
}

final class _LazySingletonRegistration<T extends Object>
    extends _Registration<T> {
  _LazySingletonRegistration(this._factory, {this.onDispose});

  final T Function() _factory;
  final FutureOr<void> Function(T instance)? onDispose;
  T? _instance;

  @override
  T resolve() => _instance ??= _factory();

  @override
  FutureOr<void> dispose() {
    final instance = _instance;
    _instance = null;
    if (instance != null) {
      return onDispose?.call(instance);
    }
    return null;
  }
}

final class _FactoryRegistration<T extends Object> extends _Registration<T> {
  _FactoryRegistration(this._factory);

  final T Function() _factory;

  @override
  T resolve() => _factory();
}

/// Registers all core foundation dependencies, networking services, and
/// existing runtime services outside widgets before `runApp`.
Future<void> configureDependencies({
  required AppConfig config,
  PlatformCapabilities? capabilities,
  AccessTokenStore? accessTokenStore,
  AuthCredentialStorage? authCredentialStorage,
  HttpClientAdapter? httpClientAdapter,
  ApiClient? apiClient,
  AuthApiService? authApiService,
  AuthCubit? authCubit,
  PreferencesStorage? preferencesStorage,
  AudioPlayer? audioPlayer,
  SongPipelineService? songPipelineService,
}) async {
  await sl.reset();

  final resolvedCapabilities = capabilities ?? PlatformCapabilities.current();
  final resolvedAccessTokenStore =
      accessTokenStore ?? InMemoryAccessTokenStore();
  final resolvedCredentialStorage =
      authCredentialStorage ??
      createAuthCredentialStorage(resolvedCapabilities);

  sl.registerSingleton<AppConfig>(config);
  sl.registerSingleton<PlatformCapabilities>(resolvedCapabilities);
  sl.registerSingleton<AccessTokenStore>(resolvedAccessTokenStore);
  sl.registerSingleton<AuthCredentialStorage>(resolvedCredentialStorage);

  final resolvedApiClient =
      apiClient ??
      ApiClient(
        config: config,
        capabilities: resolvedCapabilities,
        accessTokenStore: resolvedAccessTokenStore,
        credentialStorage: resolvedCredentialStorage,
        httpClientAdapter: httpClientAdapter,
      );
  sl.registerSingleton<ApiClient>(
    resolvedApiClient,
    onDispose: (client) => client.close(),
  );
  sl.registerSingleton<AuthRefreshCoordinator>(
    resolvedApiClient.refreshCoordinator,
  );
  final resolvedAuthApiService =
      authApiService ?? AuthApiService(apiClient: resolvedApiClient);
  sl.registerSingleton<AuthApiService>(resolvedAuthApiService);
  sl.registerSingleton<AuthCubit>(
    authCubit ??
        AuthCubit(
          authApiService: resolvedAuthApiService,
          clearLocalSession:
              resolvedApiClient.refreshCoordinator.clearLocalSession,
        ),
    onDispose: (cubit) => cubit.close(),
  );

  if (preferencesStorage != null) {
    sl.registerSingleton<PreferencesStorage>(preferencesStorage);
  }

  if (audioPlayer != null) {
    sl.registerSingleton<AudioPlayer>(audioPlayer);
  } else {
    sl.registerLazySingleton<AudioPlayer>(
      AudioPlayer.new,
      onDispose: (player) => player.dispose(),
    );
  }

  if (songPipelineService != null) {
    sl.registerSingleton<SongPipelineService>(songPipelineService);
  } else {
    sl.registerLazySingleton<SongPipelineService>(SongPipelineService.new);
  }
}
