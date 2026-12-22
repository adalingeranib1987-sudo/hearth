import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/curated_catalog.dart';
import '../../core/models/domain_models.dart';
import '../../core/providers.dart';
import '../../core/theme/hearth_theme.dart';
import '../../core/widgets/community_card.dart';
import '../../core/widgets/config_notice_banner.dart';
import '../../core/widgets/hearth_button.dart';
import '../../core/widgets/state_views.dart';

class DiscoverScreen extends ConsumerStatefulWidget {
  const DiscoverScreen({super.key});

  @override
  ConsumerState<DiscoverScreen> createState() => _DiscoverScreenState();
}

class _DiscoverScreenState extends ConsumerState<DiscoverScreen> {
  final _searchController = TextEditingController();
  String? _selectedLanguage;
  String? _selectedTopicId;
  bool _loading = false;
  String? _error;
  List<Topic> _topics = const [];
  List<Community> _communities = const [];
  final Set<String> _joiningIds = {};

  @override
  void initState() {
    super.initState();
    _loadInitial();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadInitial() async {
    final repo = ref.read(hearthRepositoryProvider);
    if (!repo.isConfigured) return;

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final results = await Future.wait([
        repo.fetchTopics(),
        repo.discoverCommunities(),
      ]);
      if (!mounted) return;
      setState(() {
        _topics = results[0] as List<Topic>;
        _communities = results[1] as List<Community>;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Unable to load communities right now. Please try again.';
      });
    }
  }

