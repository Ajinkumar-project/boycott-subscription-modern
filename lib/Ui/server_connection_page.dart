import 'dart:async';
import 'dart:math' as math;

import 'package:boycott_subscription/Bloc/bloc_model.dart';
import 'package:boycott_subscription/Ui/downloads_page.dart';
import 'package:boycott_subscription/Ui/glass_surface.dart';
import 'package:boycott_subscription/app/di/injection.dart';
import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/features/health/repositories/health_repository.dart';
import 'package:boycott_subscription/features/settings/models/glass_appearance.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';

/// Real startup / cold-start wake-up states backed by `GET /api/health/`.
enum ConnectionStage {
  connecting,
  wakingUp,
  securing,
  loadingLibrary,
  preparing,
  connected,
  timeout,
  serverUnavailable,
  networkUnavailable,
}

/// Branded Liquid Glass startup and backend wake-up experience.
///
/// Only intended for cold-start or explicit reconnection flows — never for
/// ordinary in-app navigation.
class ServerConnectionPage extends StatefulWidget {
  const ServerConnectionPage({
    super.key,
    required this.healthRepository,
    required this.onConnected,
    this.maxWait = const Duration(seconds: 60),
    this.pollInterval = const Duration(seconds: 4),
    this.onOpenOfflineLibrary,
    this.player,
  });

  final HealthRepository healthRepository;
  final VoidCallback onConnected;
  final Duration maxWait;
  final Duration pollInterval;
  final VoidCallback? onOpenOfflineLibrary;
  final AudioPlayer? player;

  @override
  State<ServerConnectionPage> createState() => _ServerConnectionPageState();
}

