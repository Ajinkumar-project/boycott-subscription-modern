import 'package:boycott_subscription/Ui/glass_surface.dart';
import 'package:boycott_subscription/features/settings/models/glass_appearance.dart';
import 'package:material_ui/material_ui.dart';

/// Primary top-level destinations exposed across mobile, tablet, and desktop.
enum AdaptiveNavDestination {
  home('Home', Icons.home_rounded),
  search('Search', Icons.search_rounded),
  library('Library', Icons.library_music_rounded),
  settings('Settings', Icons.settings_rounded);

  const AdaptiveNavDestination(this.label, this.icon);

  final String label;
  final IconData icon;
}

/// Frosted bottom navigation pill for compact mobile viewports (`< 720px`).
class GlassBottomNavBar extends StatelessWidget {
  const GlassBottomNavBar({
    super.key,
    required this.selected,
    required this.onSelected,
    required this.accentColor,
    required this.isDark,
  });

  final AdaptiveNavDestination selected;
  final ValueChanged<AdaptiveNavDestination> onSelected;
  final Color accentColor;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
        child: GlassSurface(
          isDark: isDark,
          role: GlassSurfaceRole.navigation,
          borderRadius: 24,
          blur: 24,
          strongBorder: true,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              for (final dest in AdaptiveNavDestination.values)
                Expanded(
                  child: _NavPillItem(
                    destination: dest,
                    selected: dest == selected,
                    accentColor: accentColor,
                    isDark: isDark,
                    onTap: () => onSelected(dest),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavPillItem extends StatelessWidget {
  const _NavPillItem({
    required this.destination,
    required this.selected,
    required this.accentColor,
    required this.isDark,
    required this.onTap,
  });

  final AdaptiveNavDestination destination;
  final bool selected;
  final Color accentColor;
  final bool isDark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? accentColor : GlassPalette.secondaryText(isDark);
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(destination.icon, size: 22, color: fg),
            const SizedBox(height: 2),
            Text(
              destination.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: fg,
                fontSize: 11,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Frosted collapsible left sidebar rendered on wide desktop/web screens.
class GlassDesktopSidebar extends StatelessWidget {
  const GlassDesktopSidebar({
    super.key,
    required this.selected,
    required this.onSelected,
    required this.collapsed,
    required this.onToggleCollapse,
    required this.accentColor,
    required this.isDark,
    this.shortcuts = const <Widget>[],
  });

  final AdaptiveNavDestination selected;
  final ValueChanged<AdaptiveNavDestination> onSelected;
  final bool collapsed;
  final VoidCallback onToggleCollapse;
  final Color accentColor;
  final bool isDark;
  final List<Widget> shortcuts;

  @override
  Widget build(BuildContext context) {
    final width = collapsed ? 76.0 : 228.0;
    return AnimatedContainer(
      duration: Duration(
        milliseconds: resolveGlassAppearance(context).shouldAnimate ? 220 : 0,
      ),
      width: width,
      padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
      child: GlassSurface(
        isDark: isDark,
        role: GlassSurfaceRole.navigation,
        borderRadius: 24,
        blur: 22,
        strongBorder: true,
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
        child: Column(
          crossAxisAlignment: collapsed
              ? CrossAxisAlignment.center
              : CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: collapsed
                  ? MainAxisAlignment.center
                  : MainAxisAlignment.spaceBetween,
              children: [
                if (!collapsed)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: Row(
                        children: [
                          Icon(
                            Icons.graphic_eq_rounded,
                            color: accentColor,
                            size: 22,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Boycott Sub',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: GlassPalette.primaryText(isDark),
                                fontWeight: FontWeight.w800,
                                fontSize: 15,
                                letterSpacing: -0.3,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                IconButton(
                  tooltip: collapsed ? 'Expand sidebar' : 'Collapse sidebar',
                  icon: Icon(
                    collapsed
                        ? Icons.chevron_right_rounded
                        : Icons.chevron_left_rounded,
                    color: GlassPalette.secondaryText(isDark),
                  ),
                  onPressed: onToggleCollapse,
                ),
              ],
            ),
            const SizedBox(height: 8),
            for (final dest in AdaptiveNavDestination.values)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Material(
                  type: MaterialType.transparency,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => onSelected(dest),
                    child: Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: collapsed ? 0 : 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: dest == selected
                            ? accentColor.withValues(alpha: 0.20)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Row(
                        mainAxisAlignment: collapsed
                            ? MainAxisAlignment.center
                            : MainAxisAlignment.start,
                        children: [
                          Icon(
                            dest.icon,
                            size: 20,
                            color: dest == selected
                                ? accentColor
                                : GlassPalette.secondaryText(isDark),
                          ),
                          if (!collapsed) ...[
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                dest.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: dest == selected
                                      ? accentColor
                                      : GlassPalette.primaryText(isDark),
                                  fontWeight: dest == selected
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  fontSize: 14,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            if (!collapsed && shortcuts.isNotEmpty) ...[
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                child: Divider(height: 1),
              ),
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: shortcuts,
                  ),
                ),
              ),
            ] else
              const Spacer(),
          ],
        ),
      ),
    );
  }
}
