import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/models/domain_models.dart';
import '../../core/providers.dart';
import '../../core/theme/hearth_theme.dart';
import '../../core/widgets/community_card.dart';
import '../../core/widgets/state_views.dart';

class MyCommunitiesScreen extends ConsumerStatefulWidget {
  const MyCommunitiesScreen({super.key});

  @override
  ConsumerState<MyCommunitiesScreen> createState() =>
      _MyCommunitiesScreenState();
}

class _MyCommunitiesScreenState extends ConsumerState<MyCommunitiesScreen> {
  bool _loading = false;
  String? _error;
  List<Community> _communities = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final repo = ref.read(hearthRepositoryProvider);
    if (!repo.isConfigured) return;

    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await repo.fetchMyCommunities();
      if (!mounted) return;
      setState(() {
        _communities = list;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Unable to load your communities right now.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final config = ref.watch(appConfigProvider);
    final c = context.hearthColors;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Communities'),
        actions: [
          IconButton(
            tooltip: 'Create community',
            icon: const Icon(Icons.add_rounded),
            onPressed: () => context.push('/communities/new'),
          ),
        ],
      ),
      body: !config.isSupabaseConfigured
          ? EmptyStateView(
              icon: Icons.groups_outlined,
              title: 'No communities connected yet',
              message:
                  'Configure your Supabase backend to join and manage real communities.',
              actionLabel: 'Setup guide',
              onAction: () => context.push('/setup'),
            )
          : _loading
              ? const LoadingSkeletonList(itemCount: 3)
              : _error != null
                  ? ErrorStateView(
                      title: 'Could not load communities',
                      message: _error!,
                      onRetry: _load,
                    )
                  : _communities.isEmpty
                      ? EmptyStateView(
                          icon: Icons.groups_outlined,
                          title: 'Your circles will appear here',
                          message:
                              'Discover communities that match your interests or create a moderated circle of your own.',
                          actionLabel: 'Discover communities',
                          onAction: () => context.go('/discover'),
                        )
                      : RefreshIndicator(
                          onRefresh: _load,
                          child: ListView.separated(
                            padding: const EdgeInsets.all(HearthSpacing.md),
                            itemCount: _communities.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: HearthSpacing.md),
                            itemBuilder: (context, index) {
                              final community = _communities[index];
                              return CommunityCard(
                                community: community,
                                onTap: () => context
                                    .push('/communities/${community.id}'),
                                trailingAction: Text(
                                  community.isPending
                                      ? 'Pending approval'
                                      : (community.membershipRole ?? 'member')
                                          .toUpperCase(),
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: community.isPending
                                        ? c.statusWarn
                                        : c.textTertiary,
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push('/communities/new'),
        icon: const Icon(Icons.add_rounded),
        label: const Text('New circle'),
      ),
    );
  }
}
