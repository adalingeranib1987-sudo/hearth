import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/models/domain_models.dart';
import '../../core/providers.dart';
import '../../core/theme/hearth_theme.dart';
import '../../core/widgets/config_notice_banner.dart';
import '../../core/widgets/hearth_button.dart';
import '../../core/widgets/state_views.dart';

/// Safe Interest-Matched Live Lounge — Hearth's moderated alternative to
/// classic tag-based instant video chat (no random anonymous exposure).
class LoungeScreen extends ConsumerStatefulWidget {
  const LoungeScreen({super.key});

  @override
  ConsumerState<LoungeScreen> createState() => _LoungeScreenState();
}

class _LoungeScreenState extends ConsumerState<LoungeScreen> {
  static const _languages = <({String code, String label})>[
    (code: '', label: 'Any language'),
    (code: 'en', label: 'English'),
    (code: 'hi', label: 'Hindi'),
    (code: 'es', label: 'Spanish'),
    (code: 'fr', label: 'French'),
    (code: 'de', label: 'German'),
    (code: 'ja', label: 'Japanese'),
  ];

  bool _loading = true;
  bool _matching = false;
  String? _joiningRoomId;
  String? _error;

  List<Topic> _topics = const [];
  Set<String> _selectedTopicIds = {};
  String _selectedLanguage = '';
  List<LiveRoomMatch> _matches = const [];

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final config = ref.read(appConfigProvider);
    if (!config.isSupabaseConfigured) {
      setState(() => _loading = false);
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final repo = ref.read(hearthRepositoryProvider);
      final topics = await repo.fetchTopics();
      if (!mounted) return;
      _topics = topics;
      await _runMatch();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _runMatch() async {
    final config = ref.read(appConfigProvider);
    if (!config.isSupabaseConfigured) return;

    setState(() {
      _matching = true;
      _error = null;
    });

    try {
      final repo = ref.read(hearthRepositoryProvider);
      final rows = await repo.findMatchingRooms(
        topicIds: _selectedTopicIds.toList(),
        language: _selectedLanguage.isEmpty ? null : _selectedLanguage,
        limit: 12,
      );
      if (!mounted) return;
      setState(() => _matches = rows);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _matching = false);
    }
  }

