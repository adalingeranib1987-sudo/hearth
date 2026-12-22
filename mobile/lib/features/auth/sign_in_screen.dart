import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../core/theme/hearth_theme.dart';
import '../../core/widgets/config_notice_banner.dart';
import '../../core/widgets/hearth_button.dart';
import 'auth_controller.dart';
import 'google_sign_in_button.dart';

class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({super.key});

  @override
  ConsumerState<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends ConsumerState<SignInScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;
  bool _submitting = false;
  bool _googleBusy = false;
  String? _error;

  @override
  void dispose() {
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

    final error = await ref.read(authControllerProvider.notifier).signIn(
          email: _emailController.text,
          password: _passwordController.text,
        );

    if (!mounted) return;
    setState(() {
      _submitting = false;
      _error = error;
    });

    if (error == null) {
      final authState = ref.read(authControllerProvider);
      if (authState.status == AuthStatus.suspended) {
        context.go('/suspended');
      } else if (authState.needsOnboarding) {
        context.go('/onboarding');
      } else {
        context.go('/discover');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final config = ref.watch(appConfigProvider);
    final c = context.hearthColors;

    return Scaffold(
      appBar: AppBar(title: const Text('Sign in')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(HearthSpacing.lg),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Welcome back',
                      style: context.textTheme.headlineMedium,
                    ),
                    const SizedBox(height: HearthSpacing.xs),
                    Text(
                      'Sign in to rejoin your communities and moderated rooms.',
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
                      autofillHints: const [AutofillHints.password],
                      onFieldSubmitted: (_) => _submit(),
                      decoration: InputDecoration(
                        labelText: 'Password',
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
                        if ((v ?? '').length < 6) {
                          return 'Password must be at least 6 characters.';
                        }
                        return null;
                      },
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: () => context.push('/forgot-password'),
                        child: const Text('Forgot password?'),
                      ),
                    ),
                    if (_error != null) ...[
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(HearthSpacing.sm),
                        decoration: BoxDecoration(
                          color: c.statusDangerSoft,
                          borderRadius: BorderRadius.circular(HearthRadius.card),
                        ),
                        child: Text(
                          _error!,
                          style: TextStyle(color: c.statusDanger, fontSize: 13),
                        ),
                      ),
                      const SizedBox(height: HearthSpacing.md),
                    ],
                    HearthButton(
                      label: 'Sign in',
                      expanded: true,
                      loading: _submitting,
                      onPressed: config.isSupabaseConfigured ? _submit : null,
                    ),
                    const SizedBox(height: HearthSpacing.md),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          'New to Hearth?',
                          style: context.textTheme.bodyMedium,
                        ),
                        TextButton(
                          onPressed: () => context.pushReplacement('/sign-up'),
                          child: const Text('Create an account'),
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
  }
}