  Future<void> _search() async {
    final repo = ref.read(hearthRepositoryProvider);
    if (!repo.isConfigured) return;

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final results = await repo.discoverCommunities(
        query: _searchController.text,
        language: _selectedLanguage,
        topicId: _selectedTopicId,
      );
      if (!mounted) return;
      setState(() {
        _communities = results;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Search failed. Check your connection and retry.';
      });
    }
  }

  Future<void> _join(Community community) async {
    setState(() => _joiningIds.add(community.id));
    try {
      final status =
          await ref.read(hearthRepositoryProvider).joinCommunity(community.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            status == 'pending'
                ? 'Join request sent to ${community.name} moderators.'
                : 'Joined ${community.name}.',
          ),
        ),
      );
      await _search();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not join community: $e')),
      );
    } finally {
      if (mounted) setState(() => _joiningIds.remove(community.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final config = ref.watch(appConfigProvider);
    final c = context.hearthColors;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Discover'),
        actions: [
          IconButton(
            tooltip: 'Live Lounge',
            icon: const Icon(Icons.radio_rounded),
            onPressed: () => context.push('/lounge'),
          ),
          IconButton(
            tooltip: 'Community guidelines',
            icon: const Icon(Icons.shield_outlined),
            onPressed: () => context.push('/guidelines'),
          ),
          IconButton(
            tooltip: 'Create community',
            icon: const Icon(Icons.add_circle_outline_rounded),
            onPressed: () => context.push('/communities/new'),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _search,
        child: CustomScrollView(
          slivers: [
            if (!config.isSupabaseConfigured)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    HearthSpacing.md,
                    HearthSpacing.md,
                    HearthSpacing.md,
                    0,
                  ),
                  child: Column(
                    children: [
                      ConfigNoticeBanner(
                        config: config,
                        onSetupTap: () => context.push('/setup'),
                      ),
                      const SizedBox(height: HearthSpacing.md),
                      Card(
                        child: ListTile(
                          leading: Icon(
                            Icons.videocam_off_outlined,
                            color: c.accentPrimary,
                          ),
                          title: const Text('Preview pre-join room lobby'),
                          subtitle: const Text(
                            'Verify mic/camera default OFF and permission prompts.',
                          ),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: () => context.push(
                            '/rooms/preview/lobby?title=Pre-Join+Lobby+Preview',
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(HearthSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: _searchController,
                      textInputAction: TextInputAction.search,
                      onSubmitted: (_) => _search(),
                      decoration: InputDecoration(
                        hintText: 'Search moderated communities…',
                        prefixIcon: const Icon(Icons.search_rounded),
                        suffixIcon: _searchController.text.isNotEmpty
                            ? IconButton(
                                tooltip: 'Clear search',
                                icon: const Icon(Icons.close_rounded),
                                onPressed: () {
                                  _searchController.clear();
                                  _search();
                                },
                              )
                            : null,
                      ),
                    ),
                    const SizedBox(height: HearthSpacing.sm),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          FilterChip(
                            label: const Text('All languages'),
                            selected: _selectedLanguage == null,
                            onSelected: (_) {
                              setState(() => _selectedLanguage = null);
                              _search();
                            },
                          ),
                          const SizedBox(width: HearthSpacing.xs),
                          for (final lang in CuratedCatalog.languages.take(6))
                            Padding(
                              padding: const EdgeInsets.only(
                                right: HearthSpacing.xs,
                              ),
                              child: FilterChip(
                                label: Text(lang.label),
                                selected: _selectedLanguage == lang.code,
                                onSelected: (selected) {
                                  setState(
                                    () => _selectedLanguage =
                                        selected ? lang.code : null,
                                  );
                                  _search();
                                },
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (_topics.isNotEmpty) ...[
                      const SizedBox(height: HearthSpacing.xs),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: _topics.map((topic) {
                            final selected = _selectedTopicId == topic.id;
                            return Padding(
                              padding: const EdgeInsets.only(
                                right: HearthSpacing.xs,
                              ),
                              child: ChoiceChip(
                                label: Text(topic.name),
                                selected: selected,
                                onSelected: (val) {
                                  setState(
                                    () => _selectedTopicId =
                                        val ? topic.id : null,
                                  );
                                  _search();
                                },
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            if (!config.isSupabaseConfigured)
              SliverFillRemaining(
                hasScrollBody: false,
                child: EmptyStateView(
                  icon: Icons.explore_outlined,
                  title: 'Connect a Supabase backend',
                  message:
                      'Discovery queries live PostgreSQL communities via discover_communities. Configure SUPABASE_URL and SUPABASE_ANON_KEY to browse real communities.',
                  actionLabel: 'Setup guide',
                  onAction: () => context.push('/setup'),
                ),
              )
            else if (_loading)
              const SliverFillRemaining(
                child: LoadingSkeletonList(itemCount: 3),
              )
            else if (_error != null)
              SliverFillRemaining(
                hasScrollBody: false,
                child: ErrorStateView(
                  title: 'Could not load discovery',
                  message: _error!,
                  onRetry: _search,
                ),
              )
            else if (_communities.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: EmptyStateView(
                  icon: Icons.forum_outlined,
                  title: 'No matching communities',
                  message:
                      'Try clearing your filters or start a new moderated community around your interest.',
                  actionLabel: 'Create community',
                  onAction: () => context.push('/communities/new'),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(
                  HearthSpacing.md,
                  0,
                  HearthSpacing.md,
                  HearthSpacing.xxl,
                ),
                sliver: SliverList.separated(
                  itemCount: _communities.length,
                  separatorBuilder: (_, _) =>
                      const SizedBox(height: HearthSpacing.md),
                  itemBuilder: (context, index) {
                    final community = _communities[index];
                    final joining = _joiningIds.contains(community.id);
                    return CommunityCard(
                      community: community,
                      onTap: () => context.push('/communities/${community.id}'),
                      trailingAction: community.isMember
                          ? Text(
                              'Joined',
                              style: TextStyle(
                                color: c.statusLive,
                                fontWeight: FontWeight.w600,
                                fontSize: 13,
                              ),
                            )
                          : community.isPending
                              ? Text(
                                  'Pending',
                                  style: TextStyle(
                                    color: c.statusWarn,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 13,
                                  ),
                                )
                              : HearthButton(
                                  label: community.visibility ==
                                          'request_to_join'
                                      ? 'Request'
                                      : 'Join',
                                  loading: joining,
                                  onPressed: () => _join(community),
                                ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}
