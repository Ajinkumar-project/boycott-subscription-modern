import 'package:boycott_subscription/Bloc/bloc_model.dart';
import 'package:boycott_subscription/Ui/glass_surface.dart';
import 'package:boycott_subscription/Ui/miniPlayer.dart';
import 'package:boycott_subscription/app/di/injection.dart';
import 'package:boycott_subscription/features/analytics/cubit/analytics_cubit.dart';
import 'package:boycott_subscription/features/analytics/cubit/analytics_state.dart';
import 'package:boycott_subscription/features/analytics/models/analytics_models.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_cubit.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_state.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';

/// User Listening Statistics screen backed by [AnalyticsCubit]
/// (`GET /api/analytics/summary/`).
class AnalyticsPage extends StatefulWidget {
  const AnalyticsPage({super.key, required this.player, this.analyticsCubit});

  final AudioPlayer player;
  final AnalyticsCubit? analyticsCubit;

  @override
  State<AnalyticsPage> createState() => _AnalyticsPageState();
}

class _AnalyticsPageState extends State<AnalyticsPage> {
  AnalyticsCubit? _cubit;
  bool _initialized = false;

  static T? _maybeRead<T extends Object>(BuildContext context) {
    try {
      return context.read<T>();
    } catch (_) {
      return null;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) {
      return;
    }
    _initialized = true;
    _cubit =
        widget.analyticsCubit ??
        _maybeRead<AnalyticsCubit>(context) ??
        (sl.isRegistered<AnalyticsCubit>() ? sl<AnalyticsCubit>() : null);
    final authCubit =
        _maybeRead<AuthCubit>(context) ??
        (sl.isRegistered<AuthCubit>() ? sl<AuthCubit>() : null);
    if (authCubit?.state is! AuthUnauthenticated) {
      _cubit?.loadSummary();
    }
  }

