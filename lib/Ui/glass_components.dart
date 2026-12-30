import 'package:boycott_subscription/Ui/glass_surface.dart';
import 'package:boycott_subscription/features/settings/models/glass_appearance.dart';
import 'package:material_ui/material_ui.dart';

/// Compact uppercase eyebrow label matching Stitch typography discipline.
class GlassEyebrowLabel extends StatelessWidget {
  const GlassEyebrowLabel({super.key, required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Text(
      text.toUpperCase(),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: color,
        fontSize: 11,
        fontWeight: FontWeight.w700,
        letterSpacing: 1.25,
      ),
    );
  }
}

/// Subtle tabular-numeral badge for track ranks, bitrates, and sync indicators.
class GlassMonoBadge extends StatelessWidget {
  const GlassMonoBadge({
    super.key,
    required this.label,
    required this.accentColor,
    this.isDark,
  });

  final String label;
  final Color accentColor;
  final bool? isDark;

  @override
  Widget build(BuildContext context) {
    final resolvedDark =
        isDark ?? Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: accentColor.withValues(alpha: resolvedDark ? 0.18 : 0.12),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: accentColor.withValues(alpha: resolvedDark ? 0.34 : 0.24),
          width: 0.8,
        ),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: accentColor,
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.6,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

/// Consistent section heading used across Home, Search, Library, and Detail pages.
class GlassSectionHeader extends StatelessWidget {
  const GlassSectionHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.actionLabel,
    this.onAction,
    required this.accentColor,
    this.isDark,
    this.padding = const EdgeInsets.fromLTRB(16, 18, 16, 10),
  });

  final String title;
  final String? subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;
  final Color accentColor;
  final bool? isDark;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final resolvedDark =
        isDark ?? Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: padding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: GlassPalette.primaryText(resolvedDark),
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.4,
                  ),
                ),
                if (subtitle != null && subtitle!.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: GlassPalette.mutedText(resolvedDark),
                      fontSize: 13,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (actionLabel != null && onAction != null)
            TextButton(
              onPressed: onAction,
              child: Text(
                actionLabel!,
                style: TextStyle(
                  color: accentColor,
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Artwork-led Liquid Glass card for songs, albums, playlists, and mixes.
class GlassMediaCard extends StatelessWidget {
  const GlassMediaCard({
    super.key,
    required this.title,
    this.subtitle,
    this.artworkUrl,
    this.fallbackIcon = Icons.music_note_rounded,
    required this.accentColor,
    this.isDark,
    this.width = 168,
    this.artworkHeight = 148,
    this.circular = false,
    this.onTap,
    this.badge,
  });

  final String title;
  final String? subtitle;
  final String? artworkUrl;
  final IconData fallbackIcon;
  final Color accentColor;
  final bool? isDark;
  final double width;
  final double artworkHeight;
  final bool circular;
  final VoidCallback? onTap;
  final Widget? badge;

  @override
  Widget build(BuildContext context) {
    final resolvedDark =
        isDark ?? Theme.of(context).brightness == Brightness.dark;
    final trimmed = artworkUrl?.trim() ?? '';
    final radius = circular
        ? BorderRadius.circular(artworkHeight)
        : BorderRadius.circular(16);

    return SizedBox(
      width: width,
      child: GlassSurface(
        isDark: resolvedDark,
        borderRadius: 20,
        blur: 18,
        padding: const EdgeInsets.all(10),
        onTap: onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: circular
              ? CrossAxisAlignment.center
              : CrossAxisAlignment.start,
          children: [
            Stack(
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: radius,
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(
                          alpha: resolvedDark ? 0.34 : 0.14,
                        ),
                        blurRadius: 14,
                        offset: const Offset(0, 6),
                        spreadRadius: -4,
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: radius,
                    child: Container(
                      width: double.infinity,
                      height: artworkHeight,
                      color: accentColor.withValues(alpha: 0.14),
                      child: trimmed.isNotEmpty
                          ? Image.network(
                              trimmed,
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => Icon(
                                fallbackIcon,
                                size: 42,
                                color: accentColor,
                              ),
                            )
                          : Icon(fallbackIcon, size: 42, color: accentColor),
                    ),
                  ),
                ),
                if (badge != null)
                  Positioned(right: 8, bottom: 8, child: badge!),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: circular ? TextAlign.center : TextAlign.start,
              style: TextStyle(
                color: GlassPalette.primaryText(resolvedDark),
                fontWeight: FontWeight.w700,
                fontSize: 14,
                letterSpacing: -0.2,
              ),
            ),
            if (subtitle != null && subtitle!.trim().isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(
                subtitle!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: circular ? TextAlign.center : TextAlign.start,
                style: TextStyle(
                  color: GlassPalette.secondaryText(resolvedDark),
                  fontSize: 12,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Unified glass row for tracks across Search, Library, Album, Artist & History.
class GlassTrackRow extends StatelessWidget {
  const GlassTrackRow({
    super.key,
    required this.title,
    this.subtitle,
    this.artworkUrl,
    this.leadingIndex,
    this.trailing,
    this.onTap,
    required this.accentColor,
    this.isDark,
    this.isActive = false,
  });

  final String title;
  final String? subtitle;
  final String? artworkUrl;
  final int? leadingIndex;
  final Widget? trailing;
  final VoidCallback? onTap;
  final Color accentColor;
  final bool? isDark;
  final bool isActive;

  @override
  Widget build(BuildContext context) {
    final resolvedDark =
        isDark ?? Theme.of(context).brightness == Brightness.dark;
    final trimmed = artworkUrl?.trim() ?? '';

    return GlassSurface(
      isDark: resolvedDark,
      role: GlassSurfaceRole.control,
      borderRadius: 16,
      blur: 14,
      tint: isActive ? accentColor : null,
      strongBorder: isActive,
      enableShadow: false,
      margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: Row(
        children: [
          if (leadingIndex != null)
            SizedBox(
              width: 28,
              child: Text(
                '$leadingIndex',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: isActive
                      ? accentColor
                      : GlassPalette.mutedText(resolvedDark),
                  fontWeight: FontWeight.w600,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            )
          else
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Container(
                width: 46,
                height: 46,
                color: accentColor.withValues(alpha: 0.14),
                child: trimmed.isNotEmpty
                    ? Image.network(
                        trimmed,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => Icon(
                          Icons.music_note_rounded,
                          color: accentColor,
                          size: 22,
                        ),
                      )
                    : Icon(
                        Icons.music_note_rounded,
                        color: accentColor,
                        size: 22,
                      ),
              ),
            ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: isActive
                        ? accentColor
                        : GlassPalette.primaryText(resolvedDark),
                    fontWeight: FontWeight.w600,
                    fontSize: 14.5,
                  ),
                ),
                if (subtitle != null && subtitle!.trim().isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: GlassPalette.secondaryText(resolvedDark),
                      fontSize: 12.5,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

/// Reusable glass pill empty state with optional call-to-action.
class GlassEmptyState extends StatelessWidget {
  const GlassEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    required this.accentColor,
    this.actionLabel,
    this.onAction,
    this.isDark,
  });

  final IconData icon;
  final String title;
  final String message;
  final Color accentColor;
  final String? actionLabel;
  final VoidCallback? onAction;
  final bool? isDark;

  @override
  Widget build(BuildContext context) {
    final resolvedDark =
        isDark ?? Theme.of(context).brightness == Brightness.dark;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: GlassSurface(
          isDark: resolvedDark,
          margin: const EdgeInsets.all(24),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
          borderRadius: 26,
          tint: accentColor,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: 0.16),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 34, color: accentColor),
              ),
              const SizedBox(height: 16),
              Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: GlassPalette.primaryText(resolvedDark),
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: GlassPalette.secondaryText(resolvedDark),
                  fontSize: 13.5,
                  height: 1.4,
                ),
              ),
              if (actionLabel != null && onAction != null) ...[
                const SizedBox(height: 18),
                ElevatedButton(onPressed: onAction, child: Text(actionLabel!)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Reusable glass error recovery card.
class GlassErrorState extends StatelessWidget {
  const GlassErrorState({
    super.key,
    required this.message,
    required this.onRetry,
    this.title = 'Something went wrong',
    this.accentColor,
    this.isDark,
  });

  final String title;
  final String message;
  final VoidCallback onRetry;
  final Color? accentColor;
  final bool? isDark;

  @override
  Widget build(BuildContext context) {
    return GlassEmptyState(
      icon: Icons.cloud_off_rounded,
      title: title,
      message: message,
      accentColor: accentColor ?? Colors.redAccent,
      actionLabel: 'Retry',
      onAction: onRetry,
      isDark: isDark,
    );
  }
}

/// Subtle translucent loading skeleton block respecting Reduce Motion.
class GlassSkeleton extends StatelessWidget {
  const GlassSkeleton({
    super.key,
    this.height = 18,
    this.width = double.infinity,
    this.borderRadius = 12,
  });

  final double height;
  final double width;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withValues(alpha: 0.09)
            : Colors.black.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(borderRadius),
      ),
    );
  }
}

/// Compact pill-shaped glass search input entry point or active search bar.
class GlassSearchField extends StatelessWidget {
  const GlassSearchField({
    super.key,
    this.controller,
    this.focusNode,
    this.hintText = 'Search songs, artists, albums, playlists',
    this.onChanged,
    this.onSubmitted,
    this.onClear,
    this.onTap,
    this.readOnly = false,
    required this.accentColor,
    this.isDark,
  });

  final TextEditingController? controller;
  final FocusNode? focusNode;
  final String hintText;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final VoidCallback? onClear;
  final VoidCallback? onTap;
  final bool readOnly;
  final Color accentColor;
  final bool? isDark;

  @override
  Widget build(BuildContext context) {
    final resolvedDark =
        isDark ?? Theme.of(context).brightness == Brightness.dark;
    final hasText = controller?.text.isNotEmpty ?? false;

    return GlassSurface(
      isDark: resolvedDark,
      role: GlassSurfaceRole.control,
      borderRadius: 18,
      blur: 20,
      strongBorder: true,
      enableShadow: false,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
      onTap: readOnly ? onTap : null,
      child: Row(
        children: [
          Icon(Icons.search_rounded, color: accentColor, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: readOnly
                ? Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      hintText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: GlassPalette.mutedText(resolvedDark),
                        fontSize: 15,
                      ),
                    ),
                  )
                : TextField(
                    controller: controller,
                    focusNode: focusNode,
                    onChanged: onChanged,
                    onSubmitted: onSubmitted,
                    textInputAction: TextInputAction.search,
                    style: TextStyle(
                      color: GlassPalette.primaryText(resolvedDark),
                      fontSize: 15,
                    ),
                    decoration: InputDecoration(
                      hintText: hintText,
                      hintStyle: TextStyle(
                        color: GlassPalette.mutedText(resolvedDark),
                        fontSize: 15,
                      ),
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      filled: false,
                      contentPadding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                  ),
          ),
          if (hasText && onClear != null)
            IconButton(
              tooltip: 'Clear search',
              onPressed: onClear,
              icon: Icon(
                Icons.close_rounded,
                color: GlassPalette.secondaryText(resolvedDark),
                size: 20,
              ),
            ),
        ],
      ),
    );
  }
}

/// Interactive realistic Liquid Glass preview card used in Settings.
class GlassAppearancePreviewCard extends StatelessWidget {
  const GlassAppearancePreviewCard({
    super.key,
    required this.appearance,
    required this.accentColor,
    required this.isDark,
  });

  final GlassAppearance appearance;
  final Color accentColor;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final effective = appearance.resolveEffective(
      systemHighContrast: MediaQuery.maybeOf(context)?.highContrast ?? false,
      systemDisableAnimations:
          MediaQuery.maybeOf(context)?.disableAnimations ?? false,
    );
    final primaryText = GlassPalette.primaryText(isDark);
    final secondaryText = GlassPalette.secondaryText(isDark);

    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: SizedBox(
        height: 214,
        child: GlassBackdrop(
          isDark: isDark,
          accentColor: accentColor,
          appearanceOverride: effective,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                // Mini navigation pill preview
                GlassSurface(
                  isDark: isDark,
                  role: GlassSurfaceRole.navigation,
                  borderRadius: 99,
                  blur: 20,
                  appearanceOverride: effective,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 7,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.home_rounded, size: 15, color: accentColor),
                      const SizedBox(width: 14),
                      Icon(
                        Icons.search_rounded,
                        size: 15,
                        color: secondaryText,
                      ),
                      const SizedBox(width: 14),
                      Icon(
                        Icons.library_music_rounded,
                        size: 15,
                        color: secondaryText,
                      ),
                    ],
                  ),
                ),
                // Mini player / music card preview
                GlassSurface(
                  isDark: isDark,
                  role: GlassSurfaceRole.player,
                  borderRadius: 20,
                  blur: 22,
                  tint: accentColor,
                  strongBorder: true,
                  appearanceOverride: effective,
                  padding: const EdgeInsets.all(10),
                  child: Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              accentColor,
                              Color.lerp(
                                accentColor,
                                const Color(0xFF4F8DFF),
                                0.6,
                              )!,
                            ],
                          ),
                        ),
                        child: const Icon(
                          Icons.graphic_eq_rounded,
                          color: Colors.white,
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Liquid Glass Preview',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: primaryText,
                                fontWeight: FontWeight.w700,
                                fontSize: 13.5,
                              ),
                            ),
                            Text(
                              '${effective.transparency}% · ${effective.blurLevel.label} blur',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: secondaryText,
                                fontSize: 11.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        Icons.play_circle_filled_rounded,
                        color: accentColor,
                        size: 32,
                      ),
                    ],
                  ),
                ),
                // Mini sheet / dialog + settings pill preview
                Row(
                  children: [
                    Expanded(
                      child: GlassSurface(
                        isDark: isDark,
                        role: GlassSurfaceRole.dialog,
                        borderRadius: 14,
                        blur: 18,
                        appearanceOverride: effective,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.layers_rounded,
                              size: 14,
                              color: accentColor,
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                'Dialog',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: primaryText,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: GlassSurface(
                        isDark: isDark,
                        role: GlassSurfaceRole.settingsPanel,
                        borderRadius: 14,
                        blur: 18,
                        appearanceOverride: effective,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.tune_rounded,
                              size: 14,
                              color: secondaryText,
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                'Settings',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: primaryText,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
