import 'dart:ui';

import 'package:boycott_subscription/features/settings/cubit/glass_appearance_cubit.dart';
import 'package:boycott_subscription/features/settings/models/glass_appearance.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

/// Shared Apple-style Liquid Glass tokens for light and dark modes.
class GlassPalette {
  const GlassPalette._();

  static const Color darkCanvasTop = Color(0xFF080B12);
  static const Color darkCanvasMid = Color(0xFF0E1320);
  static const Color darkCanvasBottom = Color(0xFF05070B);

  static const Color darkContainerLow = Color(0xFF0E1320);
  static const Color darkContainer = Color(0xFF161E32);
  static const Color darkContainerHigh = Color(0xFF1D2740);
  static const Color darkContainerHighest = Color(0xFF263250);

  static const Color lightCanvasTop = Color(0xFFF2F6FC);
  static const Color lightCanvasMid = Color(0xFFE7EDF6);
  static const Color lightCanvasBottom = Color(0xFFF8FAFD);

  static const Color lightContainerLow = Color(0xFFEDF2FA);
  static const Color lightContainer = Color(0xFFE7EDF6);
  static const Color lightContainerHigh = Color(0xFFDCE4F0);

  static Color primaryText(bool isDark) =>
      isDark ? const Color(0xFFF4F7FC) : const Color(0xFF0F172A);

  static Color secondaryText(bool isDark) =>
      isDark ? const Color(0xFFA8B3C7) : const Color(0xFF475569);

  static Color mutedText(bool isDark) =>
      isDark ? const Color(0xFF6F7C96) : const Color(0xFF64748B);

  static Color hairline(bool isDark) =>
      isDark ? const Color(0xFF263047) : const Color(0xFFCBD5E1);

  static Color specularBorder(bool isDark, {bool strong = false}) {
    if (isDark) {
      return strong
          ? Colors.white.withValues(alpha: 0.32)
          : Colors.white.withValues(alpha: 0.24);
    }
    return strong ? Colors.white : Colors.white.withValues(alpha: 0.92);
  }

  static Color subtleTint(bool isDark) => isDark
      ? darkContainer.withValues(alpha: 0.56)
      : Colors.white.withValues(alpha: 0.72);

  static Color elevatedMenuColor(bool isDark) => isDark
      ? darkContainerHigh.withValues(alpha: 0.94)
      : const Color(0xF5F7FAFF);

  static Color inputFill(bool isDark) => isDark
      ? darkContainer.withValues(alpha: 0.65)
      : Colors.white.withValues(alpha: 0.80);

  static Color solidFallbackSurface(bool isDark) =>
      isDark ? darkContainer : Colors.white;

  static LinearGradient surfaceGradient(
    bool isDark, {
    Color? tint,
    bool strong = false,
    double? opacityOverride,
  }) {
    final baseAlpha =
        opacityOverride ?? (isDark ? (strong ? 0.68 : 0.52) : 0.78);
    final baseSurface = isDark ? darkContainerHigh : Colors.white;
    final midSurface = isDark ? darkContainer : lightContainerLow;

    if (tint != null) {
      final topColor = Color.alphaBlend(
        tint.withValues(alpha: isDark ? (strong ? 0.28 : 0.20) : 0.12),
        baseSurface.withValues(alpha: baseAlpha),
      );
      final midColor = midSurface.withValues(
        alpha: (baseAlpha * 0.90).clamp(0.06, 0.98),
      );
      final bottomColor = Color.alphaBlend(
        tint.withValues(alpha: isDark ? 0.12 : 0.06),
        midSurface.withValues(alpha: (baseAlpha * 0.86).clamp(0.06, 0.98)),
      );
      return LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [topColor, midColor, bottomColor],
      );
    }

    return LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [
        baseSurface.withValues(alpha: baseAlpha),
        midSurface.withValues(alpha: (baseAlpha * 0.88).clamp(0.06, 0.98)),
        baseSurface.withValues(alpha: (baseAlpha * 0.80).clamp(0.06, 0.98)),
      ],
    );
  }
}

/// Resolves the effective [GlassAppearance] combining [GlassAppearanceCubit]
/// (when available) with platform accessibility signals from [MediaQuery].
GlassAppearance resolveGlassAppearance(
  BuildContext context, {
  GlassAppearance? override,
}) {
  GlassAppearance raw = override ?? const GlassAppearance();
  if (override == null) {
    try {
      raw = context.watch<GlassAppearanceCubit>().state;
    } catch (_) {
      raw = const GlassAppearance();
    }
  }
  final mq = MediaQuery.maybeOf(context);
  return raw.resolveEffective(
    systemHighContrast: mq?.highContrast ?? false,
    systemDisableAnimations: mq?.disableAnimations ?? false,
  );
}

