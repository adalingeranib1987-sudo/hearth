import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/domain_models.dart';
import '../../core/providers.dart';
import '../../core/theme/hearth_theme.dart';
import '../../core/widgets/state_views.dart';

class BlockedUsersScreen extends ConsumerStatefulWidget {
  const BlockedUsersScreen({super.key});

  @override
  ConsumerState<BlockedUsersScreen> createState() => _BlockedUsersScreenState();
}

class _BlockedUsersScreenState extends ConsumerState<BlockedUsersScreen> {
  List<BlockedUser> _blocked = const [];
  bool _loading = true;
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
      final list = await repo.fetchBlockedUsers();
      if (mounted) {
        setState(() {
          _blocked = list;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Unable to load blocked users.';
        });
      }
    }
  }

  Future<void> _unblock(BlockedUser user) async {
    await ref.read(hearthRepositoryProvider).unblockUser(user.blockedId);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Unblocked ${user.displayName}.')),
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Blocked users')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? ErrorStateView(
                  title: 'Could not load list',
                  message: _error!,
                  onRetry: _load,
                )
              : _blocked.isEmpty
                  ? const EmptyStateView(
                      icon: Icons.block_rounded,
                      title: 'No blocked users',
                      message:
                          'Members you block cannot message you, invite you, or see your posts.',
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.all(HearthSpacing.md),
                      itemCount: _blocked.length,
                      separatorBuilder: (_, _) => const Divider(),
                      itemBuilder: (context, index) {
                        final user = _blocked[index];
                        return ListTile(
                          title: Text(user.displayName),
                          subtitle: user.reason != null
                              ? Text('Reason: ${user.reason}')
                              : null,
                          trailing: OutlinedButton(
                            onPressed: () => _unblock(user),
                            child: const Text('Unblock'),
                          ),
                        );
                      },
                    ),
    );
  }
}
