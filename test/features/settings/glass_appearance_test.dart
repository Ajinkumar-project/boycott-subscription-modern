import 'package:boycott_subscription/core/storage/preferences_storage.dart';
import 'package:boycott_subscription/features/settings/cubit/glass_appearance_cubit.dart';
import 'package:boycott_subscription/features/settings/models/glass_appearance.dart';
import 'package:flutter_test/flutter_test.dart';

class _InMemoryPrefs implements PreferencesStorage {
  final Map<String, Object?> _data = <String, Object?>{};

  @override
  bool readBool(String key, {bool defaultValue = false}) =>
      _data[key] is bool ? _data[key] as bool : defaultValue;

  @override
  int readInt(String key, {int defaultValue = 0}) =>
      _data[key] is int ? _data[key] as int : defaultValue;

  @override
  String? readString(String key) => _data[key] as String?;

  @override
  Future<void> writeBool(String key, bool value) async {
    _data[key] = value;
  }

  @override
  Future<void> writeInt(String key, int value) async {
    _data[key] = value;
  }

  @override
  Future<void> writeString(String key, String value) async {
    _data[key] = value;
  }

  @override
  Future<void> remove(String key) async {
    _data.remove(key);
  }

  @override
  Future<void> clear() async {
    _data.clear();
  }
}

void main() {
  group('GlassAppearance', () {
    test('defaults and clamping remain within safe bounds', () {
      const defaults = GlassAppearance();
      expect(defaults.transparency, 50);
      expect(defaults.blurLevel, GlassBlurLevel.medium);
      expect(defaults.reflections, isTrue);
      expect(defaults.borders, isTrue);
      expect(defaults.shadows, isTrue);
      expect(defaults.adaptiveIntensity, isTrue);
      expect(defaults.reduceTransparency, isFalse);
      expect(defaults.useSystemAccessibility, isTrue);
      expect(defaults.reduceMotion, isFalse);

      expect(defaults.copyWith(transparency: 250).transparency, 100);
      expect(defaults.copyWith(transparency: -20).transparency, 0);
    });

    test('JSON round-trip preserves all fields', () {
      const custom = GlassAppearance(
        transparency: 75,
        blurLevel: GlassBlurLevel.high,
        reflections: false,
        borders: true,
        shadows: false,
        adaptiveIntensity: false,
        reduceTransparency: true,
        useSystemAccessibility: false,
        reduceMotion: true,
      );

      final decoded = GlassAppearance.tryDecode(custom.encode());
      expect(decoded, equals(custom));
    });

    test(
      'adaptive contrast guardrails prevent unreadable overlays at 100%',
      () {
        const maxTrans = GlassAppearance(
          transparency: 100,
          adaptiveIntensity: true,
        );
        expect(
          maxTrans.surfaceOpacityFor(GlassSurfaceRole.dialog, isDark: true),
          greaterThanOrEqualTo(0.72),
        );
        expect(
          maxTrans.surfaceOpacityFor(
            GlassSurfaceRole.navigation,
            isDark: false,
          ),
          greaterThanOrEqualTo(0.72),
        );
        expect(
          maxTrans.surfaceOpacityFor(GlassSurfaceRole.card, isDark: true),
          greaterThanOrEqualTo(0.14),
        );
      },
    );

    test('resolveEffective applies system accessibility when enabled', () {
      const prefs = GlassAppearance(
        transparency: 80,
        blurLevel: GlassBlurLevel.high,
        useSystemAccessibility: true,
      );

      final effective = prefs.resolveEffective(
        systemHighContrast: true,
        systemDisableAnimations: true,
      );
      expect(effective.reduceTransparency, isTrue);
      expect(effective.blurLevel, GlassBlurLevel.none);
      expect(effective.effectiveBlurSigma(), 0.0);
      expect(effective.reflections, isFalse);
      expect(effective.shadows, isFalse);
      expect(effective.borders, isTrue);
      expect(effective.shouldAnimate, isFalse);

      final ignoringSystem = prefs
          .copyWith(useSystemAccessibility: false)
          .resolveEffective(
            systemHighContrast: true,
            systemDisableAnimations: true,
          );
      expect(ignoringSystem.reduceTransparency, isFalse);
      expect(ignoringSystem.blurLevel, GlassBlurLevel.high);
      expect(ignoringSystem.shouldAnimate, isTrue);
    });
  });

  group('GlassAppearanceCubit', () {
    test('persists updates and restores from PreferencesStorage', () async {
      final storage = _InMemoryPrefs();
      final cubit = GlassAppearanceCubit(storage: storage);

      cubit.setTransparency(85);
      cubit.setBlurLevel(GlassBlurLevel.low);
      cubit.setReflections(false);
      cubit.setReduceMotion(true);
      await Future<void>.delayed(Duration.zero);

      final restored = GlassAppearanceCubit(storage: storage);
      expect(restored.state.transparency, 85);
      expect(restored.state.blurLevel, GlassBlurLevel.low);
      expect(restored.state.reflections, isFalse);
      expect(restored.state.reduceMotion, isTrue);

      restored.reset();
      expect(restored.state, equals(const GlassAppearance()));

      await cubit.close();
      await restored.close();
    });
  });
}
