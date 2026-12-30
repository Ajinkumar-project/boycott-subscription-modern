import 'dart:convert';

/// User-selectable backdrop blur intensity preset for Liquid Glass surfaces.
enum GlassBlurLevel {
  none('none', 'None', 0.0),
  low('low', 'Low', 8.0),
  medium('medium', 'Medium', 18.0),
  high('high', 'High', 30.0);

  const GlassBlurLevel(this.wireValue, this.label, this.sigma);

  final String wireValue;
  final String label;
  final double sigma;

  static GlassBlurLevel fromWire(String? value) {
    final normalized = value?.trim().toLowerCase();
    for (final candidate in GlassBlurLevel.values) {
      if (candidate.wireValue == normalized) {
        return candidate;
      }
    }
    return GlassBlurLevel.medium;
  }
}

/// Semantic surface role used by adaptive glass intensity guardrails so
/// interactive overlays and navigation bars always remain legible.
enum GlassSurfaceRole {
  card,
  navigation,
  player,
  dialog,
  sheet,
  settingsPanel,
  control,
}

/// Local-first configurable appearance model driving every Liquid Glass widget.
class GlassAppearance {
  const GlassAppearance({
    this.transparency = 50,
    this.blurLevel = GlassBlurLevel.medium,
    this.reflections = true,
    this.borders = true,
    this.shadows = true,
    this.adaptiveIntensity = true,
    this.reduceTransparency = false,
    this.useSystemAccessibility = true,
    this.reduceMotion = false,
  });

  static const String storageKey = 'glass_appearance_v1';

  /// 0 = nearly opaque, 50 = balanced glass, 100 = maximum supported translucency.
  final int transparency;
  final GlassBlurLevel blurLevel;
  final bool reflections;
  final bool borders;
  final bool shadows;
  final bool adaptiveIntensity;
  final bool reduceTransparency;
  final bool useSystemAccessibility;
  final bool reduceMotion;

  GlassAppearance copyWith({
    int? transparency,
    GlassBlurLevel? blurLevel,
    bool? reflections,
    bool? borders,
    bool? shadows,
    bool? adaptiveIntensity,
    bool? reduceTransparency,
    bool? useSystemAccessibility,
    bool? reduceMotion,
  }) {
    return GlassAppearance(
      transparency: (transparency ?? this.transparency).clamp(0, 100),
      blurLevel: blurLevel ?? this.blurLevel,
      reflections: reflections ?? this.reflections,
      borders: borders ?? this.borders,
      shadows: shadows ?? this.shadows,
      adaptiveIntensity: adaptiveIntensity ?? this.adaptiveIntensity,
      reduceTransparency: reduceTransparency ?? this.reduceTransparency,
      useSystemAccessibility:
          useSystemAccessibility ?? this.useSystemAccessibility,
      reduceMotion: reduceMotion ?? this.reduceMotion,
    );
  }

  /// Resolves effective preferences after merging optional OS accessibility signals.
  GlassAppearance resolveEffective({
    bool systemHighContrast = false,
    bool systemDisableAnimations = false,
  }) {
    final effectiveReduceTransparency =
        reduceTransparency || (useSystemAccessibility && systemHighContrast);
    final effectiveReduceMotion =
        reduceMotion || (useSystemAccessibility && systemDisableAnimations);
    return GlassAppearance(
      transparency: effectiveReduceTransparency
          ? 0
          : transparency.clamp(0, 100),
      blurLevel: effectiveReduceTransparency ? GlassBlurLevel.none : blurLevel,
      reflections: effectiveReduceTransparency ? false : reflections,
      borders: borders || systemHighContrast,
      shadows: effectiveReduceTransparency ? false : shadows,
      adaptiveIntensity: adaptiveIntensity,
      reduceTransparency: effectiveReduceTransparency,
      useSystemAccessibility: useSystemAccessibility,
      reduceMotion: effectiveReduceMotion,
    );
  }

  /// Computes backdrop blur sigma scaled by surface role and user preset.
  double effectiveBlurSigma({double requestedBlur = 22}) {
    if (reduceTransparency || blurLevel == GlassBlurLevel.none) {
      return 0.0;
    }
    final ratio = (requestedBlur / 22.0).clamp(0.6, 1.35);
    return (blurLevel.sigma * ratio).clamp(0.0, 36.0);
  }

