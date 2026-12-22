import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/models/domain_models.dart';
import '../../core/providers.dart';
import '../../core/theme/hearth_theme.dart';
import '../../core/widgets/hearth_button.dart';
import '../../core/widgets/report_sheet.dart';
import '../../core/widgets/state_views.dart';

class InboxScreen extends ConsumerStatefulWidget {
  const InboxScreen({super.key});

  @override
  ConsumerState<InboxScreen> createState() => _InboxScreenState();
}

class _InboxScreenState extends ConsumerState<InboxScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  bool _loading = false;
  String? _error;
  List<Invitation> _invitations = const [];
  List<ConnectionItem> _connections = const [];
  List<AppNotification> _notifications = const [];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _load();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final repo = ref.read(hearthRepositoryProvider);
    if (!repo.isConfigured) return;

    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        repo.fetchInvitations(),
        repo.fetchConnections(),
        repo.fetchNotifications(),
      ]);
      if (!mounted) return;
      setState(() {
        _invitations = results[0] as List<Invitation>;
        _connections = results[1] as List<ConnectionItem>;
        _notifications = results[2] as List<AppNotification>;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Unable to load inbox right now.';
      });
    }
  }

  Future<void> _respond(String invitationId, String decision) async {
    try {
      await ref
          .read(hearthRepositoryProvider)
          .respondInvitation(invitationId, decision);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Invitation $decision.')),
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not update invitation: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final config = ref.watch(appConfigProvider);
    final myId = ref.read(hearthRepositoryProvider).currentUserId;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Inbox'),
        bottom: TabBar(
          controller: _tabController,
          tabs: const [
            Tab(text: 'Invites'),
            Tab(text: 'Connections'),
            Tab(text: 'Alerts'),
          ],
        ),
      ),
      body: !config.isSupabaseConfigured
          ? EmptyStateView(
              icon: Icons.inbox_outlined,
              title: 'Inbox requires backend setup',
              message:
                  'Consent-based invitations, accepted connections, and push alerts are powered by Supabase and FCM.',
              actionLabel: 'Setup guide',
              onAction: () => context.push('/setup'),
            )
          : _loading
              ? const LoadingSkeletonList(itemCount: 3)
              : _error != null
                  ? ErrorStateView(
                      title: 'Could not load inbox',
                      message: _error!,
                      onRetry: _load,
                    )
                  : TabBarView(
                      controller: _tabController,
                      children: [
                        _buildInvitationsTab(myId),
                        _buildConnectionsTab(),
                        _buildNotificationsTab(),
                      ],
                    ),
    );
  }

  Widget _buildInvitationsTab(String? myId) {
    if (_invitations.isEmpty) {
      return const EmptyStateView(
        icon: Icons.mail_outline_rounded,
        title: 'No invitations yet',
        message:
            'Direct connections always require an explicit invite and acceptance.',
      );
    }

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.separated(
        padding: const EdgeInsets.all(HearthSpacing.md),
        itemCount: _invitations.length,
        separatorBuilder: (_, _) => const SizedBox(height: HearthSpacing.sm),
        itemBuilder: (context, index) {
          final inv = _invitations[index];
          final isIncoming = inv.inviteeId == myId;
          return Card(
            child: Padding(
              padding: const EdgeInsets.all(HearthSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          inv.otherDisplayName,
                          style: context.textTheme.titleMedium,
                        ),
                      ),
                      Chip(label: Text(inv.status.toUpperCase())),
                    ],
                  ),
                  Text(
                    isIncoming
                        ? 'Incoming ${inv.type} invitation'
                        : 'Sent ${inv.type} invitation',
                    style: context.textTheme.bodySmall,
                  ),
                  if (inv.message.isNotEmpty) ...[
                    const SizedBox(height: HearthSpacing.xs),
                    Text(inv.message, style: context.textTheme.bodyMedium),
                  ],
                  if (inv.isPending) ...[
                    const SizedBox(height: HearthSpacing.sm),
                    Row(
                      children: isIncoming
                          ? [
                              HearthButton(
                                label: 'Accept',
                                onPressed: () => _respond(inv.id, 'accept'),
                              ),
                              const SizedBox(width: HearthSpacing.xs),
                              HearthButton(
                                label: 'Decline',
                                variant: HearthButtonVariant.secondary,
                                onPressed: () => _respond(inv.id, 'decline'),
                              ),
                            ]
                          : [
                              HearthButton(
                                label: 'Revoke',
                                variant: HearthButtonVariant.secondary,
                                onPressed: () => _respond(inv.id, 'revoke'),
                              ),
                            ],
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildConnectionsTab() {
    if (_connections.isEmpty) {
      return const EmptyStateView(
        icon: Icons.people_outline_rounded,
        title: 'No connections yet',
        message:
            'Members whose invitations you accept will appear in your trusted circle.',
      );
    }

    final c = context.hearthColors;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.separated(
        padding: const EdgeInsets.all(HearthSpacing.md),
        itemCount: _connections.length,
        separatorBuilder: (_, _) => const Divider(),
        itemBuilder: (context, index) {
          final item = _connections[index];
          return ListTile(
            leading: CircleAvatar(
              backgroundColor: c.statusLiveSoft,
              child: Text(
                item.displayName.isNotEmpty
                    ? item.displayName[0].toUpperCase()
                    : '?',
                style: TextStyle(color: c.statusLive),
              ),
            ),
            title: Text(item.displayName),
            subtitle: item.username != null ? Text('@${item.username}') : null,
            trailing: IconButton(
              tooltip: 'Report or block connection',
              icon: const Icon(Icons.more_vert_rounded),
              onPressed: () => showReportSheet(
                context,
                targetType: 'user',
                targetId: item.userId,
                targetLabel: item.displayName,
                blockableUserId: item.userId,
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildNotificationsTab() {
    if (_notifications.isEmpty) {
      return const EmptyStateView(
        icon: Icons.notifications_none_rounded,
        title: 'All caught up',
        message:
            'Room starts, invitations, join approvals, and moderation notices appear here.',
      );
    }

    final c = context.hearthColors;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.separated(
        padding: const EdgeInsets.all(HearthSpacing.md),
        itemCount: _notifications.length,
        separatorBuilder: (_, _) => const Divider(),
        itemBuilder: (context, index) {
          final note = _notifications[index];
          final when = note.createdAt != null
              ? DateFormat.MMMd().add_jm().format(note.createdAt!.toLocal())
              : '';
          return ListTile(
            leading: Icon(
              note.isRead
                  ? Icons.notifications_none_rounded
                  : Icons.notifications_active_rounded,
              color: note.isRead ? c.textTertiary : c.accentPrimary,
            ),
            title: Text(
              note.title,
              style: TextStyle(
                fontWeight: note.isRead ? FontWeight.w500 : FontWeight.w700,
              ),
            ),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(note.body),
                if (when.isNotEmpty)
                  Text(when, style: context.textTheme.labelSmall),
              ],
            ),
            onTap: () async {
              if (!note.isRead) {
                await ref
                    .read(hearthRepositoryProvider)
                    .markNotificationRead(note.id);
                await _load();
              }
            },
          );
        },
      ),
    );
  }
}
