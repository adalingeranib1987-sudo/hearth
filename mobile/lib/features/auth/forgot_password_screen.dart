import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/theme/hearth_theme.dart';
import '../../core/widgets/hearth_button.dart';
import 'auth_controller.dart';

class ForgotPasswordScreen extends ConsumerStatefulWidget {
  const ForgotPasswordScreen({super.key});

  @override
  ConsumerState<ForgotPasswordScreen> createState() =>
      _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends ConsumerState<ForgotPasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  bool _submitting = false;
  bool _sent = false;
  String? _error;

  @override
  void dispose() {
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    final error = await ref
        .read(authControllerProvider.notifier)
        .sendPasswordReset(_emailController.text);
    if (!mounted) return;
    setState(() {
      _submitting = false;
      _error = error;
      _sent = error == null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final config = ref.watch(appConfigProvider);
    final c = context.hearthColors;

    return Scaffold(
      appBar: AppBar(title: const Text('Reset password')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(HearthSpacing.lg),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: _sent
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.check_circle_outline_rounded,
                          color: c.statusLive,
                          size: 44,
                        ),
                        const SizedBox(height: HearthSpacing.md),
                        Text(
                          'Reset link requested',
                          style: context.textTheme.headlineSmall,
                        ),
                        const SizedBox(height: HearthSpacing.xs),
                        Text(
                          'If an account exists for ${_emailController.text.trim()}, you will receive password reset instructions shortly.',
                          textAlign: TextAlign.center,
                          style: context.textTheme.bodyMedium,
                        ),
                        const SizedBox(height: HearthSpacing.lg),
                        HearthButton(
                          label: 'Back to sign in',
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                      ],
                    )
                  : Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Forgot your password?',
                            style: context.textTheme.headlineSmall,
                          ),
                          const SizedBox(height: HearthSpacing.xs),
                          Text(
                            'Enter the email linked to your Hearth account and we will send a recovery link.',
                            style: context.textTheme.bodyMedium,
                          ),
                          const SizedBox(height: HearthSpacing.lg),
                          TextFormField(
                            controller: _emailController,
                            keyboardType: TextInputType.emailAddress,
                            decoration: const InputDecoration(
                              labelText: 'Email address',
                            ),
                            validator: (v) {
                              final text = (v ?? '').trim();
                              if (text.isEmpty || !text.contains('@')) {
                                return 'Enter a valid email address.';
                              }
                              return null;
                            },
                          ),
                          if (_error != null) ...[
                            const SizedBox(height: HearthSpacing.sm),
                            Text(
                              _error!,
                              style: TextStyle(
                                color: c.statusDanger,
                                fontSize: 13,
                              ),
                            ),
                          ],
                          const SizedBox(height: HearthSpacing.lg),
                          HearthButton(
                            label: 'Send reset link',
                            expanded: true,
                            loading: _submitting,
                            onPressed:
                                config.isSupabaseConfigured ? _submit : null,
                          ),
                        ],
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