class _ServerConnectionPageState extends State<ServerConnectionPage>
    with SingleTickerProviderStateMixin {
  static const List<String> _quotes = <String>[
    'Warming up the amplifiers for your next favorite track.',
    'Great music is worth a few seconds of silence.',
    'Tuning the glass acoustics and checking your catalog.',
    'Free servers sleep between sets — ours is stepping back on stage.',
    'Every great playlist starts with a single note.',
  ];

  late final AnimationController _waveController;
  Timer? _elapsedTimer;
  ConnectionStage _stage = ConnectionStage.connecting;
  int _elapsedSeconds = 0;
  int _quoteIndex = 0;
  String? _errorDetail;
  bool _disposed = false;
  bool _running = false;
  bool _connectedTriggered = false;

  @override
  void initState() {
    super.initState();
    _waveController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat();
    unawaited(_startConnectionLoop());
  }

  @override
  void dispose() {
    _disposed = true;
    _elapsedTimer?.cancel();
    _waveController.dispose();
    super.dispose();
  }

  bool get _isErrorStage =>
      _stage == ConnectionStage.timeout ||
      _stage == ConnectionStage.serverUnavailable ||
      _stage == ConnectionStage.networkUnavailable;

  Future<void> _startConnectionLoop() async {
    if (_running || _disposed) return;
    _running = true;
    _elapsedTimer?.cancel();
    setState(() {
      _stage = ConnectionStage.connecting;
      _elapsedSeconds = 0;
      _errorDetail = null;
    });

    final startTime = DateTime.now();
    _elapsedTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_disposed || !mounted || _isErrorStage) return;
      final elapsed = DateTime.now().difference(startTime).inSeconds;
      setState(() {
        _elapsedSeconds = elapsed;
        if (elapsed > 0 && elapsed % 6 == 0) {
          _quoteIndex = (_quoteIndex + 1) % _quotes.length;
        }
        if (_stage == ConnectionStage.connecting && elapsed >= 3) {
          _stage = ConnectionStage.wakingUp;
        } else if (_stage == ConnectionStage.wakingUp && elapsed >= 20) {
          _stage = ConnectionStage.securing;
        }
      });
    });

    try {
      while (!_disposed) {
        try {
          final status = await widget.healthRepository.checkHealth();
          if (_disposed) return;
          if (status.isHealthy) {
            setState(() => _stage = ConnectionStage.loadingLibrary);
            await Future<void>.delayed(const Duration(milliseconds: 220));
            if (_disposed) return;
            setState(() => _stage = ConnectionStage.preparing);
            await Future<void>.delayed(const Duration(milliseconds: 220));
            if (_disposed) return;
            setState(() => _stage = ConnectionStage.connected);
            _elapsedTimer?.cancel();
            if (!_connectedTriggered) {
              _connectedTriggered = true;
              await Future<void>.delayed(const Duration(milliseconds: 250));
              if (!_disposed && mounted) {
                widget.onConnected();
              }
            }
            return;
          }
          _errorDetail =
              'Server responded (${status.status}) with database ${status.database}.';
        } catch (error) {
          if (_disposed) return;
          if (error is NetworkFailure) {
            _stage = ConnectionStage.networkUnavailable;
            _errorDetail = error.message;
            _elapsedTimer?.cancel();
            setState(() {});
            return;
          }
          if (error is ServerFailure) {
            _errorDetail = error.message;
          } else {
            _errorDetail = 'Waiting for the music server to wake up.';
          }
        }

        final elapsed = DateTime.now().difference(startTime);
        if (elapsed >= widget.maxWait) {
          _elapsedTimer?.cancel();
          setState(() {
            _stage =
                _errorDetail != null &&
                    _errorDetail!.toLowerCase().contains('database')
                ? ConnectionStage.serverUnavailable
                : ConnectionStage.timeout;
          });
          return;
        }

        if (_stage == ConnectionStage.connecting) {
          setState(() => _stage = ConnectionStage.wakingUp);
        }
        await Future<void>.delayed(widget.pollInterval);
      }
    } finally {
      _running = false;
    }
  }

  String _stageTitle(ConnectionStage stage) => switch (stage) {
    ConnectionStage.connecting => 'Connecting to Boycott Sub',
    ConnectionStage.wakingUp => 'Waking up the music server',
    ConnectionStage.securing => 'Securing your connection',
    ConnectionStage.loadingLibrary => 'Loading your library',
    ConnectionStage.preparing => 'Preparing playback engine',
    ConnectionStage.connected => 'Ready to play',
    ConnectionStage.timeout => 'Server took too long to respond',
    ConnectionStage.serverUnavailable => 'Server is temporarily unavailable',
    ConnectionStage.networkUnavailable => 'No network connection',
  };

  String _stageSubtitle(ConnectionStage stage) => switch (stage) {
    ConnectionStage.connecting => 'Checking server status...',
    ConnectionStage.wakingUp =>
      'Cold starts can take up to 60 seconds. Thanks for waiting.',
    ConnectionStage.securing =>
      'Almost there — verifying API health and database readiness.',
    ConnectionStage.loadingLibrary => 'Syncing your catalog and preferences.',
    ConnectionStage.preparing => 'Setting up Liquid Glass workspace.',
    ConnectionStage.connected => 'Opening your music experience.',
    ConnectionStage.timeout =>
      _errorDetail ??
          'The backend did not become ready within 60 seconds. You can retry or browse your offline downloads.',
    ConnectionStage.serverUnavailable =>
      _errorDetail ??
          'The music API is currently unreachable. Please retry in a moment or listen offline.',
    ConnectionStage.networkUnavailable =>
      _errorDetail ??
          'Check your internet connection and retry, or listen to your saved offline library.',
  };

  double _progressValue() {
    if (_stage == ConnectionStage.connected) return 1.0;
    if (_stage == ConnectionStage.preparing) return 0.94;
    if (_stage == ConnectionStage.loadingLibrary) return 0.85;
    if (_isErrorStage) return 0.0;
    final ratio = _elapsedSeconds / math.max(1, widget.maxWait.inSeconds);
    return (0.12 + ratio * 0.68).clamp(0.12, 0.80);
  }

  void _openOfflineLibrary() {
    if (widget.onOpenOfflineLibrary != null) {
      widget.onOpenOfflineLibrary!();
      return;
    }
    final resolvedPlayer =
        widget.player ??
        (sl.isRegistered<AudioPlayer>() ? sl<AudioPlayer>() : AudioPlayer());
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DownloadsPage(player: resolvedPlayer),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    Color accent;
    try {
      accent = Color(context.watch<ActiveColor>().state);
    } catch (_) {
      accent = Theme.of(context).colorScheme.primary;
    }
    final appearance = resolveGlassAppearance(context);
    final primaryText = GlassPalette.primaryText(isDark);
    final secondaryText = GlassPalette.secondaryText(isDark);
    final mutedText = GlassPalette.mutedText(isDark);
    final progress = _progressValue();

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: GlassBackdrop(
        isDark: isDark,
        accentColor: accent,
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: GlassSurface(
                  isDark: isDark,
                  role: GlassSurfaceRole.dialog,
                  borderRadius: 32,
                  blur: 28,
                  strongBorder: true,
                  tint: _isErrorStage ? Colors.orangeAccent : accent,
                  padding: const EdgeInsets.all(28),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Brand mark + equalizer visualizer
                      GlassSurface(
                        isDark: isDark,
                        role: GlassSurfaceRole.control,
                        borderRadius: 24,
                        blur: 16,
                        tint: accent,
                        width: 82,
                        height: 82,
                        enableShadow: true,
                        child: Center(
                          child: _isErrorStage
                              ? Icon(
                                  Icons.wifi_off_rounded,
                                  size: 38,
                                  color: Colors.orangeAccent,
                                )
                              : _stage == ConnectionStage.connected
                              ? Icon(
                                  Icons.check_rounded,
                                  size: 40,
                                  color: accent,
                                )
                              : _EqualizerBars(
                                  controller: _waveController,
                                  color: accent,
                                  animate: appearance.shouldAnimate,
                                ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      Text(
                        'Boycott Sub',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.4,
                          color: accent,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _stageTitle(_stage),
                        key: const ValueKey('connection_stage_title'),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.4,
                          color: primaryText,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _stageSubtitle(_stage),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13.5,
                          height: 1.45,
                          color: secondaryText,
                        ),
                      ),
                      const SizedBox(height: 20),
                      if (!_isErrorStage) ...[
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              '${(progress * 100).round()}%',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: accent,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                            Text(
                              '${_elapsedSeconds}s elapsed',
                              style: TextStyle(
                                fontSize: 12,
                                color: mutedText,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(999),
                          child: LinearProgressIndicator(
                            value: progress,
                            minHeight: 5,
                            backgroundColor: isDark
                                ? Colors.white.withValues(alpha: 0.12)
                                : Colors.black.withValues(alpha: 0.08),
                            valueColor: AlwaysStoppedAnimation<Color>(accent),
                          ),
                        ),
                        const SizedBox(height: 16),
                        _ConnectionChecklist(
                          currentStage: _stage,
                          accentColor: accent,
                          isDark: isDark,
                        ),
                        const SizedBox(height: 16),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          decoration: BoxDecoration(
                            color: GlassPalette.subtleTint(isDark),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: GlassPalette.hairline(isDark),
                              width: 0.8,
                            ),
                          ),
                          child: AnimatedSwitcher(
                            duration: Duration(
                              milliseconds: appearance.shouldAnimate ? 320 : 0,
                            ),
                            child: Text(
                              '"${_quotes[_quoteIndex]}"',
                              key: ValueKey<int>(_quoteIndex),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontStyle: FontStyle.italic,
                                height: 1.4,
                                color: secondaryText,
                              ),
                            ),
                          ),
                        ),
                      ],
                      if (_isErrorStage) ...[
                        const SizedBox(height: 4),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            key: const ValueKey('connection_retry_button'),
                            onPressed: _startConnectionLoop,
                            icon: const Icon(Icons.refresh_rounded, size: 18),
                            label: const Text('Retry Connection'),
                          ),
                        ),
                      ],
                      const SizedBox(height: 14),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          key: const ValueKey('connection_offline_button'),
                          onPressed: _openOfflineLibrary,
                          icon: const Icon(
                            Icons.offline_pin_outlined,
                            size: 18,
                          ),
                          label: const Text('Open Offline Library'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _EqualizerBars extends StatelessWidget {
  const _EqualizerBars({
    required this.controller,
    required this.color,
    required this.animate,
  });

  final AnimationController controller;
  final Color color;
  final bool animate;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final t = animate ? controller.value * 2 * math.pi : 0.0;
        return Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: List<Widget>.generate(5, (index) {
            final phase = t + index * 0.9;
            final height = animate
                ? 14.0 + (math.sin(phase) * 0.5 + 0.5) * 24.0
                : const <double>[18, 28, 36, 24, 16][index];
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2.5),
              child: Container(
                width: 5,
                height: height,
                decoration: BoxDecoration(
                  color: color.withValues(
                    alpha: 0.72 + (index.isEven ? 0.28 : 0),
                  ),
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            );
          }),
        );
      },
    );
  }
}