/// Ambient Apple-style aurora backdrop placed behind translucent glass surfaces.
class GlassBackdrop extends StatelessWidget {
  const GlassBackdrop({
    super.key,
    required this.child,
    required this.isDark,
    required this.accentColor,
    this.secondaryAccent,
    this.appearanceOverride,
  });

  final Widget child;
  final bool isDark;
  final Color accentColor;
  final Color? secondaryAccent;
  final GlassAppearance? appearanceOverride;

  @override
  Widget build(BuildContext context) {
    final appearance = resolveGlassAppearance(
      context,
      override: appearanceOverride,
    );
    final secondaryOrb =
        secondaryAccent ??
        Color.lerp(
          accentColor,
          isDark ? const Color(0xFF4F8DFF) : const Color(0xFF7BB2FF),
          0.55,
        )!;
    final tertiaryOrb = Color.lerp(
      accentColor,
      isDark ? const Color(0xFF8B5CF6) : const Color(0xFFC4B5FD),
      0.45,
    )!;

    final orbStrength = appearance.reduceTransparency ? 0.08 : 1.0;

    return Stack(
      fit: StackFit.expand,
      children: [
        IgnorePointer(
          child: RepaintBoundary(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: isDark
                      ? const [
                          GlassPalette.darkCanvasTop,
                          GlassPalette.darkCanvasMid,
                          GlassPalette.darkCanvasBottom,
                        ]
                      : const [
                          GlassPalette.lightCanvasTop,
                          GlassPalette.lightCanvasMid,
                          GlassPalette.lightCanvasBottom,
                        ],
                ),
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Positioned(
                    top: -120,
                    left: -80,
                    child: _AuroraOrb(
                      size: 460,
                      color: accentColor.withValues(
                        alpha: (isDark ? 0.42 : 0.28) * orbStrength,
                      ),
                    ),
                  ),
                  Positioned(
                    top: 150,
                    right: -130,
                    child: _AuroraOrb(
                      size: 460,
                      color: secondaryOrb.withValues(
                        alpha: (isDark ? 0.32 : 0.24) * orbStrength,
                      ),
                    ),
                  ),
                  Positioned(
                    bottom: -140,
                    left: 30,
                    child: _AuroraOrb(
                      size: 480,
                      color: tertiaryOrb.withValues(
                        alpha: (isDark ? 0.28 : 0.20) * orbStrength,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        child,
      ],
    );
  }
}

class _AuroraOrb extends StatelessWidget {
  const _AuroraOrb({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: [color, color.withValues(alpha: 0)],
          stops: const [0.0, 0.72],
        ),
      ),
    );
  }
}

/// Layered frosted Liquid Glass container honoring global [GlassAppearance].
class GlassSurface extends StatelessWidget {
  const GlassSurface({
    super.key,
    required this.child,
    this.isDark,
    this.borderRadius = 22,
    this.blur = 28,
    this.padding,
    this.margin,
    this.tint,
    this.strongBorder = false,
    this.enableShadow = true,
    this.width,
    this.height,
    this.onTap,
    this.borderColor,
    this.role = GlassSurfaceRole.card,
    this.appearanceOverride,
  });

  final Widget child;
  final bool? isDark;
  final double borderRadius;
  final double blur;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final Color? tint;
  final bool strongBorder;
  final bool enableShadow;
  final double? width;
  final double? height;
  final VoidCallback? onTap;
  final Color? borderColor;
  final GlassSurfaceRole role;
  final GlassAppearance? appearanceOverride;

  @override
  Widget build(BuildContext context) {
    final resolvedDark =
        isDark ?? Theme.of(context).brightness == Brightness.dark;
    final appearance = resolveGlassAppearance(
      context,
      override: appearanceOverride,
    );
    final radius = BorderRadius.circular(borderRadius);
    final effectiveSigma = appearance.effectiveBlurSigma(requestedBlur: blur);
    final surfaceOpacity = appearance.surfaceOpacityFor(
      role,
      isDark: resolvedDark,
      strong: strongBorder,
    );
    final showBorder = appearance.borders || borderColor != null;
    final resolvedBorder =
        borderColor ??
        (resolvedDark
            ? Colors.white.withValues(
                alpha: appearance.borderOpacity(
                  isDark: true,
                  strong: strongBorder,
                ),
              )
            : Colors.white.withValues(
                alpha: appearance.borderOpacity(
                  isDark: false,
                  strong: strongBorder,
                ),
              ));

    final showReflections =
        appearance.reflections && !appearance.reduceTransparency;
    final showShadows = enableShadow && appearance.shadows;

    Widget content = Container(
      width: width,
      height: height,
      padding: padding,
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: GlassPalette.surfaceGradient(
          resolvedDark,
          tint: tint,
          strong: strongBorder,
          opacityOverride: surfaceOpacity,
        ),
        border: showBorder
            ? Border.all(color: resolvedBorder, width: 0.9)
            : null,
      ),
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          if (showReflections)
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: radius,
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Colors.white.withValues(
                          alpha: resolvedDark ? 0.10 : 0.38,
                        ),
                        Colors.white.withValues(alpha: 0.0),
                        Colors.white.withValues(
                          alpha: resolvedDark ? 0.03 : 0.10,
                        ),
                      ],
                      stops: const [0.0, 0.42, 1.0],
                    ),
                  ),
                ),
              ),
            ),
          if (showReflections)
            Positioned(
              top: 0,
              left: borderRadius * 0.65,
              right: borderRadius * 0.65,
              child: IgnorePointer(
                child: Container(
                  height: 1,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        Colors.white.withValues(alpha: 0),
                        Colors.white.withValues(
                          alpha: resolvedDark ? 0.56 : 0.96,
                        ),
                        Colors.white.withValues(alpha: 0),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          child,
        ],
      ),
    );

    if (onTap != null) {
      content = Material(
        type: MaterialType.transparency,
        child: InkWell(borderRadius: radius, onTap: onTap, child: content),
      );
    }

    final clipped = ClipRRect(
      borderRadius: radius,
      child: effectiveSigma > 0.1
          ? BackdropFilter(
              filter: ImageFilter.blur(
                sigmaX: effectiveSigma,
                sigmaY: effectiveSigma,
              ),
              child: content,
            )
          : content,
    );

    final decorated = showShadows
        ? DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: radius,
              boxShadow: [
                BoxShadow(
                  color: (resolvedDark ? Colors.black : const Color(0xFF0F172A))
                      .withValues(alpha: resolvedDark ? 0.45 : 0.08),
                  blurRadius: strongBorder ? 48 : 34,
                  offset: const Offset(0, 18),
                  spreadRadius: -8,
                ),
                BoxShadow(
                  color: (tint ?? Colors.white).withValues(
                    alpha: resolvedDark ? 0.10 : 0.06,
                  ),
                  blurRadius: 20,
                  spreadRadius: -8,
                ),
              ],
            ),
            child: clipped,
          )
        : clipped;

    if (margin != null) {
      return Padding(padding: margin!, child: decorated);
    }
    return decorated;
  }
}

