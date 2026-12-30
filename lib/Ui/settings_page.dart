import 'package:boycott_subscription/Bloc/bloc_model.dart';
import 'package:boycott_subscription/app/di/injection.dart';
import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/core/platform/platform_capabilities.dart';
import 'package:boycott_subscription/core/storage/download_destination.dart';
import 'package:boycott_subscription/features/account/models/user_preferences.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_cubit.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_state.dart';
import 'package:boycott_subscription/features/downloads/cubit/downloads_cubit.dart';
import 'package:boycott_subscription/features/downloads/cubit/downloads_state.dart';
import 'package:boycott_subscription/features/health/models/health_status.dart';
import 'package:boycott_subscription/features/health/repositories/health_repository.dart';
import 'package:boycott_subscription/features/history/cubit/history_cubit.dart';
import 'package:boycott_subscription/features/settings/cubit/glass_appearance_cubit.dart';
import 'package:boycott_subscription/features/settings/cubit/settings_cubit.dart';
import 'package:boycott_subscription/features/settings/cubit/settings_state.dart';
import 'package:boycott_subscription/features/settings/models/accent_color_mapper.dart';
import 'package:boycott_subscription/features/settings/models/glass_appearance.dart';
import 'package:boycott_subscription/Ui/account_page.dart';
import 'package:boycott_subscription/Ui/glass_components.dart';
import 'package:boycott_subscription/Ui/glass_surface.dart';
import 'package:boycott_subscription/Ui/support_report_page.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';

const Color _cardDark = Color(0xff1e1e1e);

T? _maybeRead<T>(BuildContext context) {
  try {
    return context.read<T>();
  } catch (_) {
    return null;
  }
}

