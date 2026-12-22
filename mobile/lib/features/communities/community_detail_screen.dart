import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/constants/curated_catalog.dart';
import '../../core/models/domain_models.dart';
import '../../core/providers.dart';
import '../../core/theme/hearth_theme.dart';
import '../../core/widgets/hearth_button.dart';
import '../../core/widgets/report_sheet.dart';
import '../../core/widgets/state_views.dart';

class CommunityDetailScreen extends ConsumerStatefulWidget {
  const CommunityDetailScreen({
    required this.communityId,
    super.key,
  });

  final String communityId;

  @override
  ConsumerState<CommunityDetailScreen> createState() =>
      _CommunityDetailScreenState();
}

class _CommunityDetailScreenState extends ConsumerState<CommunityDetailScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final _messageController = TextEditingController();
  RealtimeChannel? _messageChannel;

  bool _loading = true;
  String? _error;
  Community? _community;
  List<Room> _rooms = const [];
  List<ChatMessage> _messages = const [];
  List<CommunityMember> _members = const [];
  bool _sendingMessage = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    _load();
  }

  @override
  void dispose() {
    _messageChannel?.unsubscribe();
    _tabController.dispose();
    _messageController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final repo = ref.read(hearthRepositoryProvider);
    if (!repo.isConfigured) {
      setState(() => _loading = false);
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final community = await repo.fetchCommunity(widget.communityId);
      List<Room> rooms = const [];
      List<ChatMessage> messages = const [];
      List<CommunityMember> members = const [];

      if (community.isMember) {
        final results = await Future.wait([
          repo.fetchRooms(widget.communityId),
          repo.fetchMessages(widget.communityId),
          repo.fetchCommunityMembers(widget.communityId),
        ]);
        rooms = results[0] as List<Room>;
        messages = results[1] as List<ChatMessage>;
        members = results[2] as List<CommunityMember>;
        _ensureRealtimeSubscribed();
      }

      if (!mounted) return;
      setState(() {
        _community = community;
        _rooms = rooms;
        _messages = messages;
        _members = members;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Unable to load community details.';
      });
    }
  }

  void _ensureRealtimeSubscribed() {
    if (_messageChannel != null) return;
    _messageChannel = ref
        .read(hearthRepositoryProvider)
        .subscribeToCommunityMessages(widget.communityId, _refreshMessages);
  }

  Future<void> _refreshMessages() async {
    try {
      final messages = await ref
          .read(hearthRepositoryProvider)
          .fetchMessages(widget.communityId);
      if (mounted) setState(() => _messages = messages);
    } catch (_) {
      // Quietly ignore transient realtime refresh errors.
    }
  }

  Future<void> _join() async {
    try {
      final status = await ref
          .read(hearthRepositoryProvider)
          .joinCommunity(widget.communityId);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            status == 'pending'
                ? 'Join request submitted for moderator approval.'
                : 'Welcome to the community!',
          ),
        ),
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not join: $e')),
      );
    }
  }

  Future<void> _sendMessage() async {
    final text = _messageController.text.trim();
    if (text.isEmpty || _sendingMessage) return;
    setState(() => _sendingMessage = true);
    try {
      final msg = await ref.read(hearthRepositoryProvider).sendMessage(
            communityId: widget.communityId,
            body: text,
          );
      _messageController.clear();
      if (mounted) {
        setState(() {
          _messages = [..._messages, msg];
          _sendingMessage = false;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _sendingMessage = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not send message: $e')),
      );
    }
  }

  Future<void> _showCreateRoomDialog() async {
    final titleCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    final created = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Start a video room'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: titleCtrl,
              decoration: const InputDecoration(
                labelText: 'Room title',
                hintText: 'e.g. Sunday Book Discussion',
              ),
            ),
            const SizedBox(height: HearthSpacing.sm),
            TextField(
              controller: descCtrl,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Topic / prompt (optional)',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Start room'),
          ),
        ],
      ),
    );
    if (created != true || titleCtrl.text.trim().isEmpty) return;

    try {
      final room = await ref.read(hearthRepositoryProvider).createRoom(
            communityId: widget.communityId,
            title: titleCtrl.text,
            description: descCtrl.text,
            maxParticipants: _community?.maxRoomSize ?? 12,
          );
      if (!mounted) return;
      context.push(
        '/rooms/${room.id}/lobby?title=${Uri.encodeComponent(room.title)}',
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not start room: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final community = _community;
    final c = context.hearthColors;

    return Scaffold(
      appBar: AppBar(
        title: Text(community?.name ?? 'Community'),
        actions: [
          if (community != null)
            PopupMenuButton<String>(
              tooltip: 'Community actions',
              onSelected: (action) async {
                if (action == 'report') {
                  await showReportSheet(
                    context,
                    targetType: 'community',
                    targetId: community.id,
                    targetLabel: community.name,
                  );
                } else if (action == 'leave') {
                  await ref
                      .read(hearthRepositoryProvider)
                      .leaveCommunity(community.id);
                  if (mounted) await _load();
                }
              },
              itemBuilder: (context) => [
                const PopupMenuItem(
                  value: 'report',
                  child: Text('Report community'),
                ),
                if (community.isMember && community.membershipRole != 'owner')
                  const PopupMenuItem(
                    value: 'leave',
                    child: Text('Leave community'),
                  ),
              ],
            ),
        ],
        bottom: TabBar(
          controller: _tabController,
          tabs: const [
            Tab(text: 'Rooms'),
            Tab(text: 'Chat'),
            Tab(text: 'Members'),
            Tab(text: 'Rules'),
          ],
        ),
      ),
      body: _loading
          ? const LoadingSkeletonList(itemCount: 3)
          : _error != null
              ? ErrorStateView(
                  title: 'Could not load community',
                  message: _error!,
                  onRetry: _load,
                )
              : community == null
                  ? const EmptyStateView(
                      icon: Icons.forum_outlined,
                      title: 'Community unavailable',
                      message:
                          'Connect your Supabase backend or check the community ID.',
                    )
                  : !community.isMember
                      ? _buildNonMemberGate(community, c)
                      : TabBarView(
                          controller: _tabController,
                          children: [
                            _buildRoomsTab(community, c),
                            _buildChatTab(c),
                            _buildMembersTab(c),
                            _buildGuidelinesTab(community, c),
                          ],
                        ),
    );
  }

  Widget _buildNonMemberGate(Community community, HearthColors c) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(HearthSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(community.name, style: context.textTheme.headlineSmall),
          const SizedBox(height: HearthSpacing.xs),
          Text(community.description, style: context.textTheme.bodyLarge),
          const SizedBox(height: HearthSpacing.md),
          Text(
            'Join this community to view active video rooms, read discussions, and connect with members.',
            style: context.textTheme.bodyMedium,
          ),
          const SizedBox(height: HearthSpacing.lg),
          HearthButton(
            label: community.isPending
                ? 'Request pending approval'
                : community.visibility == 'request_to_join'
                    ? 'Request to join'
                    : 'Join community',
            expanded: true,
            onPressed: community.isPending ? null : _join,
          ),
          const SizedBox(height: HearthSpacing.xl),
          Text('House rules', style: context.textTheme.titleMedium),
          const SizedBox(height: HearthSpacing.xs),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(HearthSpacing.md),
            decoration: BoxDecoration(
              color: c.bgSurface,
              borderRadius: BorderRadius.circular(HearthRadius.card),
              border: Border.all(color: c.borderHairline),
            ),
            child: Text(
              community.guidelinesText.isNotEmpty
                  ? community.guidelinesText
                  : CuratedCatalog.platformGuidelinesFallback,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRoomsTab(Community community, HearthColors c) {
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(HearthSpacing.md),
        children: [
          HearthButton(
            label: 'Start a video room',
            icon: Icons.videocam_outlined,
            expanded: true,
            onPressed: _showCreateRoomDialog,
          ),
          const SizedBox(height: HearthSpacing.md),
          if (_rooms.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: HearthSpacing.xl),
              child: EmptyStateView(
                icon: Icons.video_call_outlined,
                title: 'No rooms active right now',
                message:
                    'Start a moderated discussion room whenever your circle is ready to talk.',
              ),
            )
          else
            for (final room in _rooms)
              Padding(
                padding: const EdgeInsets.only(bottom: HearthSpacing.sm),
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(HearthSpacing.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: room.isLive
                                    ? c.statusLiveSoft
                                    : c.bgSubtle,
                                borderRadius:
                                    BorderRadius.circular(HearthRadius.pill),
                              ),
                              child: Text(
                                room.isLocked
                                    ? 'LOCKED'
                                    : room.status.toUpperCase(),
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: room.isLive
                                      ? c.statusLive
                                      : c.textSecondary,
                                ),
                              ),
                            ),
                            const Spacer(),
                            Text(
                              'Up to ${room.maxParticipants}',
                              style: context.textTheme.labelSmall,
                            ),
                          ],
                        ),
                        const SizedBox(height: HearthSpacing.xs),
                        Text(room.title, style: context.textTheme.titleMedium),
                        if (room.description.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            room.description,
                            style: context.textTheme.bodyMedium,
                          ),
                        ],
                        const SizedBox(height: HearthSpacing.sm),
                        Row(
                          children: [
                            HearthButton(
                              label: 'Enter lobby',
                              icon: Icons.meeting_room_outlined,
                              onPressed: () => context.push(
                                '/rooms/${room.id}/lobby?title=${Uri.encodeComponent(room.title)}',
                              ),
                            ),
                            const SizedBox(width: HearthSpacing.xs),
                            IconButton(
                              tooltip: 'Report room',
                              icon: const Icon(Icons.flag_outlined),
                              onPressed: () => showReportSheet(
                                context,
                                targetType: 'room',
                                targetId: room.id,
                                targetLabel: room.title,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
        ],
      ),
    );
  }

  Widget _buildChatTab(HearthColors c) {
    final myId = ref.read(hearthRepositoryProvider).currentUserId;
    final canModerate = _community?.isModerator ?? false;

    return Column(
      children: [
        Expanded(
          child: _messages.isEmpty
              ? const EmptyStateView(
                  icon: Icons.chat_bubble_outline_rounded,
                  title: 'Start the conversation',
                  message:
                      'Messages are real-time, block-filtered, and visible only to active community members.',
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(HearthSpacing.md),
                  itemCount: _messages.length,
                  itemBuilder: (context, index) {
                    final msg = _messages[index];
                    final isMine = msg.authorId == myId;
                    final timeStr = msg.createdAt != null
                        ? DateFormat.jm().format(msg.createdAt!.toLocal())
                        : '';
                    return Padding(
                      padding: const EdgeInsets.only(bottom: HearthSpacing.sm),
                      child: Align(
                        alignment: isMine
                            ? Alignment.centerRight
                            : Alignment.centerLeft,
                        child: Container(
                          constraints: const BoxConstraints(maxWidth: 320),
                          padding: const EdgeInsets.all(HearthSpacing.sm),
                          decoration: BoxDecoration(
                            color: isMine ? c.accentPrimarySoft : c.bgSurface,
                            borderRadius:
                                BorderRadius.circular(HearthRadius.card),
                            border: Border.all(color: c.borderHairline),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    isMine ? 'You' : msg.authorName,
                                    style: context.textTheme.labelSmall?.copyWith(
                                      color: c.textPrimary,
                                    ),
                                  ),
                                  if (timeStr.isNotEmpty) ...[
                                    const SizedBox(width: 6),
                                    Text(
                                      timeStr,
                                      style: context.textTheme.labelSmall,
                                    ),
                                  ],
                                  const Spacer(),
                                  PopupMenuButton<String>(
                                    padding: EdgeInsets.zero,
                                    iconSize: 16,
                                    tooltip: 'Message options',
                                    onSelected: (value) async {
                                      if (value == 'report') {
                                        await showReportSheet(
                                          context,
                                          targetType: 'message',
                                          targetId: msg.id,
                                          targetLabel:
                                              'Message by ${msg.authorName}',
                                          blockableUserId: msg.authorId,
                                        );
                                      } else if (value == 'delete') {
                                        await ref
                                            .read(hearthRepositoryProvider)
                                            .deleteMessage(msg.id);
                                        await _refreshMessages();
                                      }
                                    },
                                    itemBuilder: (context) => [
                                      if (!isMine)
                                        const PopupMenuItem(
                                          value: 'report',
                                          child: Text('Report / Block'),
                                        ),
                                      if (isMine || canModerate)
                                        const PopupMenuItem(
                                          value: 'delete',
                                          child: Text('Delete message'),
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(msg.body, style: context.textTheme.bodyLarge),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
        SafeArea(
          top: false,
          child: Container(
            padding: const EdgeInsets.all(HearthSpacing.sm),
            decoration: BoxDecoration(
              color: c.bgSurface,
              border: Border(top: BorderSide(color: c.borderHairline)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _messageController,
                    maxLines: 3,
                    minLines: 1,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _sendMessage(),
                    decoration: const InputDecoration(
                      hintText: 'Write a thoughtful message…',
                    ),
                  ),
                ),
                const SizedBox(width: HearthSpacing.xs),
                IconButton.filled(
                  tooltip: 'Send message',
                  icon: const Icon(Icons.send_rounded),
                  onPressed: _sendingMessage ? null : _sendMessage,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMembersTab(HearthColors c) {
    final myId = ref.read(hearthRepositoryProvider).currentUserId;
    if (_members.isEmpty) {
      return const EmptyStateView(
        icon: Icons.people_outline_rounded,
        title: 'No visible members',
        message: 'Members of this community will appear here.',
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.all(HearthSpacing.md),
      itemCount: _members.length,
      separatorBuilder: (_, _) => const Divider(),
      itemBuilder: (context, index) {
        final member = _members[index];
        final isMe = member.userId == myId;
        return ListTile(
          leading: CircleAvatar(
            backgroundColor: c.accentPrimarySoft,
            child: Text(
              member.displayName.isNotEmpty
                  ? member.displayName[0].toUpperCase()
                  : '?',
              style: TextStyle(
                color: c.accentPrimary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          title: Text(member.displayName),
          subtitle: Text(member.role.toUpperCase()),
          trailing: isMe
              ? null
              : PopupMenuButton<String>(
                  tooltip: 'Member options',
                  onSelected: (value) async {
                    if (value == 'invite') {
                      final messenger = ScaffoldMessenger.of(context);
                      await ref
                          .read(hearthRepositoryProvider)
                          .sendInvitation(
                            inviteeId: member.userId,
                            type: 'connection',
                            message:
                                'Would you like to connect from ${_community?.name ?? 'our community'}?',
                          );
                      if (mounted) {
                        messenger.showSnackBar(
                          const SnackBar(
                            content: Text('Connection invitation sent.'),
                          ),
                        );
                      }
                    } else if (value == 'report') {
                      await showReportSheet(
                        context,
                        targetType: 'user',
                        targetId: member.userId,
                        targetLabel: member.displayName,
                        blockableUserId: member.userId,
                      );
                    }
                  },
                  itemBuilder: (context) => const [
                    PopupMenuItem(
                      value: 'invite',
                      child: Text('Send connection invite'),
                    ),
                    PopupMenuItem(
                      value: 'report',
                      child: Text('Report or block'),
                    ),
                  ],
                ),
        );
      },
    );
  }

  Widget _buildGuidelinesTab(Community community, HearthColors c) {
    return ListView(
      padding: const EdgeInsets.all(HearthSpacing.lg),
      children: [
        Text(
          'House rules (v${community.guidelinesVersion})',
          style: context.textTheme.titleLarge,
        ),
        const SizedBox(height: HearthSpacing.sm),
        Container(
          padding: const EdgeInsets.all(HearthSpacing.md),
          decoration: BoxDecoration(
            color: c.bgSurface,
            borderRadius: BorderRadius.circular(HearthRadius.card),
            border: Border.all(color: c.borderHairline),
          ),
          child: Text(
            community.guidelinesText.isNotEmpty
                ? community.guidelinesText
                : CuratedCatalog.platformGuidelinesFallback,
            style: context.textTheme.bodyLarge,
          ),
        ),
        const SizedBox(height: HearthSpacing.md),
        HearthButton(
          label: 'View platform guidelines',
          variant: HearthButtonVariant.secondary,
          onPressed: () => context.push('/guidelines'),
        ),
      ],
    );
  }
}
