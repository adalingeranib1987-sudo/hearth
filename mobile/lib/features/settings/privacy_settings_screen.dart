import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/domain_models.dart';
import '../../core/providers.dart';
import '../../core/theme/hearth_theme.dart';
import '../../core/widgets/hearth_button.dart';
import '../../core/widgets/state_views.dart';

class PrivacySettingsScreen extends ConsumerStatefulWidget {
  const PrivacySettingsScreen({super.key});

  @override
  ConsumerState<PrivacySettingsScreen> createState() =>
      _PrivacySettingsScreenState();
}

class _PrivacySettingsScreenState extends ConsumerState<PrivacySettingsScreen> {
  PrivacySettings? _settings;
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final repo = ref.read(hearthRepositoryProvider);
    if (!repo.isConfigured) {
      setState(() => _loading = false);
      return;
    }
    try {
      final fetched = await repo.fetchPrivacySettings();
      if (mounted) {
        setState(() {
          _settings = fetched;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Sign in and connect your backend to manage privacy settings.';
        });
      }
    }
  }

  Future<void> _save() async {
    final s = _settings;
    if (s == null) return;
    setState(() => _saving = true);
    try {
      final updated =
          await ref.read(hearthRepositoryProvider).savePrivacySettings(s);
      if (!mounted) return;
      setState(() {
        _settings = updated;
        _saving = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Privacy preferences saved.')),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not save settings: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = _settings;

    return Scaffold(
      appBar: AppBar(title: const Text('Privacy & notifications')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null || settings == null
              ? EmptyStateView(
                  icon: Icons.lock_outline_rounded,
                  title: 'Privacy controls unavailable',
                  message: _error ??
                      'Configure Supabase and sign in to customize your privacy settings.',
                )
              : ListView(
                  padding: const EdgeInsets.all(HearthSpacing.md),
                  children: [
                    DropdownButtonFormField<String>(
                      initialValue: settings.discoverability,
                      decoration: const InputDecoration(
                        labelText: 'Profile discoverability',
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: 'members',
                          child: Text('All signed-in Hearth members'),
                        ),
                        DropdownMenuItem(
                          value: 'community_members_only',
                          child: Text('Shared community members only'),
                        ),
                        DropdownMenuItem(
                          value: 'hidden',
                          child: Text('Hidden from discovery'),
                        ),
                      ],
                      onChanged: (v) {
                        if (v != null) {
                          setState(
                            () => _settings =
                                settings.copyWith(discoverability: v),
                          );
                        }
                      },
                    ),
                    const SizedBox(height: HearthSpacing.md),
                    DropdownButtonFormField<String>(
                      initialValue: settings.invitationPolicy,
                      decoration: const InputDecoration(
                        labelText: 'Who can send you invitations?',
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: 'anyone_in_shared_community',
                          child: Text('Members in shared communities'),
                        ),
                        DropdownMenuItem(
                          value: 'mutual_connections',
                          child: Text('Mutual connections only'),
                        ),
                        DropdownMenuItem(
                          value: 'nobody',
                          child: Text('Nobody'),
                        ),
                      ],
                      onChanged: (v) {
                        if (v != null) {
                          setState(
                            () => _settings =
                                settings.copyWith(invitationPolicy: v),
                          );
                        }
                      },
                    ),
                    const SizedBox(height: HearthSpacing.md),
                    Card(
                      child: Column(
                        children: [
                          SwitchListTile(
                            value: settings.showOnlineStatus,
                            onChanged: (v) => setState(
                              () => _settings =
                                  settings.copyWith(showOnlineStatus: v),
                            ),
                            title: const Text('Show online status'),
                            subtitle: const Text(
                              'Allow shared community members to see when you are active.',
                            ),
                          ),
                          const Divider(),
                          SwitchListTile(
                            value: settings.notifyRoomLive,
                            onChanged: (v) => setState(
                              () => _settings =
                                  settings.copyWith(notifyRoomLive: v),
                            ),
                            title: const Text('Live room alerts'),
                            subtitle: const Text(
                              'Push alerts when communities you joined start a room.',
                            ),
                          ),
                          const Divider(),
                          SwitchListTile(
                            value: settings.notifyInvitations,
                            onChanged: (v) => setState(
                              () => _settings =
                                  settings.copyWith(notifyInvitations: v),
                            ),
                            title: const Text('Invitation alerts'),
                          ),
                          const Divider(),
                          SwitchListTile(
                            value: settings.notifyMessages,
                            onChanged: (v) => setState(
                              () => _settings =
                                  settings.copyWith(notifyMessages: v),
                            ),
                            title: const Text('Discussion message alerts'),
                          ),
                          const Divider(),
                          SwitchListTile(
                            value: settings.notifyModeration,
                            onChanged: (v) => setState(
                              () => _settings =
                                  settings.copyWith(notifyModeration: v),
                            ),
                            title: const Text('Moderation & safety notices'),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: HearthSpacing.lg),
                    HearthButton(
                      label: 'Save privacy settings',
                      expanded: true,
                      loading: _saving,
                      onPressed: _save,
                    ),
                  ],
                ),
    );
  }
}