/// Frosted AppBar background intended for `AppBar.flexibleSpace`.
class GlassAppBarBackground extends StatelessWidget {
  const GlassAppBarBackground({
    super.key,
    this.isDark,
    this.appearanceOverride,
  });

  final bool? isDark;
  final GlassAppearance? appearanceOverride;

  @override
  Widget build(BuildContext context) {
    final resolvedDark =
        isDark ?? Theme.of(context).brightness == Brightness.dark;
    final appearance = resolveGlassAppearance(
      context,
      override: appearanceOverride,
    );
    final sigma = appearance.effectiveBlurSigma(requestedBlur: 24);
    final opacity = appearance.surfaceOpacityFor(
      GlassSurfaceRole.navigation,
      isDark: resolvedDark,
    );
    final baseColor = resolvedDark
        ? const Color(0xFF0D111C).withValues(alpha: opacity)
        : const Color(0xFFF6F8FC).withValues(alpha: opacity);

    final box = DecoratedBox(
      decoration: BoxDecoration(
        color: baseColor,
        border: appearance.borders
            ? Border(
                bottom: BorderSide(
                  color: GlassPalette.hairline(resolvedDark),
                  width: 0.6,
                ),
              )
            : null,
      ),
      child: const SizedBox.expand(),
    );

    if (sigma <= 0.1) {
      return box;
    }

    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
        child: box,
      ),
    );
  }
}

/// Global Material 3 theme tuned for Apple-style Liquid Glass surfaces.
class GlassTheme {
  const GlassTheme._();

