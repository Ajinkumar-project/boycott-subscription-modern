import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

/// Reads a widget-tree dependency safely without throwing if absent.
T? maybeReadAuthDependency<T>(BuildContext context) {
  try {
    return context.read<T>();
  } catch (_) {
    return null;
  }
}

/// Extracts the first field-level validation message matching [candidateKeys].
String? extractAuthFieldError(AppFailure? failure, List<String> candidateKeys) {
  if (failure is! ValidationFailure || failure.details == null) {
    return null;
  }
  final details = failure.details!;
  for (final key in candidateKeys) {
    final value = details[key];
    final message = _firstValidationString(value);
    if (message != null) {
      return message;
    }
  }
  return null;
}

/// Extracts a banner-level failure message suitable for display above form
/// controls. Field-only validation errors without non-field details can still
/// provide a concise summary if no specific field keys matched.
String? extractAuthBannerError(
  AppFailure? failure, {
  Set<String> handledFieldKeys = const <String>{},
}) {
  if (failure == null) {
    return null;
  }
  if (failure is ValidationFailure && failure.details != null) {
    final details = failure.details!;
    final nonField =
        _firstValidationString(details['non_field_errors']) ??
        _firstValidationString(details['detail']);
    if (nonField != null) {
      return nonField;
    }
    final hasOnlyHandledFieldErrors = details.keys.every(
      handledFieldKeys.contains,
    );
    if (hasOnlyHandledFieldErrors) {
      return null;
    }
  }
  return failure.message;
}

String? _firstValidationString(dynamic raw) {
  if (raw is String && raw.trim().isNotEmpty) {
    return raw.trim();
  }
  if (raw is Iterable) {
    for (final item in raw) {
      final candidate = item?.toString().trim() ?? '';
      if (candidate.isNotEmpty) {
        return candidate;
      }
    }
  }
  return null;
}

/// Formats remaining rate-limit seconds into a human-friendly message.
String formatRateLimitMessage(int remainingSeconds, String baseMessage) {
  if (remainingSeconds <= 0) {
    return baseMessage;
  }
  return '$baseMessage Retry available in ${remainingSeconds}s.';
}

/// Error banner shown for authentication failures and throttle cooldowns.
class AuthErrorBanner extends StatelessWidget {
  const AuthErrorBanner({
    super.key,
    required this.message,
    required this.isDark,
  });

  final String message;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      child: Container(
        key: const ValueKey('auth_error_banner'),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: isDark
              ? Colors.redAccent.withValues(alpha: 0.16)
              : Colors.red.shade50,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.redAccent.withValues(alpha: 0.6)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.error_outline, color: Colors.redAccent, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: TextStyle(
                  color: isDark ? Colors.red.shade200 : Colors.red.shade900,
                  fontSize: 13,
                  height: 1.35,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