  /// Computes foreground tint opacity `[0.0 .. 1.0]` with contrast guardrails.
  double surfaceOpacityFor(
    GlassSurfaceRole role, {
    required bool isDark,
    bool strong = false,
  }) {
    if (reduceTransparency) {
      return isDark ? 0.96 : 0.98;
    }

    final t = (transparency.clamp(0, 100)) / 100.0;
    // Lower transparency => higher opacity. Keep readable floor at 100%.
    final minOpacity = switch (role) {
      GlassSurfaceRole.dialog => isDark ? 0.72 : 0.84,
      GlassSurfaceRole.sheet => isDark ? 0.68 : 0.82,
      GlassSurfaceRole.navigation => isDark ? 0.54 : 0.72,
      GlassSurfaceRole.player => isDark ? 0.28 : 0.54,
      GlassSurfaceRole.settingsPanel => isDark ? 0.22 : 0.50,
      GlassSurfaceRole.card => isDark ? 0.14 : 0.40,
      GlassSurfaceRole.control => isDark ? 0.16 : 0.42,
    };

    final maxOpacity = isDark ? 0.78 : 0.90;
    final guardedMin = adaptiveIntensity ? minOpacity : (isDark ? 0.08 : 0.26);
    final base = maxOpacity - (t * (maxOpacity - guardedMin));
    final strongBoost = strong ? 0.06 : 0.0;
    return (base + strongBoost).clamp(0.06, 0.96);
  }

  /// Returns border alpha honoring [borders] and [reduceTransparency].
  double borderOpacity({required bool isDark, bool strong = false}) {
    if (!borders) return 0.0;
    if (reduceTransparency) return isDark ? 0.24 : 0.18;
    if (isDark) return strong ? 0.32 : 0.20;
    return strong ? 0.82 : 0.62;
  }

  bool get shouldAnimate => !reduceMotion;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'transparency': transparency.clamp(0, 100),
    'blur_level': blurLevel.wireValue,
    'reflections': reflections,
    'borders': borders,
    'shadows': shadows,
    'adaptive_intensity': adaptiveIntensity,
    'reduce_transparency': reduceTransparency,
    'use_system_accessibility': useSystemAccessibility,
    'reduce_motion': reduceMotion,
  };

  factory GlassAppearance.fromJson(Map<String, dynamic> json) {
    final rawTransparency = json['transparency'];
    final parsedTransparency = rawTransparency is num
        ? rawTransparency.round().clamp(0, 100)
        : 50;
    return GlassAppearance(
      transparency: parsedTransparency,
      blurLevel: GlassBlurLevel.fromWire(json['blur_level'] as String?),
      reflections: json['reflections'] is bool
          ? json['reflections'] as bool
          : true,
      borders: json['borders'] is bool ? json['borders'] as bool : true,
      shadows: json['shadows'] is bool ? json['shadows'] as bool : true,
      adaptiveIntensity: json['adaptive_intensity'] is bool
          ? json['adaptive_intensity'] as bool
          : true,
      reduceTransparency: json['reduce_transparency'] is bool
          ? json['reduce_transparency'] as bool
          : false,
      useSystemAccessibility: json['use_system_accessibility'] is bool
          ? json['use_system_accessibility'] as bool
          : true,
      reduceMotion: json['reduce_motion'] is bool
          ? json['reduce_motion'] as bool
          : false,
    );
  }

  String encode() => jsonEncode(toJson());

  static GlassAppearance tryDecode(String? raw) {
    if (raw == null || raw.trim().isEmpty) {
      return const GlassAppearance();
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return GlassAppearance.fromJson(decoded);
      }
    } catch (_) {}
    return const GlassAppearance();
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is GlassAppearance &&
        other.transparency == transparency &&
        other.blurLevel == blurLevel &&
        other.reflections == reflections &&
        other.borders == borders &&
        other.shadows == shadows &&
        other.adaptiveIntensity == adaptiveIntensity &&
        other.reduceTransparency == reduceTransparency &&
        other.useSystemAccessibility == useSystemAccessibility &&
        other.reduceMotion == reduceMotion;
  }

  @override
  int get hashCode => Object.hash(
    transparency,
    blurLevel,
    reflections,
    borders,
    shadows,
    adaptiveIntensity,
    reduceTransparency,
    useSystemAccessibility,
    reduceMotion,
  );
}
