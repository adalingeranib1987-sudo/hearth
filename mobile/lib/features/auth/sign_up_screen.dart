import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../core/theme/hearth_theme.dart';
import '../../core/widgets/config_notice_banner.dart';
import '../../core/widgets/hearth_button.dart';
import 'auth_controller.dart';
import 'google_sign_in_button.dart';

class SignUpScreen extends ConsumerStatefulWidget {
  const SignUpScreen({super.key});

  @override
  ConsumerState<SignUpScreen> createState() => _SignUpScreenState();
}

class _SignUpScreenState extends ConsumerState<SignUpScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;
  bool _submitting = false;
  bool _googleBusy = false;
  bool _emailSent = false;
  String? _error;

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _signInWithGoogle() async {
    setState(() {
      _googleBusy = true;
      _error = null;
    });
    final error =
        await ref.read(authControllerProvider.notifier).signInWithGoogle();
    if (!mounted) return;
    setState(() {
      _googleBusy = false;
      if (error != null) _error = error;
    });
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _submitting = true;
      _error = null;
    });

    final result = await ref.read(authControllerProvider.notifier).signUp(
          displayName: _nameController.text,
          email: _emailController.text,
          password: _passwordController.text,
        );

    if (!mounted) return;
    setState(() {
      _submitting = false;
      _error = result.error;
      _emailSent = result.needsEmailConfirmation && result.error == null;
    });

    if (result.error == null && !result.needsEmailConfirmation) {
      context.go('/onboarding');
    }
  }

  @override
  Widget build(BuildContext context) {
    final config = ref.watch(appConfigProvider);
    final c = context.hearthColors;

    return Scaffold(
      appBar: AppBar(title: const Text('Create account')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(HearthSpacing.lg),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: _emailSent
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.mark_email_read_outlined,
                          size: 40,
                          color: c.statusLive,
                        ),
                        const SizedBox(height: HearthSpacing.md),
                        Text(
                          'Check your inbox',
                          style: context.textTheme.headlineSmall,
                        ),
                        const SizedBox(height: HearthSpacing.xs),
                        Text(
                          'We sent a verification link to ${_emailController.text.trim()}. Confirm your email, then sign in to finish onboarding.',
                          style: context.textTheme.bodyLarge,
                        ),
                        const SizedBox(height: HearthSpacing.xl),
                        HearthButton(
                          label: 'Go to sign in',
                          expanded: true,
                          onPressed: () => context.pushReplacement('/sign-in'),
                        ),
                      ],
                    )
                  : Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Join Hearth',
                            style: context.textTheme.headlineMedium,
                          ),
                          const SizedBox(height: HearthSpacing.xs),
                          Text(
                            'Set up your profile, then choose languages, interests, and acknowledge community guidelines.',
                            style: context.textTheme.bodyMedium,
                          ),
                          const SizedBox(height: HearthSpacing.lg),
                          ConfigNoticeBanner(
                            config: config,
                            onSetupTap: () => context.push('/setup'),
                          ),
                          if (!config.isSupabaseConfigured)
                            const SizedBox(height: HearthSpacing.lg),
                          GoogleSignInButton(
                            loading: _googleBusy,
                            onPressed: config.isSupabaseConfigured && !_submitting
                                ? _signInWithGoogle
                                : null,
                          ),
                          const SizedBox(height: HearthSpacing.md),
                          Row(
                            children: [
                              Expanded(child: Divider(color: c.borderHairline)),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: HearthSpacing.sm,
                                ),
                                child: Text(
                                  'OR WITH EMAIL',
                                  style: context.textTheme.labelSmall?.copyWith(
                                    color: c.textTertiary,
                                    letterSpacing: 0.6,
                                  ),
                                ),
                              ),
                              Expanded(child: Divider(color: c.borderHairline)),
                            ],
                          ),
                          const SizedBox(height: HearthSpacing.md),
                          TextFormField(
                            controller: _nameController,
                            textInputAction: TextInputAction.next,
                            autofillHints: const [AutofillHints.name],
                            decoration: const InputDecoration(
                              labelText: 'Display name',
                              hintText: 'How community members know you',
                            ),
                            validator: (v) {
                              if ((v ?? '').trim().length < 2) {
                                return 'Enter at least 2 characters.';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: HearthSpacing.md),
                          TextFormField(
                            controller: _emailController,
                            keyboardType: TextInputType.emailAddress,
                            textInputAction: TextInputAction.next,
                            autofillHints: const [AutofillHints.email],
                            decoration: const InputDecoration(
                              labelText: 'Email address',
                              hintText: 'you@example.com',
                            ),
                            validator: (v) {
                              final text = (v ?? '').trim();
                              if (text.isEmpty || !text.contains('@')) {
                                return 'Enter a valid email address.';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: HearthSpacing.md),
                          TextFormField(
                            controller: _passwordController,
                            obscureText: _obscurePassword,
                            textInputAction: TextInputAction.done,
                            autofillHints: const [AutofillHints.newPassword],
                            onFieldSubmitted: (_) => _submit(),
                            decoration: InputDecoration(
                              labelText: 'Password',
                              helperText: 'Use at least 8 characters.',
                              suffixIcon: IconButton(
                                tooltip: _obscurePassword
                                    ? 'Show password'
                                    : 'Hide password',
                                icon: Icon(
                                  _obscurePassword
                                      ? Icons.visibility_outlined
                                      : Icons.visibility_off_outlined,
                                ),
                                onPressed: () => setState(
                                  () => _obscurePassword = !_obscurePassword,
                                ),
                              ),
                            ),
                            validator: (v) {
                              if ((v ?? '').length < 8) {
                                return 'Password must be at least 8 characters.';
                              }
                              return null;
                            },
                          ),
                          if (_error != null) ...[
                            const SizedBox(height: HearthSpacing.md),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(HearthSpacing.sm),
                              decoration: BoxDecoration(
                                color: c.statusDangerSoft,
                                borderRadius:
                                    BorderRadius.circular(HearthRadius.card),
                              ),
                              child: Text(
                                _error!,
                                style: TextStyle(
                                  color: c.statusDanger,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(height: HearthSpacing.lg),
                          HearthButton(
                            label: 'Create account',
                            expanded: true,
                            loading: _submitting,
                            onPressed:
                                config.isSupabaseConfigured ? _submit : null,
                          ),
                          const SizedBox(height: HearthSpacing.sm),
                          Center(
                            child: TextButton(
                              onPressed: () => context.push('/guidelines'),
                              child: const Text('Read community guidelines'),
                            ),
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
