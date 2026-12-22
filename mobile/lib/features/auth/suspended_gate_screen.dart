import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/theme/hearth_theme.dart';
import '../../core/widgets/hearth_button.dart';
import 'auth_controller.dart';

class SuspendedGateScreen extends ConsumerWidget {
  const SuspendedGateScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    final c = context.hearthColors;
    final until = auth.profile?.suspendedUntil;
    final formattedUntil =
        until != null ? DateFormat.yMMMd().add_jm().format(until.toLocal()) : null;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(HearthSpacing.xl),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      color: c.statusDangerSoft,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.gpp_bad_outlined,
                      size: 32,
                      color: c.statusDanger,
                    ),
                  ),
                  const SizedBox(height: HearthSpacing.lg),
                  Text(
                    'Account suspended',
                    style: context.textTheme.headlineSmall,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: HearthSpacing.sm),
                  Text(
                    formattedUntil != null
                        ? 'Your account is temporarily suspended until $formattedUntil following a moderation review.'
                        : 'Your account is currently suspended following a moderation review.',
                    style: context.textTheme.bodyLarge,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: HearthSpacing.xl),
                  HearthButton(
                    label: 'Review community guidelines',
                    variant: HearthButtonVariant.secondary,
                    expanded: true,
                    onPressed: () => context.push('/guidelines'),
                  ),
                  const SizedBox(height: HearthSpacing.sm),
                  HearthButton(
                    label: 'Sign out',
                    expanded: true,
                    onPressed: () async {
                      await ref.read(authControllerProvider.notifier).signOut();
                      if (context.mounted) context.go('/welcome');
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
