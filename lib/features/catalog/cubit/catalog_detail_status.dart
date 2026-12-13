import 'package:boycott_subscription/core/errors/app_failure.dart';

/// Shared lifecycle states across song, album, artist, and provider playlist
/// detail Cubits.
enum CatalogDetailStatus {
  initial,
  loading,
  loaded,
  empty,
  unavailable,
  offline,
  unauthenticated,
  error,
}

/// Maps typed [AppFailure] subtypes to the appropriate [CatalogDetailStatus].
CatalogDetailStatus mapFailureToCatalogDetailStatus(AppFailure failure) {
  if (failure is NotFoundFailure) {
    return CatalogDetailStatus.unavailable;
  }
  if (failure is AuthenticationFailure) {
    return CatalogDetailStatus.unauthenticated;
  }
  if (failure is NetworkFailure) {
    return CatalogDetailStatus.offline;
  }
  return CatalogDetailStatus.error;
}
