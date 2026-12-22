import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../core/theme/hearth_theme.dart';
import '../../core/widgets/hearth_button.dart';
import '../auth/auth_controller.dart';

const String kDeleteAccountConfirmationPhrase = 'DELETE MY ACCOUNT';

/// Validates whether the user typed the exact permanent deletion phrase.
bool isValidDeleteConfirmation(String input) {
  return input.trim() == kDeleteAccountConfirmationPhrase;
}

class AccountManagementScreen extends ConsumerStatefulWidget {
  const AccountManagementScreen({super.key});

  @override
  ConsumerState<AccountManagementScreen> createState() =>
      _AccountManagementScreenState();
}

class _AccountManagementScreenState
    extends ConsumerState<AccountManagementScreen> {
  final _confirmationController = TextEditingController();
  bool _exporting = false;
  bool _deleting = false;
  bool _sendingReset = false;
  String? _exportedJson;
  String? _error;

  @override
  void dispose() {
    _confirmationController.dispose();
    super.dispose();
  }

  Future<void> _sendPasswordReset() async {
    final email = ref.read(authControllerProvider).email;
    if (email == null || email.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No signed-in email found.')),
      );
      return;
    }
    setState(() => _sendingReset = true);
    final err = await ref
        .read(authControllerProvider.notifier)
        .sendPasswordReset(email);
    if (!mounted) return;
    setState(() => _sendingReset = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(err ?? 'Password reset link sent to $email.'),
      ),
    );
  }

  Future<void> _exportData() async {
    setState(() {
      _exporting = true;
      _error = null;
    });
    try {
      final snapshot = await ref.read(hearthRepositoryProvider).exportMyData();
      if (!mounted) return;
      setState(() {
        _exportedJson = const JsonEncoder.withIndent('  ').convert(snapshot);
        _exporting = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _exporting = false;
        _error = 'Could not export data: $e';
      });
    }
  }

  Future<void> _deleteAccount() async {
    final phrase = _confirmationController.text.trim();
    if (!isValidDeleteConfirmation(phrase)) return;

    setState(() {
      _deleting = true;
      _error = null;
    });
    try {
      await ref.read(hearthRepositoryProvider).deleteMyAccount(phrase);
      if (!mounted) return;
      context.go('/welcome');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _deleting = false;
        _error = 'Deletion failed: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final configured = ref.watch(hearthRepositoryProvider).isConfigured;
    final c = context.hearthColors;
    final phraseValid = isValidDeleteConfirmation(_confirmationController.text);

    return Scaffold(
      appBar: AppBar(title: const Text('Account management')),
      body: ListView(
        padding: const EdgeInsets.all(HearthSpacing.lg),
        children: [
          Text('Security & Sessions', style: context.textTheme.titleMedium),
          const SizedBox(height: HearthSpacing.xs),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.password_rounded),
                  title: const Text('Reset password'),
                  subtitle: const Text(
                    'Send a password reset link to your registered email.',
                  ),
                  trailing: _sendingReset
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.chevron_right_rounded),
                  onTap: configured && !_sendingReset ? _sendPasswordReset : null,
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.devices_rounded),
                  title: const Text('Sign out of all devices'),
                  subtitle: const Text('Revokes active refresh sessions.'),
                  onTap: configured
                      ? () async {
                          await ref
                              .read(authControllerProvider.notifier)
                              .signOut(globalScope: true);
                          if (context.mounted) context.go('/welcome');
                        }
                      : null,
                ),
              ],
            ),
          ),
          const SizedBox(height: HearthSpacing.xl),
          Text('Your Data', style: context.textTheme.titleMedium),
          const SizedBox(height: HearthSpacing.xs),
          HearthButton(
            label: 'Export my data (JSON)',
            icon: Icons.download_outlined,
            variant: HearthButtonVariant.secondary,
            loading: _exporting,
            onPressed: configured ? _exportData : null,
          ),
          if (_exportedJson != null) ...[
            const SizedBox(height: HearthSpacing.sm),
            Container(
              padding: const EdgeInsets.all(HearthSpacing.sm),
              decoration: BoxDecoration(
                color: c.bgSubtle,
                borderRadius: BorderRadius.circular(HearthRadius.card),
                border: Border.all(color: c.borderHairline),
              ),
              constraints: const BoxConstraints(maxHeight: 220),
              child: SingleChildScrollView(
                child: SelectableText(
                  _exportedJson!,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 11.5),
                ),
              ),
            ),
          ],
          const SizedBox(height: HearthSpacing.xxl),
          Container(
            padding: const EdgeInsets.all(HearthSpacing.md),
            decoration: BoxDecoration(
              color: c.statusDangerSoft,
              borderRadius: BorderRadius.circular(HearthRadius.card),
              border: Border.all(color: c.statusDanger.withValues(alpha: 0.35)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Permanent Account Deletion',
                  style: context.textTheme.titleMedium?.copyWith(
                    color: c.statusDanger,
                  ),
                ),
                const SizedBox(height: HearthSpacing.xs),
                Text(
                  'This permanently deletes your credentials, push tokens, privacy settings, interests, pending invitations, and connections, and anonymizes your profile. This cannot be undone.',
                  style: context.textTheme.bodySmall?.copyWith(
                    color: c.textPrimary,
                  ),
                ),
                const SizedBox(height: HearthSpacing.md),
                TextField(
                  key: const Key('delete_account_confirmation_field'),
                  controller: _confirmationController,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Type $kDeleteAccountConfirmationPhrase to confirm',
                    hintText: kDeleteAccountConfirmationPhrase,
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: HearthSpacing.xs),
                  Text(
                    _error!,
                    style: TextStyle(color: c.statusDanger, fontSize: 13),
                  ),
                ],
                const SizedBox(height: HearthSpacing.md),
                HearthButton(
                  key: const Key('delete_account_submit_button'),
                  label: 'Permanently delete account',
                  variant: HearthButtonVariant.danger,
                  expanded: true,
                  loading: _deleting,
                  onPressed: (configured && phraseValid) ? _deleteAccount : null,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
