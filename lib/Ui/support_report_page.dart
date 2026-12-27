import 'package:boycott_subscription/Bloc/bloc_model.dart';
import 'package:boycott_subscription/features/account/models/user_preferences.dart';
import 'package:boycott_subscription/features/settings/cubit/settings_cubit.dart';
import 'package:boycott_subscription/features/settings/cubit/settings_state.dart';
import 'package:flutter/services.dart';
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

/// Help & Support problem reporting / feedback submission screen.
class SupportReportPage extends StatefulWidget {
  const SupportReportPage({super.key, this.settingsCubit});

  final SettingsCubit? settingsCubit;

  @override
  State<SupportReportPage> createState() => _SupportReportPageState();
}

class _SupportReportPageState extends State<SupportReportPage> {
  SettingsCubit? get _settingsCubit =>
      widget.settingsCubit ?? _maybeRead<SettingsCubit>(context);

  SupportReportCategory _selectedCategory = SupportReportCategory.bug;
  final TextEditingController _subjectController = TextEditingController();
  final TextEditingController _messageController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();

  final _formKey = GlobalKey<FormState>();

  @override
  void dispose() {
    _subjectController.dispose();
    _messageController.dispose();
    _emailController.dispose();
    super.dispose();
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
              backgroundColor: isDark ? _bgDark : Colors.white,
              appBar: AppBar(
                backgroundColor: isDark ? _bgDark : Colors.white,
                elevation: 0,
                title: Text(
                  'Report a Problem / Feedback',
                  style: TextStyle(
                    color: color,
                    fontWeight: FontWeight.bold,
                    fontSize: 18,
                  ),
                ),
                leading: IconButton(
                  tooltip: 'Back',
                  icon: Icon(Icons.arrow_back, color: color),
                  onPressed: () {
                    cubit?.resetSupportReportStatus();
                    Navigator.maybePop(context);
                  },
                ),
              ),
              body: cubit == null
                  ? const Center(
                      child: Text(
                        'Settings service not available.',
                        style: TextStyle(color: Colors.grey),
                      ),
                    )
                  : BlocConsumer<SettingsCubit, SettingsState>(
                      bloc: cubit,
                      listener: (context, state) {
                        if (state.supportFailure != null) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(state.supportFailure!.message),
                              backgroundColor: Colors.redAccent,
                            ),
                          );
                        }
                      },
                      builder: (context, state) {
                        if (state.supportStatus ==
                            SupportSubmissionStatus.success) {
                          return _buildSuccessCard(
                            context,
                            state.supportReferenceId ?? 'BS-UNKNOWN',
                            isDark,
                            color,
                            cubit,
                          );
                        }
                        return _buildForm(context, state, isDark, color, cubit);
                      },
                    ),
            );
          },
        );
      },
    );
  }

  Widget _buildSuccessCard(
    BuildContext context,
    String referenceId,
    bool isDark,
    Color color,
    SettingsCubit cubit,
  ) {
    final cardBg = isDark ? _cardDark : Colors.grey.shade100;
    final textColor = isDark ? Colors.white : Colors.black87;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24.0),
        child: Card(
          color: cardBg,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          elevation: 0,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 24.0,
              vertical: 36.0,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.green.withValues(alpha: 0.15),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.check_circle,
                    color: Colors.green,
                    size: 56,
                  ),
                ),
                const SizedBox(height: 20),
                Text(
                  'Report Submitted!',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    color: textColor,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Thank you for your report. Our engineering team will review it promptly.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    color: isDark ? Colors.white70 : Colors.black54,
                  ),
                ),
                const SizedBox(height: 20),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: isDark ? Colors.black45 : Colors.white,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: isDark ? Colors.white12 : Colors.black12,
                    ),
                  ),
                  child: Wrap(
                    alignment: WrapAlignment.center,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      Text(
                        'Reference ID:',
                        style: TextStyle(
                          color: isDark ? Colors.white70 : Colors.black54,
                          fontSize: 13,
                        ),
                      ),
                      SelectableText(
                        referenceId,
                        style: TextStyle(
                          color: color,
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                          letterSpacing: 1.1,
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.copy, size: 18),
                        tooltip: 'Copy Reference ID',
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: referenceId));
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Reference ID copied to clipboard'),
                              duration: Duration(seconds: 2),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 28),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 16,
                  runSpacing: 12,
                  children: [
                    OutlinedButton(
                      onPressed: () {
                        _subjectController.clear();
                        _messageController.clear();
                        cubit.resetSupportReportStatus();
                      },
                      child: const Text('Submit Another'),
                    ),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(backgroundColor: color),
                      onPressed: () {
                        cubit.resetSupportReportStatus();
                        Navigator.maybePop(context);
                      },
                      child: const Text(
                        'Done',
                        style: TextStyle(color: Colors.white),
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

  Widget _buildForm(
    BuildContext context,
    SettingsState state,
    bool isDark,
    Color color,
    SettingsCubit cubit,
  ) {
    final isSubmitting =
        state.supportStatus == SupportSubmissionStatus.submitting;
    final textColor = isDark ? Colors.white : Colors.black87;
    final cardBg = isDark ? _cardDark : Colors.grey.shade100;

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Card(
                  color: cardBg,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  elevation: 0,
                  child: Padding(
                    padding: const EdgeInsets.all(16.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Category',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: textColor,
                          ),
                        ),
                        const SizedBox(height: 8),
                        DropdownButtonFormField<SupportReportCategory>(
                          initialValue: _selectedCategory,
                          dropdownColor: isDark ? _cardDark : Colors.white,
                          decoration: InputDecoration(
                            filled: true,
                            fillColor: isDark ? Colors.black26 : Colors.white,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide(
                                color: isDark ? Colors.white12 : Colors.black12,
                              ),
                            ),
                          ),
                          items: const [
                            DropdownMenuItem(
                              value: SupportReportCategory.bug,
                              child: Text('Bug Report'),
                            ),
                            DropdownMenuItem(
                              value: SupportReportCategory.playback,
                              child: Text('Playback Issue'),
                            ),
                            DropdownMenuItem(
                              value: SupportReportCategory.account,
                              child: Text('Account & Sync Issue'),
                            ),
                            DropdownMenuItem(
                              value: SupportReportCategory.feedback,
                              child: Text('General Feedback / Feature Request'),
                            ),
                          ],
                          onChanged: isSubmitting
                              ? null
                              : (category) {
                                  if (category != null) {
                                    setState(
                                      () => _selectedCategory = category,
                                    );
                                  }
                                },
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Card(
                  color: cardBg,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  elevation: 0,
                  child: Padding(
                    padding: const EdgeInsets.all(16.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Subject',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: textColor,
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextFormField(
                          controller: _subjectController,
                          enabled: !isSubmitting,
                          maxLength: 120,
                          decoration: InputDecoration(
                            hintText:
                                'Brief summary of the issue (up to 120 chars)',
                            filled: true,
                            fillColor: isDark ? Colors.black26 : Colors.white,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide(
                                color: isDark ? Colors.white12 : Colors.black12,
                              ),
                            ),
                          ),
                          validator: (value) {
                            final trimmed = value?.trim() ?? '';
                            if (trimmed.isEmpty) {
                              return 'Subject is required.';
                            }
                            if (trimmed.length > 120) {
                              return 'Subject is too long (max 120).';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'Detailed Description',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: textColor,
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextFormField(
                          controller: _messageController,
                          enabled: !isSubmitting,
                          minLines: 4,
                          maxLines: 8,
                          maxLength: 2000,
                          decoration: InputDecoration(
                            hintText:
                                'Describe what happened, steps to reproduce, or feedback details (10-2000 chars)',
                            filled: true,
                            fillColor: isDark ? Colors.black26 : Colors.white,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide(
                                color: isDark ? Colors.white12 : Colors.black12,
                              ),
                            ),
                          ),
                          validator: (value) {
                            final trimmed = value?.trim() ?? '';
                            if (trimmed.isEmpty) {
                              return 'Message is required.';
                            }
                            if (trimmed.length < 10) {
                              return 'Please provide at least 10 characters.';
                            }
                            if (trimmed.length > 2000) {
                              return 'Message exceeds 2000 characters.';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'Contact Email (Optional)',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: textColor,
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextFormField(
                          controller: _emailController,
                          enabled: !isSubmitting,
                          keyboardType: TextInputType.emailAddress,
                          decoration: InputDecoration(
                            hintText: 'If you would like a reply',
                            filled: true,
                            fillColor: isDark ? Colors.black26 : Colors.white,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide(
                                color: isDark ? Colors.white12 : Colors.black12,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: color,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: isSubmitting
                      ? null
                      : () {
                          if (_formKey.currentState?.validate() ?? false) {
                            cubit.submitSupportReport(
                              SupportReportRequest(
                                category: _selectedCategory,
                                subject: _subjectController.text.trim(),
                                message: _messageController.text.trim(),
                                contactEmail:
                                    _emailController.text.trim().isEmpty
                                    ? null
                                    : _emailController.text.trim(),
                              ),
                            );
                          }
                        },
                  child: isSubmitting
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text(
                          'Submit Report',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                ),
                const SizedBox(height: 32),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
