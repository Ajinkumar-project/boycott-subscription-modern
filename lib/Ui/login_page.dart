import 'dart:async';

import 'package:boycott_subscription/Bloc/bloc_model.dart';
import 'package:boycott_subscription/Ui/auth_form_helpers.dart';
import 'package:boycott_subscription/Ui/glass_surface.dart';
import 'package:boycott_subscription/Ui/register_page.dart';
import 'package:boycott_subscription/Ui/support_report_page.dart';
import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_cubit.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_state.dart';
import 'package:boycott_subscription/features/auth/models/auth_operation.dart';
import 'package:boycott_subscription/features/settings/models/glass_appearance.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

/// Sign-in screen integrated with [AuthCubit] and [AuthInputValidator].
class LoginPage extends StatefulWidget {
  const LoginPage({super.key, this.authCubit});

  final AuthCubit? authCubit;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();

  bool _obscurePassword = true;
  bool _hasCompletedPop = false;
  ValidationFailure? _localValidationFailure;
  Timer? _rateLimitTimer;
  int _rateLimitRemainingSeconds = 0;

  AuthCubit? get _authCubit =>
      widget.authCubit ?? maybeReadAuthDependency<AuthCubit>(context);

  @override
  void dispose() {
    _rateLimitTimer?.cancel();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _startRateLimitCountdown(Duration? retryAfter) {
    final seconds = retryAfter == null || retryAfter.inSeconds <= 0
        ? 30
        : retryAfter.inSeconds;
    _rateLimitTimer?.cancel();
    setState(() {
      _rateLimitRemainingSeconds = seconds;
    });
    _rateLimitTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_rateLimitRemainingSeconds <= 1) {
        timer.cancel();
        setState(() {
          _rateLimitRemainingSeconds = 0;
        });
      } else {
        setState(() {
          _rateLimitRemainingSeconds -= 1;
        });
      }
    });
  }

  void _clearLocalValidation() {
    if (_localValidationFailure != null) {
      setState(() {
        _localValidationFailure = null;
      });
    }
  }

  void _submit(AuthState state) {
    if (state.isBusy || _rateLimitRemainingSeconds > 0) {
      return;
    }
    final email = _emailController.text.trim();
    final password = _passwordController.text;
    final validation = AuthInputValidator.validateLogin(
      email: email,
      password: password,
    );
    if (validation != null) {
      setState(() {
        _localValidationFailure = validation;
      });
      return;
    }
    setState(() {
      _localValidationFailure = null;
    });
    _authCubit?.login(email: email, password: password);
  }

  void _showSignInHelp(BuildContext context, bool isDark, Color accent) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        return Padding(
          padding: const EdgeInsets.all(16),
          child: GlassSurface(
            isDark: isDark,
            role: GlassSurfaceRole.sheet,
            borderRadius: 28,
            strongBorder: true,
            padding: const EdgeInsets.all(22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Icons.help_outline_rounded, color: accent),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Need Help Signing In?',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: GlassPalette.primaryText(isDark),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  'Self-service password reset and email verification are not yet enabled on this server. '
                  'Double-check your email and password, or contact support if you need help accessing your account.',
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.45,
                    color: GlassPalette.secondaryText(isDark),
                  ),
                ),
                const SizedBox(height: 18),
                FilledButton.icon(
                  onPressed: () {
                    Navigator.of(sheetContext).pop();
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const SupportReportPage(),
                      ),
                    );
                  },
                  icon: const Icon(Icons.support_agent_rounded, size: 18),
                  label: const Text('Contact Support'),
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: () => Navigator.of(sheetContext).pop(),
                  child: const Text('Close'),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<ActiveColor, int>(
      builder: (context, activeColor) {
        final color = Color(activeColor);
        return BlocBuilder<Apptheam, bool>(
          builder: (context, isDark) {
            final cubit = _authCubit;
            return Scaffold(
              backgroundColor: Colors.transparent,
              appBar: AppBar(
                backgroundColor: Colors.transparent,
                flexibleSpace: GlassAppBarBackground(isDark: isDark),
                elevation: 0,
                leading: IconButton(
                  tooltip: 'Back',
                  icon: Icon(Icons.arrow_back, color: color),
                  onPressed: () => Navigator.maybePop(context),
                ),
                title: Text(
                  'Sign In',
                  style: TextStyle(
                    color: color,
                    fontWeight: FontWeight.bold,
                    fontSize: 20,
                  ),
                ),
              ),
              body: GlassBackdrop(
                isDark: isDark,
                accentColor: color,
                child: cubit == null
                    ? const Center(
                        child: Text(
                          'Authentication service is not available.',
                          style: TextStyle(color: Colors.grey),
                        ),
                      )
                    : BlocConsumer<AuthCubit, AuthState>(
                        bloc: cubit,
                        listener: (context, state) {
                          final failure = state.failure;
                          if (failure is RateLimitFailure) {
                            _startRateLimitCountdown(failure.retryAfter);
                          }
                          if (state is AuthAuthenticated && !_hasCompletedPop) {
                            _hasCompletedPop = true;
                            Navigator.maybePop(context, true);
                          }
                        },
                        builder: (context, state) {
                          final activeFailure =
                              _localValidationFailure ?? state.failure;
                          final emailError = extractAuthFieldError(
                            activeFailure,
                            const <String>['email'],
                          );
                          final passwordError = extractAuthFieldError(
                            activeFailure,
                            const <String>['password'],
                          );
                          final rawBanner = extractAuthBannerError(
                            activeFailure,
                            handledFieldKeys: const <String>{
                              'email',
                              'password',
                            },
                          );
                          final bannerMessage =
                              activeFailure is RateLimitFailure &&
                                  _rateLimitRemainingSeconds > 0
                              ? formatRateLimitMessage(
                                  _rateLimitRemainingSeconds,
                                  activeFailure.message,
                                )
                              : rawBanner;

                          final isSubmitDisabled =
                              state.isBusy || _rateLimitRemainingSeconds > 0;
                          final textColor = GlassPalette.primaryText(isDark);
                          final subtextColor = GlassPalette.secondaryText(
                            isDark,
                          );

                          return SafeArea(
                            child: Center(
                              child: SingleChildScrollView(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 20,
                                  vertical: 24,
                                ),
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 440,
                                  ),
                                  child: GlassSurface(
                                    isDark: isDark,
                                    borderRadius: 28,
                                    blur: 28,
                                    strongBorder: true,
                                    tint: color,
                                    padding: const EdgeInsets.all(24),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Center(
                                          child: GlassSurface(
                                            isDark: isDark,
                                            role: GlassSurfaceRole.control,
                                            borderRadius: 20,
                                            tint: color,
                                            width: 64,
                                            height: 64,
                                            child: Icon(
                                              Icons.music_note_rounded,
                                              size: 34,
                                              color: color,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(height: 14),
                                        Text(
                                          'Welcome Back',
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontSize: 22,
                                            fontWeight: FontWeight.bold,
                                            color: textColor,
                                          ),
                                        ),
                                        const SizedBox(height: 6),
                                        Text(
                                          'Sign in to access your library, synced preferences, and offline music.',
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontSize: 13,
                                            color: subtextColor,
                                          ),
                                        ),
                                        const SizedBox(height: 20),
                                        if (bannerMessage != null) ...[
                                          AuthErrorBanner(
                                            message: bannerMessage,
                                            isDark: isDark,
                                          ),
                                          const SizedBox(height: 16),
                                        ],
                                        TextField(
                                          key: const ValueKey(
                                            'login_email_field',
                                          ),
                                          controller: _emailController,
                                          enabled: !state.isBusy,
                                          keyboardType:
                                              TextInputType.emailAddress,
                                          textInputAction: TextInputAction.next,
                                          onChanged: (_) =>
                                              _clearLocalValidation(),
                                          style: TextStyle(color: textColor),
                                          decoration: InputDecoration(
                                            labelText: 'Email Address',
                                            hintText: 'listener@example.com',
                                            prefixIcon: const Icon(
                                              Icons.email_outlined,
                                            ),
                                            errorText: emailError,
                                            filled: true,
                                            fillColor: GlassPalette.inputFill(
                                              isDark,
                                            ),
                                            border: OutlineInputBorder(
                                              borderRadius:
                                                  BorderRadius.circular(14),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(height: 16),
                                        TextField(
                                          key: const ValueKey(
                                            'login_password_field',
                                          ),
                                          controller: _passwordController,
                                          enabled: !state.isBusy,
                                          obscureText: _obscurePassword,
                                          textInputAction: TextInputAction.done,
                                          onChanged: (_) =>
                                              _clearLocalValidation(),
                                          onSubmitted: (_) => _submit(state),
                                          style: TextStyle(color: textColor),
                                          decoration: InputDecoration(
                                            labelText: 'Password',
                                            prefixIcon: const Icon(
                                              Icons.lock_outline,
                                            ),
                                            errorText: passwordError,
                                            filled: true,
                                            fillColor: GlassPalette.inputFill(
                                              isDark,
                                            ),
                                            border: OutlineInputBorder(
                                              borderRadius:
                                                  BorderRadius.circular(14),
                                            ),
                                            suffixIcon: IconButton(
                                              key: const ValueKey(
                                                'login_toggle_password',
                                              ),
                                              tooltip: _obscurePassword
                                                  ? 'Show password'
                                                  : 'Hide password',
                                              icon: Icon(
                                                _obscurePassword
                                                    ? Icons.visibility_outlined
                                                    : Icons
                                                          .visibility_off_outlined,
                                              ),
                                              onPressed: () {
                                                setState(() {
                                                  _obscurePassword =
                                                      !_obscurePassword;
                                                });
                                              },
                                            ),
                                          ),
                                        ),
                                        const SizedBox(height: 22),
                                        ElevatedButton(
                                          key: const ValueKey(
                                            'login_submit_button',
                                          ),
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: color,
                                            foregroundColor: Colors.white,
                                            padding: const EdgeInsets.symmetric(
                                              vertical: 14,
                                            ),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                            ),
                                          ),
                                          onPressed: isSubmitDisabled
                                              ? null
                                              : () => _submit(state),
                                          child: state.isBusy
                                              ? const SizedBox(
                                                  width: 20,
                                                  height: 20,
                                                  child:
                                                      CircularProgressIndicator(
                                                        strokeWidth: 2,
                                                        color: Colors.white,
                                                      ),
                                                )
                                              : Text(
                                                  _rateLimitRemainingSeconds > 0
                                                      ? 'Wait ${_rateLimitRemainingSeconds}s'
                                                      : 'Sign In',
                                                  style: const TextStyle(
                                                    fontSize: 16,
                                                    fontWeight: FontWeight.bold,
                                                  ),
                                                ),
                                        ),
                                        const SizedBox(height: 16),
                                        Wrap(
                                          alignment: WrapAlignment.center,
                                          crossAxisAlignment:
                                              WrapCrossAlignment.center,
                                          spacing: 4,
                                          children: [
                                            Text(
                                              "Don't have an account?",
                                              style: TextStyle(
                                                color: subtextColor,
                                                fontSize: 13,
                                              ),
                                            ),
                                            TextButton(
                                              key: const ValueKey(
                                                'login_switch_to_register',
                                              ),
                                              onPressed: state.isBusy
                                                  ? null
                                                  : () {
                                                      Navigator.pushReplacement(
                                                        context,
                                                        MaterialPageRoute(
                                                          builder: (_) =>
                                                              RegisterPage(
                                                                authCubit:
                                                                    _authCubit,
                                                              ),
                                                        ),
                                                      );
                                                    },
                                              child: Text(
                                                'Create Account',
                                                style: TextStyle(
                                                  color: color,
                                                  fontWeight: FontWeight.bold,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 4),
                                        TextButton(
                                          key: const ValueKey(
                                            'login_help_button',
                                          ),
                                          onPressed: () => _showSignInHelp(
                                            context,
                                            isDark,
                                            color,
                                          ),
                                          child: Text(
                                            'Need help signing in?',
                                            style: TextStyle(
                                              color: subtextColor,
                                              fontSize: 12.5,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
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
}