  Widget _buildStatCard(
    BuildContext context, {
    required String label,
    required String value,
    required IconData icon,
    required int activeColor,
    required bool isdark,
  }) {
    final accent = Color(activeColor);
    return GlassSurface(
      isDark: isdark,
      borderRadius: 20,
      blur: 22,
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: isdark ? 0.22 : 0.14),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(icon, color: accent, size: 24),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  value,
                  style: TextStyle(
                    color: GlassPalette.primaryText(isdark),
                    fontWeight: FontWeight.w800,
                    fontSize: 21,
                    letterSpacing: -0.3,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 13,
                    color: GlassPalette.secondaryText(isdark),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBreakdownSection(
    BuildContext context, {
    required String title,
    required List<(String, int)> entries,
    required int activeColor,
    required bool isdark,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Text(
            title,
            style: TextStyle(
              color: Color(activeColor),
              fontWeight: FontWeight.w900,
              fontSize: 20,
            ),
          ),
        ),
        if (entries.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Text('No entries recorded yet.'),
          )
        else
          ...entries.map((entry) {
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: GlassSurface(
                isDark: isdark,
                borderRadius: 18,
                blur: 20,
                child: ListTile(
                  title: Text(
                    entry.$1.isEmpty ? 'Unknown' : entry.$1,
                    style: TextStyle(
                      color: GlassPalette.primaryText(isdark),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  trailing: Text(
                    '${entry.$2} plays',
                    style: TextStyle(
                      color: Color(activeColor),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            );
          }),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final cubit = _cubit;
    return BlocBuilder<ActiveColor, int>(
      builder: (context, activeColor) {
        return BlocBuilder<Apptheam, bool>(
          builder: (context, isdark) {
            return Scaffold(
              backgroundColor: Colors.transparent,
              appBar: AppBar(
                backgroundColor: Colors.transparent,
                flexibleSpace: GlassAppBarBackground(isDark: isdark),
                title: Text(
                  'Listening Stats',
                  style: TextStyle(
                    color: Color(activeColor),
                    fontWeight: FontWeight.bold,
                    fontSize: 22,
                  ),
                ),
                actions: [
                  if (cubit != null)
                    BlocBuilder<AnalyticsCubit, AnalyticsState>(
                      bloc: cubit,
                      builder: (context, state) {
                        return IconButton(
                          tooltip: 'Refresh Stats',
                          onPressed: state.isRefreshing
                              ? null
                              : () => cubit.refresh(),
                          icon: Icon(Icons.refresh, color: Color(activeColor)),
                        );
                      },
                    ),
                ],
              ),
              body: GlassBackdrop(
                isDark: isdark,
                accentColor: Color(activeColor),
                child: Stack(
                  children: [
                    if (cubit == null)
                      const Center(child: Text('Analytics service unavailable'))
                    else
                      BlocBuilder<AnalyticsCubit, AnalyticsState>(
                        bloc: cubit,
                        builder: (context, state) {
                          if (state.status == AnalyticsStatus.unauthenticated) {
                            return Center(
                              child: Padding(
                                padding: const EdgeInsets.all(24),
                                child: Text(
                                  state.error?.message ??
                                      'Sign in to view your listening statistics.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(color: Color(activeColor)),
                                ),
                              ),
                            );
                          }

                          if (state.isLoading && !state.hasSummary) {
                            return const Center(
                              child: CircularProgressIndicator(),
                            );
                          }

                          if (!state.hasSummary &&
                              (state.status == AnalyticsStatus.error ||
                                  state.status == AnalyticsStatus.offline)) {
                            return Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    state.error?.message ??
                                        'Unable to load listening statistics.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(color: Color(activeColor)),
                                  ),
                                  const SizedBox(height: 12),
                                  ElevatedButton(
                                    onPressed: () => cubit.refresh(),
                                    child: const Text('Retry'),
                                  ),
                                ],
                              ),
                            );
                          }

                          final summary = state.summary;
                          if (summary == null ||
                              state.status == AnalyticsStatus.empty) {
                            return ListView(
                              padding: const EdgeInsets.fromLTRB(
                                24,
                                24,
                                24,
                                96,
                              ),
                              children: [
                                const SizedBox(height: 48),
                                Icon(
                                  Icons.bar_chart_rounded,
                                  size: 56,
                                  color: Color(activeColor),
                                ),
                                const SizedBox(height: 16),
                                Text(
                                  'No listening statistics yet',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: Color(activeColor),
                                    fontWeight: FontWeight.bold,
                                    fontSize: 18,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                const Text(
                                  'Listen to tracks and save music to see your plays, minutes, top languages, and top artists here.',
                                  textAlign: TextAlign.center,
                                ),
                              ],
                            );
                          }

                          return _buildSummaryBody(
                            context,
                            state: state,
                            summary: summary,
                            activeColor: activeColor,
                            isdark: isdark,
                          );
                        },
                      ),
                    Align(
                      alignment: const Alignment(0.0, 0.95),
                      child: Miniplayer(
                        player: widget.player,
                        color: Color(activeColor),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildSummaryBody(
    BuildContext context, {
    required AnalyticsState state,
    required AnalyticsSummary summary,
    required int activeColor,
    required bool isdark,
  }) {
    final minutesFormatted =
        summary.listeningMinutes == summary.listeningMinutes.roundToDouble()
        ? summary.listeningMinutes.toStringAsFixed(0)
        : summary.listeningMinutes.toStringAsFixed(1);

    return ListView(
      padding: const EdgeInsets.only(bottom: 96),
      children: [
        if (state.isFromCache || state.status == AnalyticsStatus.offline)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: GlassSurface(
              isDark: isdark,
              borderRadius: 16,
              blur: 20,
              tint: Color(activeColor),
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Icon(Icons.cloud_off_outlined, color: Color(activeColor)),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'Showing cached listening stats while offline.',
                    ),
                  ),
                ],
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
          child: Column(
            children: [
              _buildStatCard(
                context,
                label: 'Qualified Plays',
                value: '${summary.qualifiedPlays}',
                icon: Icons.play_circle_outline,
                activeColor: activeColor,
                isdark: isdark,
              ),
              const SizedBox(height: 10),
              _buildStatCard(
                context,
                label: 'Listening Minutes',
                value: minutesFormatted,
                icon: Icons.schedule,
                activeColor: activeColor,
                isdark: isdark,
              ),
              const SizedBox(height: 10),
              LayoutBuilder(
                builder: (context, constraints) {
                  final favoritesCard = _buildStatCard(
                    context,
                    label: 'Favorites',
                    value: '${summary.favoritesCount}',
                    icon: Icons.favorite_border,
                    activeColor: activeColor,
                    isdark: isdark,
                  );
                  final albumsCard = _buildStatCard(
                    context,
                    label: 'Saved Albums',
                    value: '${summary.savedAlbumsCount}',
                    icon: Icons.album_outlined,
                    activeColor: activeColor,
                    isdark: isdark,
                  );
                  if (constraints.maxWidth < 360) {
                    return Column(
                      children: [
                        favoritesCard,
                        const SizedBox(height: 10),
                        albumsCard,
                      ],
                    );
                  }
                  return Row(
                    children: [
                      Expanded(child: favoritesCard),
                      const SizedBox(width: 10),
                      Expanded(child: albumsCard),
                    ],
                  );
                },
              ),
              const SizedBox(height: 10),
              _buildStatCard(
                context,
                label: 'Followed Artists',
                value: '${summary.followedArtistsCount}',
                icon: Icons.person_outline,
                activeColor: activeColor,
                isdark: isdark,
              ),
            ],
          ),
        ),
        _buildBreakdownSection(
          context,
          title: 'Top Languages',
          entries: summary.topLanguages
              .map((entry) => (entry.language, entry.plays))
              .toList(growable: false),
          activeColor: activeColor,
          isdark: isdark,
        ),
        _buildBreakdownSection(
          context,
          title: 'Top Artists',
          entries: summary.topArtists
              .map((entry) => (entry.name, entry.plays))
              .toList(growable: false),
          activeColor: activeColor,
          isdark: isdark,
        ),
      ],
    );
  }
}