class _ConnectionChecklist extends StatelessWidget {
  const _ConnectionChecklist({
    required this.currentStage,
    required this.accentColor,
    required this.isDark,
  });

  final ConnectionStage currentStage;
  final Color accentColor;
  final bool isDark;

  static const List<(ConnectionStage, String)> _steps = [
    (ConnectionStage.connecting, 'Connecting to server'),
    (ConnectionStage.wakingUp, 'Waking up backend'),
    (ConnectionStage.securing, 'Securing connection'),
    (ConnectionStage.loadingLibrary, 'Loading music library'),
    (ConnectionStage.preparing, 'Preparing playback engine'),
    (ConnectionStage.connected, 'Ready to listen'),
  ];

  @override
  Widget build(BuildContext context) {
    final activeIdx = _steps.indexWhere((s) => s.$1 == currentStage);
    final resolvedIdx = activeIdx < 0 ? 0 : activeIdx;
    final primaryText = GlassPalette.primaryText(isDark);
    final mutedText = GlassPalette.mutedText(isDark);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: GlassPalette.subtleTint(isDark),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: GlassPalette.hairline(isDark), width: 0.8),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: List<Widget>.generate(_steps.length, (i) {
          final isComplete =
              currentStage == ConnectionStage.connected || i < resolvedIdx;
          final isActive =
              currentStage != ConnectionStage.connected && i == resolvedIdx;

          return Padding(
            padding: EdgeInsets.only(bottom: i == _steps.length - 1 ? 0 : 8),
            child: Row(
              children: [
                SizedBox(
                  width: 18,
                  height: 18,
                  child: isComplete
                      ? Icon(
                          Icons.check_circle_rounded,
                          size: 16,
                          color: accentColor,
                        )
                      : isActive
                      ? Center(
                          child: Container(
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: accentColor,
                              boxShadow: [
                                BoxShadow(
                                  color: accentColor.withValues(alpha: 0.55),
                                  blurRadius: 8,
                                ),
                              ],
                            ),
                          ),
                        )
                      : Center(
                          child: Container(
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: mutedText.withValues(alpha: 0.6),
                                width: 1.4,
                              ),
                            ),
                          ),
                        ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _steps[i].$2,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: isActive || isComplete
                          ? FontWeight.w600
                          : FontWeight.w400,
                      color: isActive || isComplete ? primaryText : mutedText,
                    ),
                  ),
                ),
              ],
            ),
          );
        }),
      ),
    );
  }
}
