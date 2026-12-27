import 'dart:async';

import 'package:boycott_subscription/Bloc/bloc_model.dart';
import 'package:boycott_subscription/Ui/auth_form_helpers.dart';
import 'package:boycott_subscription/Ui/register_page.dart';
import 'package:boycott_subscription/core/errors/app_failure.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_cubit.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_state.dart';
import 'package:boycott_subscription/features/auth/models/auth_operation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

const Color _bgDark = Color(0xff121212);
const Color _cardDark = Color(0xff1e1e1e);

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

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<ActiveColor, int>(
      builder: (context, activeColor) {
        final color = Color(activeColor);
        return BlocBuilder<Apptheam, bool>(
          builder: (context, isDark) {
            final cubit = _authCubit;
            return Scaffold(
              backgroundColor: isDark ? _bgDark : Colors.white,
              appBar: AppBar(
                backgroundColor: isDark ? _bgDark : Colors.white,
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
              body: cubit == null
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
                          handledFieldKeys: const <String>{'email', 'password'},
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
                        final cardBg = isDark
                            ? _cardDark
                            : Colors.grey.shade100;
                        final textColor = isDark
                            ? Colors.white
                            : Colors.black87;
                        final subtextColor = isDark
                            ? Colors.white70
                            : Colors.black54;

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
                                child: Card(
                                  color: cardBg,
                                  elevation: 0,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.all(24),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.music_note_rounded,
                                          size: 48,
                                          color: color,
                                        ),
                                        const SizedBox(height: 12),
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
                                            fillColor: isDark
                                                ? Colors.black26
                                                : Colors.white,
                                            border: OutlineInputBorder(
                                              borderRadius:
                                                  BorderRadius.circular(12),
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
                                            fillColor: isDark
                                                ? Colors.black26
                                                : Colors.white,
                                            border: OutlineInputBorder(
                                              borderRadius:
                                                  BorderRadius.circular(12),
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
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            );
          },
        );
      },
    );
  }
}
