import 'package:boycott_subscription/Bloc/bloc_model.dart';
import 'package:boycott_subscription/Ui/login_page.dart';
import 'package:boycott_subscription/Ui/register_page.dart';
import 'package:boycott_subscription/core/network/models/auth_models.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_cubit.dart';
import 'package:boycott_subscription/features/auth/cubit/auth_state.dart';
import 'package:boycott_subscription/features/auth/models/auth_operation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

const Color _bgDark = Color(0xff121212);
const Color _cardDark = Color(0xff1e1e1e);

T? _maybeRead<T>(BuildContext context) {
  try {
    return context.read<T>();
  } catch (_) {
    return null;
  }
}

/// Account & Profile management screen for Boycott Sub.
class AccountPage extends StatefulWidget {
  const AccountPage({super.key, this.authCubit});

  final AuthCubit? authCubit;

  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  AuthCubit? get _authCubit =>
      widget.authCubit ?? _maybeRead<AuthCubit>(context);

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
                title: Text(
                  'Account & Profile',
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
              body: cubit == null
                  ? _buildFallbackMessage(
                      'Authentication service is not available.',
                    )
                  : BlocConsumer<AuthCubit, AuthState>(
                      bloc: cubit,
                      listener: (context, state) {
                        if (state.failure != null) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(state.failure!.message),
                              backgroundColor: Colors.redAccent,
                            ),
                          );
                        } else if (state is AuthAuthenticated &&
                            state.lastCompletedOperation ==
                                AuthOperationType.updateProfile) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Profile updated successfully.'),
                              backgroundColor: Colors.green,
                            ),
                          );
                        } else if (state is AuthAuthenticated &&
                            state.lastCompletedOperation ==
                                AuthOperationType.changePassword) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Password changed successfully.'),
                              backgroundColor: Colors.green,
                            ),
                          );
                        }
                      },
                      builder: (context, state) {
                        final user = state.user;
                        if (state is AuthUnauthenticated || user == null) {
                          return _buildSignedOutView(context, isDark, color);
                        }
                        return _buildSignedInView(
                          context,
                          user,
                          state,
                          isDark,
                          color,
                        );
                      },
                    ),
            );
          },
        );
      },
    );
  }

  Widget _buildFallbackMessage(String message) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Text(
          message,
          style: const TextStyle(color: Colors.grey, fontSize: 16),
          textAlign: TextAlign.center,
        ),
      ),
    );
  }

  Widget _buildSignedOutView(BuildContext context, bool isDark, Color color) {
    final textColor = isDark ? Colors.white : Colors.black87;
    final authCubit = _authCubit;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.account_circle_outlined,
              size: 80,
              color: color.withValues(alpha: 0.8),
            ),
            const SizedBox(height: 16),
            Text(
              'Not Signed In',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
                color: textColor,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Sign in to synchronize your playlists, preferences, listening history, and offline music.',
              textAlign: TextAlign.center,
              style: TextStyle(color: isDark ? Colors.white70 : Colors.black54),
            ),
            const SizedBox(height: 24),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              alignment: WrapAlignment.center,
              children: [
                ElevatedButton.icon(
                  key: const ValueKey('account_sign_in_button'),
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => LoginPage(authCubit: authCubit),
                      ),
                    );
                  },
                  icon: const Icon(Icons.login),
                  label: const Text('Sign In'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: color,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 12,
                    ),
                  ),
                ),
                OutlinedButton.icon(
                  key: const ValueKey('account_create_account_button'),
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => RegisterPage(authCubit: authCubit),
                      ),
                    );
                  },
                  icon: const Icon(Icons.person_add_alt_1),
                  label: const Text('Create Account'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: color,
                    side: BorderSide(color: color),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 12,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextButton.icon(
              onPressed: () {
                Navigator.maybePop(context);
              },
              icon: const Icon(Icons.arrow_back),
              label: const Text('Back to Home'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSignedInView(
    BuildContext context,
    UserProfile user,
    AuthState authState,
    bool isDark,
    Color color,
  ) {
    final isMutating = authState is AuthOperationInProgress;
    final cardBg = isDark ? _cardDark : Colors.grey.shade100;
    final textColor = isDark ? Colors.white : Colors.black87;
    final subtextColor = isDark ? Colors.white70 : Colors.black54;

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Profile header card
              Card(
                color: cardBg,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                elevation: 0,
                child: Padding(
                  padding: const EdgeInsets.all(20.0),
                  child: Row(
                    children: [
                      Builder(
                        builder: (context) {
                          final rawName = user.displayName?.trim() ?? '';
                          final fallbackSource = rawName.isNotEmpty
                              ? rawName
                              : user.email.trim();
                          final initial = fallbackSource.isNotEmpty
                              ? fallbackSource.characters.first.toUpperCase()
                              : '?';
                          final fallbackAvatar = Text(
                            initial,
                            style: TextStyle(
                              fontSize: 28,
                              fontWeight: FontWeight.bold,
                              color: color,
                            ),
                          );
                          final avatarUrl = user.avatarUrl?.trim() ?? '';
                          return CircleAvatar(
                            radius: 36,
                            backgroundColor: color.withValues(alpha: 0.2),
                            child: avatarUrl.isNotEmpty
                                ? ClipOval(
                                    child: Image.network(
                                      avatarUrl,
                                      width: 72,
                                      height: 72,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, _, _) => fallbackAvatar,
                                    ),
                                  )
                                : fallbackAvatar,
                          );
                        },
                      ),
                      const SizedBox(width: 20),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              user.displayName ?? 'Music Listener',
                              style: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.bold,
                                color: textColor,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              user.email,
                              style: TextStyle(
                                fontSize: 14,
                                color: subtextColor,
                              ),
                            ),
                            if (user.dateJoined != null) ...[
                              const SizedBox(height: 6),
                              Text(
                                'Member since ${user.dateJoined!.year}-${user.dateJoined!.month.toString().padLeft(2, '0')}',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: subtextColor,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),

              // Profile actions card
              Card(
                color: cardBg,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                elevation: 0,
                child: Column(
                  children: [
                    ListTile(
                      leading: Icon(Icons.edit_outlined, color: color),
                      title: Text(
                        'Edit Profile',
                        style: TextStyle(
                          color: textColor,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: Text(
                        'Update display name, email, or avatar',
                        style: TextStyle(color: subtextColor, fontSize: 13),
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: isMutating
                          ? null
                          : () => _showEditProfileDialog(context, user),
                    ),
                    Divider(
                      height: 1,
                      indent: 56,
                      endIndent: 16,
                      color: isDark ? Colors.white12 : Colors.black12,
                    ),
                    ListTile(
                      leading: Icon(Icons.lock_outline, color: color),
                      title: Text(
                        'Change Password',
                        style: TextStyle(
                          color: textColor,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: Text(
                        'Update your login security credentials',
                        style: TextStyle(color: subtextColor, fontSize: 13),
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: isMutating
                          ? null
                          : () => _showChangePasswordDialog(context),
                    ),
                    Divider(
                      height: 1,
                      indent: 56,
                      endIndent: 16,
                      color: isDark ? Colors.white12 : Colors.black12,
                    ),
                    ListTile(
                      leading: const Icon(
                        Icons.logout,
                        color: Colors.orangeAccent,
                      ),
                      title: const Text(
                        'Log Out',
                        style: TextStyle(
                          color: Colors.orangeAccent,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: Text(
                        'Sign out on this device',
                        style: TextStyle(color: subtextColor, fontSize: 13),
                      ),
                      trailing: isMutating
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.chevron_right),
                      onTap: isMutating ? null : () => _confirmLogout(context),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 28),

              // Danger zone card
              Text(
                'DANGER ZONE',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.2,
                  color: Colors.redAccent.shade200,
                ),
              ),
              const SizedBox(height: 8),
              Card(
                color: isDark
                    ? const Color(0xff2a1515)
                    : const Color(0xfffff0f0),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(
                    color: Colors.redAccent.withValues(alpha: 0.3),
                  ),
                ),
                elevation: 0,
                child: Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Delete Account',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: Colors.redAccent,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Permanently delete your profile, saved playlists, recommendations, and listening history from the backend server. This operation is irreversible.',
                        style: TextStyle(
                          fontSize: 13,
                          color: isDark ? Colors.white70 : Colors.black87,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Align(
                        alignment: Alignment.centerRight,
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.redAccent,
                            side: const BorderSide(color: Colors.redAccent),
                          ),
                          onPressed: isMutating
                              ? null
                              : () => _showDeleteAccountDialog(context),
                          icon: const Icon(Icons.delete_forever),
                          label: const Text('Delete Account'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 40),
            ],
          ),
        ),
      ),
    );
  }

  void _showEditProfileDialog(BuildContext context, UserProfile user) {
    final nameController = TextEditingController(text: user.displayName ?? '');
    final emailController = TextEditingController(text: user.email);
    final avatarController = TextEditingController(text: user.avatarUrl ?? '');

    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Edit Profile'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameController,
                  decoration: const InputDecoration(
                    labelText: 'Display Name',
                    hintText: 'e.g. Ajin Kumar',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: emailController,
                  decoration: const InputDecoration(
                    labelText: 'Email Address',
                    hintText: 'name@example.com',
                  ),
                  keyboardType: TextInputType.emailAddress,
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: avatarController,
                  decoration: const InputDecoration(
                    labelText: 'Avatar Image URL (optional)',
                    hintText: 'https://...',
                  ),
                  keyboardType: TextInputType.url,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () {
                final cubit = _authCubit;
                if (cubit != null) {
                  final newName = nameController.text.trim();
                  final newEmail = emailController.text.trim();
                  final newAvatar = avatarController.text.trim();
                  cubit.updateProfile(
                    displayName: newName.isNotEmpty ? newName : null,
                    email: newEmail != user.email ? newEmail : null,
                    avatarUrl: newAvatar.isNotEmpty ? newAvatar : null,
                  );
                }
                Navigator.pop(dialogContext);
              },
              child: const Text('Save'),
            ),
          ],
        );
      },
    );
  }

  void _showChangePasswordDialog(BuildContext context) {
    final currentPwController = TextEditingController();
    final newPwController = TextEditingController();
    final confirmPwController = TextEditingController();

    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        String? errorText;
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            return AlertDialog(
              title: const Text('Change Password'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: currentPwController,
                      decoration: const InputDecoration(
                        labelText: 'Current Password',
                      ),
                      obscureText: true,
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: newPwController,
                      decoration: const InputDecoration(
                        labelText: 'New Password',
                        hintText: 'Minimum 8 characters',
                      ),
                      obscureText: true,
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: confirmPwController,
                      decoration: const InputDecoration(
                        labelText: 'Confirm New Password',
                      ),
                      obscureText: true,
                    ),
                    if (errorText != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        errorText!,
                        style: const TextStyle(
                          color: Colors.redAccent,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: () {
                    final current = currentPwController.text;
                    final next = newPwController.text;
                    final confirm = confirmPwController.text;

                    if (current.isEmpty) {
                      setDialogState(
                        () => errorText = 'Enter your current password.',
                      );
                      return;
                    }
                    if (next.length < 8) {
                      setDialogState(
                        () => errorText =
                            'New password must be at least 8 characters.',
                      );
                      return;
                    }
                    if (next != confirm) {
                      setDialogState(
                        () => errorText = 'New passwords do not match.',
                      );
                      return;
                    }

                    final cubit = _authCubit;
                    if (cubit != null) {
                      cubit.changePassword(
                        currentPassword: current,
                        newPassword: next,
                      );
                    }
                    Navigator.pop(dialogContext);
                  },
                  child: const Text('Update Password'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _confirmLogout(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Log Out'),
          content: const Text(
            'Are you sure you want to log out on this device?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.orangeAccent,
              ),
              onPressed: () {
                Navigator.pop(dialogContext);
                _authCubit?.logout();
              },
              child: const Text('Log Out'),
            ),
          ],
        );
      },
    );
  }

  void _showDeleteAccountDialog(BuildContext context) {
    final passwordController = TextEditingController();

    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        String? localError;
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            return AlertDialog(
              title: const Text(
                'Confirm Account Deletion',
                style: TextStyle(color: Colors.redAccent),
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'To permanently delete your account, please confirm your current account password:',
                      style: TextStyle(fontSize: 14),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: passwordController,
                      decoration: InputDecoration(
                        labelText: 'Current Password',
                        errorText: localError,
                      ),
                      obscureText: true,
                    ),
                  ],
                ),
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
                    final pw = passwordController.text;
                    if (pw.isEmpty) {
                      setDialogState(
                        () => localError = 'Password is required.',
                      );
                      return;
                    }
                    Navigator.pop(dialogContext);
                    _authCubit?.deleteAccount(password: pw);
                  },
                  child: const Text('Permanently Delete'),
                ),
              ],
            );
          },
        );
      },
    );
  }
}