/// Comprehensive Settings and Preferences screen for Boycott Sub.
class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    this.player,
    this.settingsCubit,
    this.authCubit,
    this.downloadsCubit,
    this.healthRepository,
    this.capabilities,
  });

  final AudioPlayer? player;
  final SettingsCubit? settingsCubit;
  final AuthCubit? authCubit;
  final DownloadsCubit? downloadsCubit;
  final HealthRepository? healthRepository;
  final PlatformCapabilities? capabilities;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  static const List<String> _availableLanguages = <String>[
    'english',
    'hindi',
    'malayalam',
    'tamil',
    'telugu',
    'punjabi',
  ];

  double? _volumeDraft;
  bool _checkingHealth = false;
  bool _validatedDownloadDestination = false;
  HealthStatus? _lastHealthStatus;
  String? _healthErrorMessage;

  SettingsCubit? get _settingsCubit =>
      widget.settingsCubit ?? _maybeRead<SettingsCubit>(context);

  AuthCubit? get _authCubit =>
      widget.authCubit ?? _maybeRead<AuthCubit>(context);

  DownloadsCubit? get _downloadsCubit =>
      widget.downloadsCubit ??
      _maybeRead<DownloadsCubit>(context) ??
      (sl.isRegistered<DownloadsCubit>() ? sl<DownloadsCubit>() : null);

  HealthRepository? get _healthRepository =>
      widget.healthRepository ??
      (sl.isRegistered<HealthRepository>() ? sl<HealthRepository>() : null);

  PlatformCapabilities get _capabilities =>
      widget.capabilities ?? PlatformCapabilities.current();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_validatedDownloadDestination) {
      return;
    }
    _validatedDownloadDestination = true;
    final downloadsCubit = _downloadsCubit;
    if (downloadsCubit != null && _capabilities.supportsMediaStoreExport) {
      downloadsCubit.validateDownloadDestination();
    }
  }

  Future<void> _runHealthCheck() async {
    final repo = _healthRepository;
    if (repo == null || _checkingHealth) {
      return;
    }
    setState(() {
      _checkingHealth = true;
      _healthErrorMessage = null;
    });
    try {
      final result = await repo.checkHealth();
      if (!mounted) return;
      setState(() {
        _checkingHealth = false;
        _lastHealthStatus = result;
      });
    } catch (e) {
      if (!mounted) return;
      final message = e is AppFailure && e.message.trim().isNotEmpty
          ? e.message.trim()
          : 'Backend unreachable.';
      setState(() {
        _checkingHealth = false;
        _lastHealthStatus = null;
        _healthErrorMessage = message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<ActiveColor, int>(
      builder: (context, activeColor) {
        final color = Color(activeColor);
        return BlocBuilder<Apptheam, bool>(
          builder: (context, isDark) {
            final cubit = _settingsCubit;
            return Scaffold(
              backgroundColor: Colors.transparent,
              appBar: AppBar(
                backgroundColor: Colors.transparent,
                flexibleSpace: GlassAppBarBackground(isDark: isDark),
                elevation: 0,
                title: Text(
                  'Settings & Preferences',
                  style: TextStyle(
                    color: color,
                    fontWeight: FontWeight.bold,
                    fontSize: 20,
                  ),
                ),
                leading: IconButton(
                  tooltip: 'Back',
                  icon: Icon(Icons.arrow_back, color: color),
                  onPressed: () => Navigator.maybePop(context),
                ),
              ),
              body: GlassBackdrop(
                isDark: isDark,
                accentColor: color,
                child: cubit == null
                    ? const Center(
                        child: Text(
                          'Settings service not available.',
                          style: TextStyle(color: Colors.grey),
                        ),
                      )
                    : BlocConsumer<SettingsCubit, SettingsState>(
                        bloc: cubit,
                        listener: (context, state) {
                          if (state.failure != null) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(state.failure!.message),
                                backgroundColor: Colors.redAccent,
                              ),
                            );
                          }
                          if (state.status == SettingsStatus.loaded ||
                              state.isSaving) {
                            final apptheam = _maybeRead<Apptheam>(context);
                            final themePref = state.preferences.theme;
                            if (apptheam != null && themePref != null) {
                              final targetDark = switch (themePref.wireValue) {
                                'dark' => true,
                                'light' => false,
                                _ =>
                                  WidgetsBinding
                                          .instance
                                          .platformDispatcher
                                          .platformBrightness ==
                                      Brightness.dark,
                              };
                              if (apptheam.state != targetDark) {
                                apptheam.darkmode(targetDark);
                              }
                            }
                            final activeColorCubit = _maybeRead<ActiveColor>(
                              context,
                            );
                            final accentName =
                                state.preferences.settingsData?.accentColor;
                            if (activeColorCubit != null &&
                                accentName != null) {
                              final targetArgb = AccentColorMapper.toArgb(
                                accentName,
                              );
                              if (activeColorCubit.state != targetArgb) {
                                activeColorCubit.activeColor(targetArgb);
                              }
                            }
                          }
                        },
                        builder: (context, state) {
                          return LayoutBuilder(
                            builder: (context, constraints) {
                              final horizontalPadding =
                                  constraints.maxWidth > 792
                                  ? (constraints.maxWidth - 760) / 2
                                  : 16.0;
                              return ListView(
                                padding: EdgeInsets.symmetric(
                                  horizontal: horizontalPadding,
                                  vertical: 16,
                                ),
                                children: [
                                  _buildAccountHeader(context, isDark, color),
                                  const SizedBox(height: 20),
                                  _buildAppearanceSection(
                                    context,
                                    state,
                                    isDark,
                                    color,
                                    cubit,
                                  ),
                                  const SizedBox(height: 20),
                                  _buildAudioPlaybackSection(
                                    context,
                                    state,
                                    isDark,
                                    color,
                                    cubit,
                                  ),
                                  const SizedBox(height: 20),
                                  _buildDiscoverySection(
                                    context,
                                    state,
                                    isDark,
                                    color,
                                    cubit,
                                  ),
                                  const SizedBox(height: 20),
                                  _buildPrivacySection(
                                    context,
                                    state,
                                    isDark,
                                    color,
                                    cubit,
                                  ),
                                  const SizedBox(height: 20),
                                  _buildDisplaySection(
                                    context,
                                    state,
                                    isDark,
                                    color,
                                    cubit,
                                  ),
                                  const SizedBox(height: 20),
                                  _buildLiquidGlassSection(
                                    context,
                                    isDark,
                                    color,
                                  ),
                                  const SizedBox(height: 20),
                                  _buildSupportSection(context, isDark, color),
                                  const SizedBox(height: 24),
                                  _buildResetSection(
                                    context,
                                    state,
                                    isDark,
                                    cubit,
                                  ),
                                  const SizedBox(height: 40),
                                ],
                              );
                            },
                          );
                        },
                      ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildLiquidGlassSection(
    BuildContext context,
    bool isDark,
    Color color,
  ) {
    final glassCubit = _maybeRead<GlassAppearanceCubit>(context);
    if (glassCubit == null) {
      return const SizedBox.shrink();
    }
    final textColor = GlassPalette.primaryText(isDark);
    final subtextColor = GlassPalette.secondaryText(isDark);

    return BlocBuilder<GlassAppearanceCubit, GlassAppearance>(
      bloc: glassCubit,
      builder: (context, appearance) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildSectionHeader('Liquid Glass & Accessibility', color),
            GlassSurface(
              isDark: isDark,
              role: GlassSurfaceRole.settingsPanel,
              borderRadius: 22,
              blur: 22,
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  GlassAppearancePreviewCard(
                    appearance: appearance,
                    accentColor: color,
                    isDark: isDark,
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: Text(
                          'Glass Transparency',
                          style: TextStyle(
                            color: textColor,
                            fontWeight: FontWeight.w600,
                            fontSize: 15,
                          ),
                        ),
                      ),
                      Text(
                        '${appearance.transparency}%',
                        style: TextStyle(
                          color: color,
                          fontWeight: FontWeight.w700,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                  Slider(
                    key: const ValueKey('glass_transparency_slider'),
                    value: appearance.transparency.toDouble(),
                    min: 0,
                    max: 100,
                    divisions: 20,
                    label: '${appearance.transparency}%',
                    semanticFormatterCallback: (v) => '${v.round()} percent',
                    onChanged: appearance.reduceTransparency
                        ? null
                        : (v) => glassCubit.setTransparency(v.round()),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Glass Blur',
                    style: TextStyle(
                      color: textColor,
                      fontWeight: FontWeight.w600,
                      fontSize: 15,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final level in GlassBlurLevel.values)
                        ChoiceChip(
                          key: ValueKey('glass_blur_${level.wireValue}'),
                          label: Text(level.label),
                          selected: appearance.blurLevel == level,
                          onSelected: appearance.reduceTransparency
                              ? null
                              : (_) => glassCubit.setBlurLevel(level),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Divider(
                    height: 1,
                    color: isDark ? Colors.white12 : Colors.black12,
                  ),
                  SwitchListTile(
                    key: const ValueKey('glass_reflections_switch'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      'Glass Reflections',
                      style: TextStyle(color: textColor, fontSize: 14.5),
                    ),
                    subtitle: Text(
                      'Subtle specular edge highlights',
                      style: TextStyle(color: subtextColor, fontSize: 12.5),
                    ),
                    value: appearance.reflections,
                    onChanged: appearance.reduceTransparency
                        ? null
                        : glassCubit.setReflections,
                  ),
                  SwitchListTile(
                    key: const ValueKey('glass_borders_switch'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      'Glass Borders',
                      style: TextStyle(color: textColor, fontSize: 14.5),
                    ),
                    subtitle: Text(
                      'Crisp translucent outlines around panels',
                      style: TextStyle(color: subtextColor, fontSize: 12.5),
                    ),
                    value: appearance.borders,
                    onChanged: glassCubit.setBorders,
                  ),
                  SwitchListTile(
                    key: const ValueKey('glass_shadows_switch'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      'Glass Shadows',
                      style: TextStyle(color: textColor, fontSize: 14.5),
                    ),
                    subtitle: Text(
                      'Soft ambient elevation under floating controls',
                      style: TextStyle(color: subtextColor, fontSize: 12.5),
                    ),
                    value: appearance.shadows,
                    onChanged: appearance.reduceTransparency
                        ? null
                        : glassCubit.setShadows,
                  ),
                  SwitchListTile(
                    key: const ValueKey('glass_adaptive_switch'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      'Adaptive Glass Intensity',
                      style: TextStyle(color: textColor, fontSize: 14.5),
                    ),
                    subtitle: Text(
                      'Protects text readability in dialogs & navigation',
                      style: TextStyle(color: subtextColor, fontSize: 12.5),
                    ),
                    value: appearance.adaptiveIntensity,
                    onChanged: glassCubit.setAdaptiveIntensity,
                  ),
                  Divider(
                    height: 1,
                    color: isDark ? Colors.white12 : Colors.black12,
                  ),
                  SwitchListTile(
                    key: const ValueKey('glass_reduce_transparency_switch'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      'Reduce Transparency',
                      style: TextStyle(color: textColor, fontSize: 14.5),
                    ),
                    subtitle: Text(
                      'Use solid high-contrast surfaces instead of blur',
                      style: TextStyle(color: subtextColor, fontSize: 12.5),
                    ),
                    value: appearance.reduceTransparency,
                    onChanged: glassCubit.setReduceTransparency,
                  ),
                  SwitchListTile(
                    key: const ValueKey('glass_system_a11y_switch'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      'Use System Accessibility Preferences',
                      style: TextStyle(color: textColor, fontSize: 14.5),
                    ),
                    subtitle: Text(
                      'Follow OS high-contrast and reduced-motion settings',
                      style: TextStyle(color: subtextColor, fontSize: 12.5),
                    ),
                    value: appearance.useSystemAccessibility,
                    onChanged: glassCubit.setUseSystemAccessibility,
                  ),
                  SwitchListTile(
                    key: const ValueKey('glass_reduce_motion_switch'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      'Reduce Motion',
                      style: TextStyle(color: textColor, fontSize: 14.5),
                    ),
                    subtitle: Text(
                      'Minimize transitions and visualizer animations',
                      style: TextStyle(color: subtextColor, fontSize: 12.5),
                    ),
                    value: appearance.reduceMotion,
                    onChanged: glassCubit.setReduceMotion,
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerRight,
                    child: OutlinedButton.icon(
                      key: const ValueKey('glass_reset_button'),
                      onPressed: glassCubit.reset,
                      icon: const Icon(Icons.restore_rounded, size: 18),
                      label: const Text('Reset Glass Defaults'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildAccountHeader(BuildContext context, bool isDark, Color color) {
    final textColor = GlassPalette.primaryText(isDark);
    final subtextColor = GlassPalette.secondaryText(isDark);
    final authCubit = _authCubit;

    return GlassSurface(
      isDark: isDark,
      borderRadius: 22,
      blur: 22,
      strongBorder: true,
      tint: color,
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => AccountPage(authCubit: authCubit),
            ),
          );
        },
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Row(
            children: [
              CircleAvatar(
                radius: 26,
                backgroundColor: color.withValues(alpha: 0.2),
                child: Icon(Icons.person, color: color, size: 28),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: authCubit == null
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Account & Profile',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                              color: textColor,
                            ),
                          ),
                          Text(
                            'Manage your account',
                            style: TextStyle(fontSize: 13, color: subtextColor),
                          ),
                        ],
                      )
                    : BlocBuilder<AuthCubit, AuthState>(
                        bloc: authCubit,
                        builder: (context, authState) {
                          final user = authState.user;
                          if (user != null) {
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  user.displayName ?? user.email,
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 16,
                                    color: textColor,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  user.email,
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: subtextColor,
                                  ),
                                ),
                              ],
                            );
                          }
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Not Signed In',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 16,
                                  color: textColor,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Tap to view account details',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: subtextColor,
                                ),
                              ),
                            ],
                          );
                        },
                      ),
              ),
              Icon(Icons.chevron_right, color: subtextColor),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSectionHeader(String title, Color color) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        title.toUpperCase(),
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.bold,
          letterSpacing: 1.2,
          color: color,
        ),
      ),
    );
  }

  Widget _buildAppearanceSection(
    BuildContext context,
    SettingsState state,
    bool isDark,
    Color color,
    SettingsCubit cubit,
  ) {
    final textColor = GlassPalette.primaryText(isDark);
    final currentTheme = state.theme;
    final currentAccent = state.accentColor;
    final currentDensity = state.layoutDensity;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader('Appearance & Theme', color),
        GlassSurface(
          isDark: isDark,
          borderRadius: 22,
          blur: 22,
          child: Column(
            children: [
              _buildResponsiveDropdownTile<ThemePreference>(
                titleText: 'Theme Mode',
                subtitleText: switch (currentTheme) {
                  ThemePreference.dark => 'Dark Theme',
                  ThemePreference.light => 'Light Theme',
                  ThemePreference.system => 'Follow System Mode',
                },
                textColor: textColor,
                subtextColor: isDark ? Colors.white70 : Colors.black54,
                isDark: isDark,
                value: currentTheme,
                fallback: ThemePreference.dark,
                items: const <DropdownMenuItem<ThemePreference>>[
                  DropdownMenuItem(
                    value: ThemePreference.dark,
                    child: Text('Dark', overflow: TextOverflow.ellipsis),
                  ),
                  DropdownMenuItem(
                    value: ThemePreference.light,
                    child: Text('Light', overflow: TextOverflow.ellipsis),
                  ),
                  DropdownMenuItem(
                    value: ThemePreference.system,
                    child: Text('System', overflow: TextOverflow.ellipsis),
                  ),
                ],
                onChanged: (theme) {
                  if (theme != null) {
                    cubit.updatePreferences(
                      UpdatePreferencesRequest(theme: theme),
                    );
                  }
                },
              ),
              Divider(
                height: 1,
                indent: 16,
                endIndent: 16,
                color: isDark ? Colors.white12 : Colors.black12,
              ),
              Padding(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            'Accent Color',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: textColor,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          currentAccent.toUpperCase(),
                          style: TextStyle(
                            color: AccentColorMapper.toColor(currentAccent),
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: AccentColorMapper.availablePresets.map((
                        preset,
                      ) {
                        final presetColor = AccentColorMapper.toColor(preset);
                        final isSelected =
                            currentAccent.toLowerCase() == preset.toLowerCase();
                        return Semantics(
                          button: true,
                          selected: isSelected,
                          label: 'Accent color $preset',
                          excludeSemantics: true,
                          child: GestureDetector(
                            onTap: () {
                              cubit.updatePreferences(
                                UpdatePreferencesRequest(
                                  settingsData: SettingsData(
                                    accentColor: preset,
                                  ),
                                ),
                              );
                            },
                            child: Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                color: presetColor,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: isSelected
                                      ? Colors.white
                                      : Colors.transparent,
                                  width: 3,
                                ),
                                boxShadow: isSelected
                                    ? [
                                        BoxShadow(
                                          color: presetColor.withValues(
                                            alpha: 0.5,
                                          ),
                                          blurRadius: 8,
                                          spreadRadius: 2,
                                        ),
                                      ]
                                    : null,
                              ),
                              child: isSelected
                                  ? const Icon(
                                      Icons.check,
                                      size: 20,
                                      color: Colors.white,
                                    )
                                  : null,
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ],
                ),
              ),
              Divider(
                height: 1,
                indent: 16,
                endIndent: 16,
                color: isDark ? Colors.white12 : Colors.black12,
              ),
              _buildResponsiveDropdownTile<String>(
                titleText: 'Layout Density',
                subtitleText: currentDensity == 'compact'
                    ? 'Compact spacing'
                    : 'Comfortable spacing',
                textColor: textColor,
                subtextColor: isDark ? Colors.white70 : Colors.black54,
                isDark: isDark,
                value: currentDensity,
                fallback: 'comfortable',
                items: const <DropdownMenuItem<String>>[
                  DropdownMenuItem(
                    value: 'comfortable',
                    child: Text('Comfortable', overflow: TextOverflow.ellipsis),
                  ),
                  DropdownMenuItem(
                    value: 'compact',
                    child: Text('Compact', overflow: TextOverflow.ellipsis),
                  ),
                ],
                onChanged: (density) {
                  if (density != null) {
                    cubit.updatePreferences(
                      UpdatePreferencesRequest(
                        settingsData: SettingsData(layoutDensity: density),
                      ),
                    );
                  }
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildAudioPlaybackSection(
    BuildContext context,
    SettingsState state,
    bool isDark,
    Color color,
    SettingsCubit cubit,
  ) {
    final textColor = GlassPalette.primaryText(isDark);
    final subtextColor = GlassPalette.secondaryText(isDark);

    final streamingQuality = state.playbackQuality;
    final downloadQuality = state.downloadQuality;
    final smartQueue = state.smartQueueEnabled;
    final autoplay = state.autoplaySimilar;
    final discoveryBalance = state.discoveryBalance;

    final crossfadeSec = state.crossfadeSeconds;
    final skipSilence = state.skipSilence;
    final eqPreset = state.eqPreset;

    final supportsCrossfade = _capabilities.supportsCrossfade;
    final supportsSkipSilence = _capabilities.supportsSkipSilence;
    final supportsEqualizer = _capabilities.supportsEqualizer;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader('Audio & Playback', color),
        GlassSurface(
          isDark: isDark,
          borderRadius: 22,
          blur: 22,
          child: Column(
            children: [
              _buildResponsiveDropdownTile<PlaybackQuality>(
                titleText: 'Streaming Quality',
                subtitleText: switch (streamingQuality) {
                  PlaybackQuality.auto => 'Auto (adaptive)',
                  PlaybackQuality.kbps96 => '96 kbps (Data saver)',
                  PlaybackQuality.kbps160 => '160 kbps (Standard)',
                  PlaybackQuality.kbps320 => '320 kbps (High fidelity)',
                },
                textColor: textColor,
                subtextColor: subtextColor,
                isDark: isDark,
                value: streamingQuality,
                fallback: PlaybackQuality.auto,
                items: const <DropdownMenuItem<PlaybackQuality>>[
                  DropdownMenuItem(
                    value: PlaybackQuality.auto,
                    child: Text('Auto', overflow: TextOverflow.ellipsis),
                  ),
                  DropdownMenuItem(
                    value: PlaybackQuality.kbps96,
                    child: Text('96k', overflow: TextOverflow.ellipsis),
                  ),
                  DropdownMenuItem(
                    value: PlaybackQuality.kbps160,
                    child: Text('160k', overflow: TextOverflow.ellipsis),
                  ),
                  DropdownMenuItem(
                    value: PlaybackQuality.kbps320,
                    child: Text('320k', overflow: TextOverflow.ellipsis),
                  ),
                ],
                onChanged: (quality) {
                  if (quality != null) {
                    cubit.updatePreferences(
                      UpdatePreferencesRequest(playbackQuality: quality),
                    );
                  }
                },
              ),
              Divider(
                height: 1,
                indent: 16,
                endIndent: 16,
                color: isDark ? Colors.white12 : Colors.black12,
              ),
              _buildResponsiveDropdownTile<PlaybackQuality>(
                titleText: 'Download Quality',
                subtitleText: switch (downloadQuality) {
                  PlaybackQuality.auto => 'Standard',
                  PlaybackQuality.kbps96 => '96 kbps (Compact size)',
                  PlaybackQuality.kbps160 => '160 kbps (Standard quality)',
                  PlaybackQuality.kbps320 => '320 kbps (Highest quality)',
                },
                textColor: textColor,
                subtextColor: subtextColor,
                isDark: isDark,
                value: downloadQuality,
                fallback: PlaybackQuality.auto,
                items: const <DropdownMenuItem<PlaybackQuality>>[
                  DropdownMenuItem(
                    value: PlaybackQuality.auto,
                    child: Text('Auto', overflow: TextOverflow.ellipsis),
                  ),
                  DropdownMenuItem(
                    value: PlaybackQuality.kbps96,
                    child: Text('96k', overflow: TextOverflow.ellipsis),
                  ),
                  DropdownMenuItem(
                    value: PlaybackQuality.kbps160,
                    child: Text('160k', overflow: TextOverflow.ellipsis),
                  ),
                  DropdownMenuItem(
                    value: PlaybackQuality.kbps320,
                    child: Text('320k', overflow: TextOverflow.ellipsis),
                  ),
                ],
                onChanged: (quality) {
                  if (quality != null) {
                    cubit.updatePreferences(
                      UpdatePreferencesRequest(
                        settingsData: SettingsData(downloadQuality: quality),
                      ),
                    );
                  }
                },
              ),
              Divider(
                height: 1,
                indent: 16,
                endIndent: 16,
                color: isDark ? Colors.white12 : Colors.black12,
              ),
              _buildDownloadSongPathTile(
                context,
                isDark: isDark,
                textColor: textColor,
                subtextColor: subtextColor,
                color: color,
              ),
              Divider(
                height: 1,
                indent: 16,
                endIndent: 16,
                color: isDark ? Colors.white12 : Colors.black12,
              ),
              SwitchListTile(
                title: Text(
                  'Smart Queue',
                  style: TextStyle(
                    color: textColor,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  'Intelligently mix upcoming tracks based on your tastes',
                  style: TextStyle(color: subtextColor, fontSize: 13),
                ),
                activeThumbColor: color,
                value: smartQueue,
                onChanged: (val) {
                  cubit.updatePreferences(
                    UpdatePreferencesRequest(
                      settingsData: SettingsData(smartQueueEnabled: val),
                    ),
                  );
                },
              ),
              Divider(
                height: 1,
                indent: 16,
                endIndent: 16,
                color: isDark ? Colors.white12 : Colors.black12,
              ),
              SwitchListTile(
                title: Text(
                  'Autoplay Similar Tracks',
                  style: TextStyle(
                    color: textColor,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  'Keep the music going when queue ends',
                  style: TextStyle(color: subtextColor, fontSize: 13),
                ),
                activeThumbColor: color,
                value: autoplay,
                onChanged: (val) {
                  cubit.updatePreferences(
                    UpdatePreferencesRequest(
                      settingsData: SettingsData(autoplaySimilar: val),
                    ),
                  );
                },
              ),
              Divider(
                height: 1,
                indent: 16,
                endIndent: 16,
                color: isDark ? Colors.white12 : Colors.black12,
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            'Discovery Balance',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: textColor,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '$discoveryBalance%',
                          style: TextStyle(
                            color: color,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '0: Familiar Favorites  •  50: Balanced  •  100: Adventurous',
                      style: TextStyle(color: subtextColor, fontSize: 12),
                    ),
                    Semantics(
                      label: 'Discovery balance',
                      child: Slider(
                        value: discoveryBalance.toDouble().clamp(0.0, 100.0),
                        min: 0,
                        max: 100,
                        divisions: 10,
                        activeColor: color,
                        semanticFormatterCallback: (val) => '${val.round()}%',
                        onChanged: (newVal) {
                          cubit.updatePreferences(
                            UpdatePreferencesRequest(
                              settingsData: SettingsData(
                                discoveryBalance: newVal.toInt(),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),

              // Volume & Preload
              Divider(
                height: 1,
                indent: 16,
                endIndent: 16,
                color: isDark ? Colors.white12 : Colors.black12,
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            'Default Volume',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: textColor,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${((_volumeDraft ?? state.defaultVolume) * 100).round()}%',
                          style: TextStyle(
                            color: color,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                    Semantics(
                      label: 'Default volume',
                      child: Slider(
                        key: const ValueKey<String>(
                          'settings_default_volume_slider',
                        ),
                        value: (_volumeDraft ?? state.defaultVolume).clamp(
                          0.0,
                          1.0,
                        ),
                        min: 0.0,
                        max: 1.0,
                        divisions: 20,
                        activeColor: color,
                        semanticFormatterCallback: (val) =>
                            '${(val * 100).round()}%',
                        onChanged: (newVal) {
                          setState(() {
                            _volumeDraft = newVal;
                          });
                        },
                        onChangeEnd: (newVal) {
                          final rounded = double.parse(
                            newVal.toStringAsFixed(2),
                          );
                          setState(() {
                            _volumeDraft = null;
                          });
                          cubit.updatePreferences(
                            UpdatePreferencesRequest(
                              settingsData: SettingsData(
                                defaultVolume: rounded,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
              Divider(
                height: 1,
                indent: 16,
                endIndent: 16,
                color: isDark ? Colors.white12 : Colors.black12,
              ),
              SwitchListTile(
                title: Text(
                  'Preload Next Track',
                  style: TextStyle(
                    color: textColor,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  'Pre-resolve the next track in your queue for smoother transitions',
                  style: TextStyle(color: subtextColor, fontSize: 13),
                ),
                activeThumbColor: color,
                value: state.preloadNextTrack,
                onChanged: (val) {
                  cubit.updatePreferences(
                    UpdatePreferencesRequest(
                      settingsData: SettingsData(preloadNextTrack: val),
                    ),
                  );
                },
              ),

              // Gated DSP Features
              Divider(
                height: 1,
                indent: 16,
                endIndent: 16,
                color: isDark ? Colors.white12 : Colors.black12,
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Flexible(
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                'Audio Crossfade',
                                style: TextStyle(
                                  color: supportsCrossfade
                                      ? textColor
                                      : Colors.grey,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              if (!supportsCrossfade)
                                _buildCapabilityBadge('Unavailable'),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          supportsCrossfade
                              ? (crossfadeSec > 0 ? '${crossfadeSec}s' : 'Off')
                              : 'N/A',
                          style: TextStyle(
                            color: supportsCrossfade ? color : Colors.grey,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                    if (supportsCrossfade)
                      Semantics(
                        label: 'Crossfade duration',
                        child: Slider(
                          value: crossfadeSec.toDouble().clamp(0.0, 15.0),
                          min: 0,
                          max: 15,
                          divisions: 15,
                          activeColor: color,
                          semanticFormatterCallback: (val) => val.round() > 0
                              ? '${val.round()} seconds'
                              : 'Off',
                          onChanged: (newVal) {
                            cubit.updatePreferences(
                              UpdatePreferencesRequest(
                                settingsData: SettingsData(
                                  crossfadeSeconds: newVal.toInt(),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                  ],
                ),
              ),
              Divider(
                height: 1,
                indent: 16,
                endIndent: 16,
                color: isDark ? Colors.white12 : Colors.black12,
              ),
              SwitchListTile(
                title: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'Skip Silence',
                      style: TextStyle(
                        color: supportsSkipSilence ? textColor : Colors.grey,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (!supportsSkipSilence)
                      _buildCapabilityBadge(
                        _capabilities.isWeb
                            ? 'Unavailable on Web'
                            : 'Android only',
                      ),
                  ],
                ),
                subtitle: Text(
                  'Skip dead air and quiet segments',
                  style: TextStyle(color: subtextColor, fontSize: 13),
                ),
                activeThumbColor: color,
                value: supportsSkipSilence ? skipSilence : false,
                onChanged: supportsSkipSilence
                    ? (val) {
                        cubit.updatePreferences(
                          UpdatePreferencesRequest(
                            settingsData: SettingsData(skipSilence: val),
                          ),
                        );
                      }
                    : null,
              ),
              Divider(
                height: 1,
                indent: 16,
                endIndent: 16,
                color: isDark ? Colors.white12 : Colors.black12,
              ),
              _buildResponsiveDropdownTile<String>(
                titleWidget: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'Equalizer Preset',
                      style: TextStyle(
                        color: supportsEqualizer ? textColor : Colors.grey,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (!supportsEqualizer)
                      _buildCapabilityBadge(
                        _capabilities.isWeb
                            ? 'Native DSP unavailable on Web'
                            : 'Android hardware EQ only',
                      ),
                  ],
                ),
                subtitleText: supportsEqualizer
                    ? eqPreset.toUpperCase()
                    : 'Hardware EQ not available on this platform',
                textColor: textColor,
                subtextColor: subtextColor,
                isDark: isDark,
                showDropdown: supportsEqualizer,
                value: eqPreset,
                fallback: 'flat',
                items: const <DropdownMenuItem<String>>[
                  DropdownMenuItem(
                    value: 'flat',
                    child: Text('Flat', overflow: TextOverflow.ellipsis),
                  ),
                  DropdownMenuItem(
                    value: 'rock',
                    child: Text('Rock', overflow: TextOverflow.ellipsis),
                  ),
                  DropdownMenuItem(
                    value: 'pop',
                    child: Text('Pop', overflow: TextOverflow.ellipsis),
                  ),
                  DropdownMenuItem(
                    value: 'jazz',
                    child: Text('Jazz', overflow: TextOverflow.ellipsis),
                  ),
                  DropdownMenuItem(
                    value: 'classical',
                    child: Text('Classical', overflow: TextOverflow.ellipsis),
                  ),
                  DropdownMenuItem(
                    value: 'bass_boost',
                    child: Text('Bass Boost', overflow: TextOverflow.ellipsis),
                  ),
                  DropdownMenuItem(
                    value: 'vocal',
                    child: Text('Vocal', overflow: TextOverflow.ellipsis),
                  ),
                ],
                onChanged: (preset) {
                  if (preset != null) {
                    cubit.updatePreferences(
                      UpdatePreferencesRequest(
                        settingsData: SettingsData(eqPreset: preset),
                      ),
                    );
                  }
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCapabilityBadge(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: Colors.grey.withValues(alpha: 0.2),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 10,
          color: Colors.grey,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _buildDownloadSongPathTile(
    BuildContext context, {
    required bool isDark,
    required Color textColor,
    required Color subtextColor,
    required Color color,
  }) {
    final downloadsCubit = _downloadsCubit;
    final supportsAndroidSaf = _capabilities.supportsMediaStoreExport;

    Widget buildContent(DownloadsState? dState) {
      final destination =
          dState?.downloadDestination ?? DownloadDestination.defaultDestination;
      final isPicking = dState?.isPickingDestination ?? false;
      final canChangeFolder =
          supportsAndroidSaf &&
          downloadsCubit != null &&
          (dState?.supportsCustomExportPicker ?? true);
      final isInvalid = destination.isCustomSaf && !destination.isAccessValid;

      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Download Song Path',
              style: TextStyle(color: textColor, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            Text(
              supportsAndroidSaf
                  ? destination.formattedLabel
                  : 'App-managed storage (custom folder selection requires Android)',
              style: TextStyle(color: subtextColor, fontSize: 13),
            ),
            if (isInvalid) ...[
              const SizedBox(height: 6),
              Text(
                destination.statusMessage ??
                    'Folder access was revoked or is unavailable. Please select a folder again.',
                style: const TextStyle(color: Colors.amberAccent, fontSize: 12),
              ),
            ] else if (supportsAndroidSaf && destination.isDefault) ...[
              const SizedBox(height: 4),
              Text(
                'Audio and available synced .lrc lyrics save here automatically.',
                style: TextStyle(color: subtextColor, fontSize: 12),
              ),
            ] else if (supportsAndroidSaf &&
                destination.statusMessage != null) ...[
              const SizedBox(height: 4),
              Text(
                destination.statusMessage!,
                style: const TextStyle(color: Colors.amberAccent, fontSize: 12),
              ),
            ],
            if (supportsAndroidSaf && downloadsCubit != null) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: (isPicking || !canChangeFolder)
                        ? null
                        : () => _handleChangeDownloadFolder(
                            context,
                            downloadsCubit,
                          ),
                    icon: isPicking
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Icon(
                            Icons.folder_open_rounded,
                            size: 18,
                            color: color,
                          ),
                    label: Text(
                      'Change Folder',
                      style: TextStyle(color: color),
                    ),
                  ),
                  if (destination.isCustomSaf)
                    TextButton(
                      onPressed: isPicking
                          ? null
                          : () async {
                              await downloadsCubit
                                  .resetDownloadDestinationToDefault();
                              if (!context.mounted) return;
                              ScaffoldMessenger.of(context)
                                ..clearSnackBars()
                                ..showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Download Song Path reset to Music/Boycott Sub.',
                                    ),
                                  ),
                                );
                            },
                      child: const Text('Use Default'),
                    ),
                  TextButton(
                    onPressed: () =>
                        _showManualPathNoticeDialog(context, isDark, color),
                    child: Text(
                      'Enter Path',
                      style: TextStyle(color: subtextColor),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      );
    }

    if (downloadsCubit == null) {
      return buildContent(null);
    }

    return BlocBuilder<DownloadsCubit, DownloadsState>(
      bloc: downloadsCubit,
      builder: (context, dState) => buildContent(dState),
    );
  }

  Future<void> _handleChangeDownloadFolder(
    BuildContext context,
    DownloadsCubit downloadsCubit,
  ) async {
    final selected = await downloadsCubit.selectDownloadFolder();
    if (!context.mounted) {
      return;
    }
    if (selected != null) {
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(
            content: Text(
              'Downloads will save automatically to ${selected.displayPath}.',
            ),
          ),
        );
      return;
    }
    final err = downloadsCubit.state.mutationError;
    if (err != null) {
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(SnackBar(content: Text(err.message)));
      downloadsCubit.clearMutationError();
      return;
    }
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        const SnackBar(content: Text('Folder selection cancelled.')),
      );
  }

  Future<void> _showManualPathNoticeDialog(
    BuildContext context,
    bool isDark,
    Color color,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (_) => _ManualPathNoticeDialog(isDark: isDark, color: color),
    );
  }

  Widget _buildResponsiveDropdownTile<T>({
    String? titleText,
    Widget? titleWidget,
    required String subtitleText,
    required Color textColor,
    required Color subtextColor,
    required bool isDark,
    required T value,
    required T fallback,
    required List<DropdownMenuItem<T>> items,
    required ValueChanged<T?> onChanged,
    bool showDropdown = true,
  }) {
    final title =
        titleWidget ??
        Text(
          titleText ?? '',
          style: TextStyle(color: textColor, fontWeight: FontWeight.w600),
        );
    final subtitle = Text(
      subtitleText,
      style: TextStyle(color: subtextColor, fontSize: 13),
    );
    if (!showDropdown) {
      return ListTile(title: title, subtitle: subtitle);
    }

    final safeValue = _safeDropdownValue(value, items, fallback: fallback);

    return LayoutBuilder(
      builder: (context, constraints) {
        final textScale = MediaQuery.textScalerOf(context).scale(1.0);
        final shouldStack =
            constraints.maxWidth < 360 ||
            (textScale >= 1.2 && constraints.maxWidth < 420);

        if (shouldStack) {
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                title,
                const SizedBox(height: 2),
                subtitle,
                const SizedBox(height: 8),
                DropdownButton<T>(
                  isExpanded: true,
                  isDense: true,
                  value: safeValue,
                  dropdownColor: isDark ? _cardDark : Colors.white,
                  underline: const SizedBox.shrink(),
                  items: items,
                  onChanged: onChanged,
                ),
              ],
            ),
          );
        }

        return ListTile(
          title: title,
          subtitle: subtitle,
          trailing: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: (constraints.maxWidth * 0.42).clamp(110.0, 240.0),
            ),
            child: DropdownButton<T>(
              isExpanded: true,
              value: safeValue,
              dropdownColor: isDark ? _cardDark : Colors.white,
              underline: const SizedBox.shrink(),
              items: items,
              onChanged: onChanged,
            ),
          ),
        );
      },
    );
  }

  T _safeDropdownValue<T>(
    T candidate,
    List<DropdownMenuItem<T>> items, {
    required T fallback,
  }) {
    var matches = 0;
    for (final item in items) {
      if (item.value == candidate) {
        matches++;
      }
    }
    if (matches == 1) {
      return candidate;
    }
    for (final item in items) {
      if (item.value == fallback) {
        return fallback;
      }
    }
    return items.first.value as T;
  }

  Widget _buildDiscoverySection(
    BuildContext context,
    SettingsState state,
    bool isDark,
    Color color,
    SettingsCubit cubit,
  ) {
    final textColor = isDark ? Colors.white : Colors.black87;
    final subtextColor = isDark ? Colors.white70 : Colors.black54;
    final selectedLanguages = state.preferredLanguages
        .map((e) => e.trim().toLowerCase())
        .where((e) => e.isNotEmpty)
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader('Discovery & Content', color),
        GlassSurface(
          isDark: isDark,
          borderRadius: 22,
          blur: 22,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Preferred Languages',
                      style: TextStyle(
                        color: textColor,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Customize home feed charts and discovery recommendations',
                      style: TextStyle(color: subtextColor, fontSize: 13),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: _availableLanguages.map((lang) {
                        final isSelected = selectedLanguages.contains(lang);
                        final label = lang[0].toUpperCase() + lang.substring(1);
                        return FilterChip(
                          label: Text(label),
                          selected: isSelected,
                          selectedColor: color.withValues(alpha: 0.25),
                          checkmarkColor: color,
                          onSelected: (selected) {
                            final next = List<String>.from(selectedLanguages);
                            if (selected) {
                              if (!next.contains(lang)) {
                                next.add(lang);
                              }
                            } else if (next.length > 1) {
                              next.remove(lang);
                            }
                            cubit.updatePreferences(
                              UpdatePreferencesRequest(
                                preferredLanguages: next,
                              ),
                            );
                          },
                        );
                      }).toList(),
                    ),
                  ],
                ),
              ),
              Divider(
                height: 1,
                indent: 16,
                endIndent: 16,
                color: isDark ? Colors.white12 : Colors.black12,
              ),
              SwitchListTile(
                title: Text(
                  'Explicit Content',
                  style: TextStyle(
                    color: textColor,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  'Include tracks marked explicit in search and recommendations',
                  style: TextStyle(color: subtextColor, fontSize: 13),
                ),
                activeThumbColor: color,
                value: state.explicitContentEnabled,
                onChanged: (val) {
                  cubit.updatePreferences(
                    UpdatePreferencesRequest(explicitContentEnabled: val),
                  );
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPrivacySection(
    BuildContext context,
    SettingsState state,
    bool isDark,
    Color color,
    SettingsCubit cubit,
  ) {
    final textColor = isDark ? Colors.white : Colors.black87;
    final subtextColor = isDark ? Colors.white70 : Colors.black54;

    final privateMode = state.privateListeningMode;
    final recordHistory = state.recordListeningHistory;
    final personalize = state.personalizeRecommendations;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader('Privacy & History', color),
        GlassSurface(
          isDark: isDark,
          borderRadius: 22,
          blur: 22,
          child: Column(
            children: [
              SwitchListTile(
                title: Text(
                  'Private Listening Mode',
                  style: TextStyle(
                    color: textColor,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  'Temporary sessions are not recorded or used for recommendations',
                  style: TextStyle(color: subtextColor, fontSize: 13),
                ),
                activeThumbColor: color,
                value: privateMode,
                onChanged: (val) {
                  cubit.updatePreferences(
                    UpdatePreferencesRequest(
                      settingsData: SettingsData(privateListeningMode: val),
                    ),
                  );
                },
              ),
              Divider(
                height: 1,
                indent: 16,
                endIndent: 16,
                color: isDark ? Colors.white12 : Colors.black12,
              ),
              SwitchListTile(
                title: Text(
                  'Record Listening History',
                  style: TextStyle(
                    color: textColor,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  'Save recently played tracks in your account history',
                  style: TextStyle(color: subtextColor, fontSize: 13),
                ),
                activeThumbColor: color,
                value: recordHistory,
                onChanged: (val) {
                  cubit.updatePreferences(
                    UpdatePreferencesRequest(
                      settingsData: SettingsData(recordListeningHistory: val),
                    ),
                  );
                },
              ),
              Divider(
                height: 1,
                indent: 16,
                endIndent: 16,
                color: isDark ? Colors.white12 : Colors.black12,
              ),
              SwitchListTile(
                title: Text(
                  'Personalize Recommendations',
                  style: TextStyle(
                    color: textColor,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  'Generate smart mixes tailored to your listening taste',
                  style: TextStyle(color: subtextColor, fontSize: 13),
                ),
                activeThumbColor: color,
                value: personalize,
                onChanged: (val) {
                  cubit.updatePreferences(
                    UpdatePreferencesRequest(
                      settingsData: SettingsData(
                        personalizeRecommendations: val,
                      ),
                    ),
                  );
                },
              ),
              Divider(
                height: 1,
                indent: 16,
                endIndent: 16,
                color: isDark ? Colors.white12 : Colors.black12,
              ),
              ListTile(
                leading: const Icon(
                  Icons.delete_sweep,
                  color: Colors.redAccent,
                ),
                title: const Text(
                  'Clear Listening History',
                  style: TextStyle(
                    color: Colors.redAccent,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  'Remove all stored plays from your listening history',
                  style: TextStyle(color: subtextColor, fontSize: 13),
                ),
                onTap: () => _confirmClearHistory(context),
              ),
            ],
          ),
        ),
      ],
    );
  }

  void _confirmClearHistory(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Clear Listening History'),
          content: const Text(
            'Are you sure you want to clear your listening history? This will remove all previously recorded playback entries.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.redAccent,
              ),
              onPressed: () {
                Navigator.pop(dialogContext);
                final historyCubit =
                    _maybeRead<HistoryCubit>(context) ??
                    (sl.isRegistered<HistoryCubit>()
                        ? sl<HistoryCubit>()
                        : null);
                historyCubit?.clearHistory();
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Listening history cleared.'),
                    duration: Duration(seconds: 2),
                  ),
                );
              },
              child: const Text('Clear History'),
            ),
          ],
        );
      },
    );
  }

  Widget _buildDisplaySection(
    BuildContext context,
    SettingsState state,
    bool isDark,
    Color color,
    SettingsCubit cubit,
  ) {
    final textColor = isDark ? Colors.white : Colors.black87;
    final subtextColor = isDark ? Colors.white70 : Colors.black54;

    final showLyrics = state.showLyrics;
    final showVisualizers = state.showVisualizers;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader('Display Options', color),
        GlassSurface(
          isDark: isDark,
          borderRadius: 22,
          blur: 22,
          child: Column(
            children: [
              SwitchListTile(
                title: Text(
                  'Synchronized Lyrics',
                  style: TextStyle(
                    color: textColor,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  'Display synced or plain lyrics during playback',
                  style: TextStyle(color: subtextColor, fontSize: 13),
                ),
                activeThumbColor: color,
                value: showLyrics,
                onChanged: (val) {
                  cubit.updatePreferences(
                    UpdatePreferencesRequest(
                      settingsData: SettingsData(showLyrics: val),
                    ),
                  );
                },
              ),
              Divider(
                height: 1,
                indent: 16,
                endIndent: 16,
                color: isDark ? Colors.white12 : Colors.black12,
              ),
              SwitchListTile(
                title: Text(
                  'Audio Visualizers',
                  style: TextStyle(
                    color: textColor,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  'Show animated waveform/visualizer effects on player screens',
                  style: TextStyle(color: subtextColor, fontSize: 13),
                ),
                activeThumbColor: color,
                value: showVisualizers,
                onChanged: (val) {
                  cubit.updatePreferences(
                    UpdatePreferencesRequest(
                      settingsData: SettingsData(showVisualizers: val),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSupportSection(BuildContext context, bool isDark, Color color) {
    final textColor = isDark ? Colors.white : Colors.black87;
    final subtextColor = isDark ? Colors.white70 : Colors.black54;
    final cubit = _settingsCubit;
    final healthRepo = _healthRepository;

    final String healthSubtitle;
    if (_checkingHealth) {
      healthSubtitle = 'Checking backend server health...';
    } else if (_healthErrorMessage != null) {
      healthSubtitle = _healthErrorMessage!;
    } else if (_lastHealthStatus != null) {
      healthSubtitle =
          'Status: ${_lastHealthStatus!.status} • Database: ${_lastHealthStatus!.database}';
    } else {
      healthSubtitle = 'Verify connection to the Boycott Sub backend API';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader('Help & Support', color),
        GlassSurface(
          isDark: isDark,
          borderRadius: 22,
          blur: 22,
          child: Column(
            children: [
              ListTile(
                leading: Icon(Icons.help_outline, color: color),
                title: Text(
                  'Report a Problem / Send Feedback',
                  style: TextStyle(
                    color: textColor,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  'Submit bugs, playback issues, or feature requests',
                  style: TextStyle(color: subtextColor, fontSize: 13),
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => SupportReportPage(settingsCubit: cubit),
                    ),
                  );
                },
              ),
              if (healthRepo != null) ...[
                Divider(
                  height: 1,
                  indent: 16,
                  endIndent: 16,
                  color: isDark ? Colors.white12 : Colors.black12,
                ),
                ListTile(
                  leading: Icon(
                    _lastHealthStatus?.isHealthy == true
                        ? Icons.cloud_done_outlined
                        : Icons.health_and_safety_outlined,
                    color: _healthErrorMessage != null
                        ? Colors.redAccent
                        : color,
                  ),
                  title: Text(
                    'Backend Connection Status',
                    style: TextStyle(
                      color: textColor,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(
                    healthSubtitle,
                    style: TextStyle(
                      color: _healthErrorMessage != null
                          ? Colors.redAccent
                          : subtextColor,
                      fontSize: 13,
                    ),
                  ),
                  trailing: _checkingHealth
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : TextButton(
                          onPressed: _runHealthCheck,
                          child: Text('Check', style: TextStyle(color: color)),
                        ),
                  onTap: _checkingHealth ? null : _runHealthCheck,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildResetSection(
    BuildContext context,
    SettingsState state,
    bool isDark,
    SettingsCubit cubit,
  ) {
    return Center(
      child: state.isResetting
          ? const CircularProgressIndicator()
          : OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.grey,
                side: BorderSide(
                  color: isDark ? Colors.white24 : Colors.black26,
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 12,
                ),
              ),
              onPressed: () => _confirmResetPreferences(context, cubit),
              icon: const Icon(Icons.restore, size: 18),
              label: const Text('Reset Preferences to Defaults'),
            ),
    );
  }

  void _confirmResetPreferences(BuildContext context, SettingsCubit cubit) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Reset Preferences?'),
          content: const Text(
            'This will reset your audio quality, theme, accent color, and playback settings back to server defaults.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () {
                Navigator.pop(dialogContext);
                cubit.resetPreferences();
              },
              child: const Text('Reset'),
            ),
          ],
        );
      },
    );
  }
}

class _ManualPathNoticeDialog extends StatefulWidget {
  const _ManualPathNoticeDialog({required this.isDark, required this.color});

  final bool isDark;
  final Color color;

  @override
  State<_ManualPathNoticeDialog> createState() =>
      _ManualPathNoticeDialogState();
}

class _ManualPathNoticeDialogState extends State<_ManualPathNoticeDialog> {
  final TextEditingController _controller = TextEditingController();
  String? _notice;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: widget.isDark ? _cardDark : Colors.white,
      title: Text(
        'Enter Download Path',
        style: TextStyle(color: widget.color, fontWeight: FontWeight.bold),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _controller,
              decoration: const InputDecoration(
                hintText: 'e.g. Music/My Songs',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              _notice ??
                  'Android requires choosing a folder through the system folder picker to grant write access. Typed paths are not automatically authorized.',
              style: TextStyle(
                fontSize: 12,
                color: _notice != null ? Colors.amberAccent : Colors.grey,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
        ElevatedButton(
          onPressed: () {
            final typed = _controller.text.trim();
            setState(() {
              _notice = typed.isEmpty
                  ? 'Please use Change Folder to grant Android write access.'
                  : '"$typed" cannot be authorized just by typing it on Android. Tap Change Folder in Settings to select it and grant write access.';
            });
          },
          child: const Text('Check Access'),
        ),
      ],
    );
  }
}
