import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../core/theme/hearth_theme.dart';
import '../../core/theme/theme_controller.dart';
import '../auth/auth_controller.dart';

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    final config = ref.watch(appConfigProvider);
    final themeMode = ref.watch(themeModeProvider);
    final c = context.hearthColors;
    final profile = auth.profile;

    return Scaffold(
      appBar: AppBar(title: const Text('Profile')),
      body: ListView(
        padding: const EdgeInsets.all(HearthSpacing.md),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(HearthSpacing.md),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 28,
                    backgroundColor: c.accentPrimarySoft,
                    child: Text(
                      (profile?.displayName.isNotEmpty ?? false)
                          ? profile!.displayName[0].toUpperCase()
                          : 'H',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        color: c.accentPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: HearthSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          profile?.displayName ??
                              (config.isSupabaseConfigured
                                  ? 'Not signed in'
                                  : 'Backend unconfigured'),
                          style: context.textTheme.titleMedium,
                        ),
                        if (auth.email != null)
                          Text(auth.email!, style: context.textTheme.bodySmall)
                        else
                          Text(
                            'Sign in to sync your profile and preferences.',
                            style: context.textTheme.bodySmall,
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: HearthSpacing.md),
          Text('Appearance', style: context.textTheme.labelMedium),
          const SizedBox(height: HearthSpacing.xs),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(HearthSpacing.sm),
              child: SegmentedButton<ThemeMode>(
                segments: const [
                  ButtonSegment(
                    value: ThemeMode.system,
                    label: Text('System'),
                    icon: Icon(Icons.brightness_auto_outlined),
                  ),
                  ButtonSegment(
                    value: ThemeMode.light,
                    label: Text('Light'),
                    icon: Icon(Icons.light_mode_outlined),
                  ),
                  ButtonSegment(
                    value: ThemeMode.dark,
                    label: Text('Dark'),
                    icon: Icon(Icons.dark_mode_outlined),
                  ),
                ],
                selected: {themeMode},
                onSelectionChanged: (selection) {
                  ref
                      .read(themeModeProvider.notifier)
                      .setThemeMode(selection.first);
                },
              ),
            ),
          ),
          const SizedBox(height: HearthSpacing.lg),
          Text('Settings & Safety', style: context.textTheme.labelMedium),
          const SizedBox(height: HearthSpacing.xs),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.person_outline_rounded),
                  title: const Text('Edit profile'),
                  subtitle: const Text('Display name, handle, bio, languages'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => context.push('/settings/profile'),
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.lock_outline_rounded),
                  title: const Text('Privacy & notifications'),
                  subtitle: const Text(
                    'Discoverability, invitations, lobby defaults, push alerts',
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => context.push('/settings/privacy'),
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.block_rounded),
                  title: const Text('Blocked users'),
                  subtitle: const Text('Review or unblock members'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => context.push('/settings/blocked'),
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.manage_accounts_outlined),
                  title: const Text('Account management'),
                  subtitle: const Text(
                    'Password reset, data export, permanent deletion',
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => context.push('/settings/account'),
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.shield_outlined),
                  title: const Text('Community guidelines'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => context.push('/guidelines'),
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.tune_rounded),
                  title: const Text('Environment setup'),
                  subtitle: Text(
                    config.isSupabaseConfigured
                        ? 'Backend connected'
                        : 'Missing --dart-define keys',
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => context.push('/setup'),
                ),
              ],
            ),
          ),
          const SizedBox(height: HearthSpacing.lg),
          if (auth.status == AuthStatus.authenticated)
            OutlinedButton.icon(
              icon: const Icon(Icons.logout_rounded),
              label: const Text('Sign out'),
              onPressed: () async {
                await ref.read(authControllerProvider.notifier).signOut();
                if (context.mounted) context.go('/welcome');
              },
            )
          else
            FilledButton(
              onPressed: () => context.push('/sign-in'),
              child: const Text('Sign in'),
            ),
        ],
      ),
    );
  }
}
