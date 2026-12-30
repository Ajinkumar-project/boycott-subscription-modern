import 'dart:async';

import 'package:boycott_subscription/core/storage/preferences_storage.dart';
import 'package:boycott_subscription/features/settings/models/glass_appearance.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Reactive cubit managing local-first Liquid Glass appearance preferences.
class GlassAppearanceCubit extends Cubit<GlassAppearance> {
  GlassAppearanceCubit({PreferencesStorage? storage})
    : _storage = storage,
      super(
        storage != null
            ? GlassAppearance.tryDecode(
                storage.readString(GlassAppearance.storageKey),
              )
            : const GlassAppearance(),
      );

  final PreferencesStorage? _storage;

  void _update(GlassAppearance next) {
    if (next == state) {
      return;
    }
    emit(next);
    final storage = _storage;
    if (storage != null) {
      unawaited(storage.writeString(GlassAppearance.storageKey, next.encode()));
    }
  }

  void setTransparency(int percent) =>
      _update(state.copyWith(transparency: percent.clamp(0, 100)));

  void setBlurLevel(GlassBlurLevel level) =>
      _update(state.copyWith(blurLevel: level));

  void setReflections(bool enabled) =>
      _update(state.copyWith(reflections: enabled));

  void setBorders(bool enabled) => _update(state.copyWith(borders: enabled));

  void setShadows(bool enabled) => _update(state.copyWith(shadows: enabled));

  void setAdaptiveIntensity(bool enabled) =>
      _update(state.copyWith(adaptiveIntensity: enabled));

  void setReduceTransparency(bool enabled) =>
      _update(state.copyWith(reduceTransparency: enabled));

  void setUseSystemAccessibility(bool enabled) =>
      _update(state.copyWith(useSystemAccessibility: enabled));

  void setReduceMotion(bool enabled) =>
      _update(state.copyWith(reduceMotion: enabled));

  void reset() => _update(const GlassAppearance());
}