  Future<void> _enterRoom(LiveRoomMatch match) async {
    setState(() {
      _joiningRoomId = match.roomId;
      _error = null;
    });
    try {
      if (!match.isMember && match.communityVisibility == 'public') {
        await ref
            .read(hearthRepositoryProvider)
            .joinCommunity(match.communityId);
      }
      if (!mounted) return;
      final encodedTitle = Uri.encodeComponent(match.roomTitle);
      context.push('/rooms/${match.roomId}/lobby?title=$encodedTitle');
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Could not enter room lobby: $e');
    } finally {
      if (mounted) setState(() => _joiningRoomId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final config = ref.watch(appConfigProvider);
    final c = context.hearthColors;
    final best = _matches.isNotEmpty ? _matches.first : null;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Live Lounge'),
        actions: [
          IconButton(
            tooltip: 'Refresh matches',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: config.isSupabaseConfigured && !_matching
                ? _runMatch
                : null,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _runMatch,
        child: ListView(
          padding: const EdgeInsets.all(HearthSpacing.md),
          children: [
            ConfigNoticeBanner(
              config: config,
              onSetupTap: () => context.push('/setup'),
            ),
            if (!config.isSupabaseConfigured)
              const SizedBox(height: HearthSpacing.md),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(HearthSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.radio_rounded, color: c.statusLive, size: 18),
                        const SizedBox(width: HearthSpacing.xs),
                        Text(
                          'INTEREST-MATCHED LOUNGE',
                          style: context.textTheme.labelSmall?.copyWith(
                            color: c.statusLive,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.6,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: HearthSpacing.sm),
                    Text(
                      'Jump into a live room that fits your interests',
                      style: context.textTheme.titleLarge,
                    ),
                    const SizedBox(height: HearthSpacing.xs),
                    Text(
                      'No random anonymous exposure. Every match is community-moderated, excludes blocked hosts, and opens with mic and camera off.',
                      style: context.textTheme.bodyMedium?.copyWith(
                        color: c.textSecondary,
                      ),
                    ),
                    const SizedBox(height: HearthSpacing.md),
                    HearthButton(
                      label: best != null
                          ? 'Join best match: ${best.roomTitle}'
                          : 'No live matches right now',
                      icon: Icons.arrow_forward_rounded,
                      expanded: true,
                      loading: best != null && _joiningRoomId == best.roomId,
                      onPressed: best != null && _joiningRoomId == null
                          ? () => _enterRoom(best)
                          : null,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: HearthSpacing.md),
            if (config.isSupabaseConfigured) ...[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Filter interests', style: context.textTheme.titleMedium),
                  DropdownButton<String>(
                    value: _selectedLanguage,
                    underline: const SizedBox.shrink(),
                    items: _languages
                        .map(
                          (l) => DropdownMenuItem(
                            value: l.code,
                            child: Text(l.label),
                          ),
                        )
                        .toList(),
                    onChanged: (val) {
                      setState(() => _selectedLanguage = val ?? '');
                      _runMatch();
                    },
                  ),
                ],
              ),
              const SizedBox(height: HearthSpacing.xs),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _topics.map((topic) {
                  final selected = _selectedTopicIds.contains(topic.id);
                  return FilterChip(
                    label: Text(topic.name),
                    selected: selected,
                    onSelected: (_) {
                      setState(() {
                        if (selected) {
                          _selectedTopicIds = Set.of(_selectedTopicIds)
                            ..remove(topic.id);
                        } else {
                          _selectedTopicIds = Set.of(_selectedTopicIds)
                            ..add(topic.id);
                        }
                      });
                      _runMatch();
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: HearthSpacing.lg),
            ],
            if (_loading || _matching)
              const SizedBox(
                height: 360,
                child: LoadingSkeletonList(itemCount: 3),
              )
            else if (_error != null)
              ErrorStateView(
                title: 'Could not load matches',
                message: _error!,
                onRetry: _runMatch,
              )
            else if (!config.isSupabaseConfigured)
              EmptyStateView(
                icon: Icons.cloud_off_outlined,
                title: 'Connect Supabase to browse live rooms',
                message:
                    'Once configured via --dart-define, Live Lounge ranks active community rooms matching your interests in real time.',
                actionLabel: 'View setup guide',
                onAction: () => context.push('/setup'),
              )
            else if (_matches.isEmpty)
              EmptyStateView(
                icon: Icons.forum_outlined,
                title: 'It is quiet right now',
                message:
                    'Broaden your interest tags or start a live room inside one of your communities.',
                actionLabel: 'My communities',
                onAction: () => context.go('/communities'),
              )
            else
              ..._matches.map(
                (m) => Padding(
                  padding: const EdgeInsets.only(bottom: HearthSpacing.md),
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(HearthSpacing.md),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    Icons.circle,
                                    size: 10,
                                    color: c.statusLive,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    'Live · ${m.activeParticipants}/${m.maxParticipants}',
                                    style: context.textTheme.labelMedium
                                        ?.copyWith(color: c.statusLive),
                                  ),
                                ],
                              ),
                              Text(
                                m.primaryLanguage.toUpperCase(),
                                style: context.textTheme.labelSmall?.copyWith(
                                  color: c.textTertiary,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: HearthSpacing.xs),
                          Text(
                            m.roomTitle,
                            style: context.textTheme.titleMedium,
                          ),
                          Text(
                            'in ${m.communityName}',
                            style: context.textTheme.bodySmall?.copyWith(
                              color: c.textSecondary,
                            ),
                          ),
                          if (m.matchedTopics.isNotEmpty) ...[
                            const SizedBox(height: HearthSpacing.sm),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: m.matchedTopics
                                  .map(
                                    (t) => Chip(
                                      label: Text(t),
                                      visualDensity: VisualDensity.compact,
                                    ),
                                  )
                                  .toList(),
                            ),
                          ],
                          const SizedBox(height: HearthSpacing.sm),
                          Align(
                            alignment: Alignment.centerRight,
                            child: HearthButton(
                              label: 'Enter lobby',
                              loading: _joiningRoomId == m.roomId,
                              onPressed: _joiningRoomId == null
                                  ? () => _enterRoom(m)
                                  : null,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