  static ThemeData build({
    required Brightness brightness,
    required Color accentColor,
    GlassAppearance? appearance,
  }) {
    final isDark = brightness == Brightness.dark;
    final resolvedAppearance = appearance ?? const GlassAppearance();
    final onSurface = GlassPalette.primaryText(isDark);
    final secondaryText = GlassPalette.secondaryText(isDark);
    final menuBg = resolvedAppearance.reduceTransparency
        ? GlassPalette.solidFallbackSurface(isDark)
        : GlassPalette.elevatedMenuColor(isDark);
    final border = resolvedAppearance.borders
        ? GlassPalette.specularBorder(isDark)
        : Colors.transparent;
    final hairline = GlassPalette.hairline(isDark);
    final cardOpacity = resolvedAppearance.surfaceOpacityFor(
      GlassSurfaceRole.card,
      isDark: isDark,
    );
    final cardColor = (isDark ? GlassPalette.darkContainer : Colors.white)
        .withValues(alpha: cardOpacity);

    final colorScheme = ColorScheme.fromSeed(
      seedColor: accentColor,
      brightness: brightness,
      primary: accentColor,
      surface: isDark
          ? GlassPalette.darkCanvasMid
          : GlassPalette.lightCanvasTop,
      surfaceContainerLow: isDark
          ? GlassPalette.darkContainerLow
          : GlassPalette.lightContainerLow,
      surfaceContainer: isDark
          ? GlassPalette.darkContainer
          : GlassPalette.lightContainer,
      surfaceContainerHigh: isDark
          ? GlassPalette.darkContainerHigh
          : GlassPalette.lightContainerHigh,
      surfaceContainerHighest: isDark
          ? GlassPalette.darkContainerHighest
          : GlassPalette.lightContainerHigh,
      onSurface: onSurface,
      onSurfaceVariant: secondaryText,
      outline: GlassPalette.mutedText(isDark),
      outlineVariant: hairline,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: isDark
          ? GlassPalette.darkCanvasTop
          : GlassPalette.lightCanvasTop,
      splashFactory: InkSparkle.splashFactory,
      dividerColor: hairline,
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        foregroundColor: onSurface,
        iconTheme: IconThemeData(color: accentColor),
        titleTextStyle: TextStyle(
          color: onSurface,
          fontSize: 20,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: cardColor,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: border, width: 0.9),
        ),
      ),
      dialogTheme: DialogThemeData(
        elevation: 0,
        backgroundColor: menuBg,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(28),
          side: BorderSide(
            color: GlassPalette.specularBorder(isDark, strong: true),
            width: 0.9,
          ),
        ),
        titleTextStyle: TextStyle(
          color: onSurface,
          fontSize: 20,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
        ),
        contentTextStyle: TextStyle(color: secondaryText, fontSize: 15),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        modalBackgroundColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: menuBg,
        surfaceTintColor: Colors.transparent,
        elevation: 8,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: border, width: 0.8),
        ),
        textStyle: TextStyle(color: onSurface, fontSize: 14),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: menuBg,
        contentTextStyle: TextStyle(color: onSurface, fontSize: 14),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: border, width: 0.8),
        ),
      ),
      drawerTheme: const DrawerThemeData(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.horizontal(right: Radius.circular(28)),
        ),
      ),
      listTileTheme: ListTileThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        iconColor: accentColor,
        textColor: onSurface,
        subtitleTextStyle: TextStyle(color: secondaryText, fontSize: 13),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: GlassPalette.inputFill(isDark),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: hairline, width: 0.9),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: hairline, width: 0.9),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: accentColor, width: 1.4),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          elevation: 0,
          backgroundColor: accentColor,
          foregroundColor: accentColor.computeLuminance() > 0.55
              ? const Color(0xFF10131B)
              : Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          textStyle: const TextStyle(
            fontWeight: FontWeight.w600,
            letterSpacing: -0.1,
          ),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          elevation: 0,
          backgroundColor: accentColor,
          foregroundColor: accentColor.computeLuminance() > 0.55
              ? const Color(0xFF10131B)
              : Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: onSurface,
          backgroundColor: GlassPalette.subtleTint(isDark),
          side: BorderSide(color: border, width: 0.9),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: accentColor,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: GlassPalette.subtleTint(isDark),
        selectedColor: accentColor.withValues(alpha: isDark ? 0.28 : 0.20),
        side: BorderSide(color: hairline, width: 0.8),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        labelStyle: TextStyle(color: onSurface, fontWeight: FontWeight.w500),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: accentColor,
        inactiveTrackColor: isDark
            ? Colors.white.withValues(alpha: 0.20)
            : Colors.black.withValues(alpha: 0.14),
        thumbColor: Colors.white,
        overlayColor: accentColor.withValues(alpha: 0.18),
        trackHeight: 4.0,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return Colors.white;
          }
          return isDark ? const Color(0xFFD5DCEB) : Colors.white;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return accentColor;
          }
          return isDark
              ? Colors.white.withValues(alpha: 0.18)
              : Colors.black.withValues(alpha: 0.14);
        }),
        trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
      ),
    );
  }
}
