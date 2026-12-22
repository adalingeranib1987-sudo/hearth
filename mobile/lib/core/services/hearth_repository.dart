import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_config.dart';
import '../constants/curated_catalog.dart';
import '../models/domain_models.dart';
import '../network/api_client.dart';
import 'supabase_service.dart';

/// Real data repository backed strictly by Supabase PostgREST, RPCs, Realtime,
/// and Edge Functions. NEVER returns fake users, fake communities, or fake
/// video tokens.
class HearthRepository {
  HearthRepository({
    required this.config,
    required this.apiClient,
    this._clientOverride,
  });

  final AppConfig config;
  final ApiClient apiClient;
  final SupabaseClient? _clientOverride;

  SupabaseClient? get _client => _clientOverride ?? SupabaseService.clientOrNull;

  bool get isConfigured => config.isSupabaseConfigured && _client != null;

  String? get currentUserId => _client?.auth.currentUser?.id;

  SupabaseClient _requireClient() {
    final client = _client;
    if (!config.isSupabaseConfigured || client == null) {
      throw const HearthApiException(
        statusCode: 503,
        code: 'BACKEND_UNCONFIGURED',
        message:
            'Supabase is not configured. Provide SUPABASE_URL and SUPABASE_ANON_KEY via --dart-define.',
      );
    }
    return client;
  }

  // ---------------------------------------------------------------------------
  // Profile, Onboarding & Guidelines
  // ---------------------------------------------------------------------------

  Future<UserProfile?> fetchMyProfile() async {
    final client = _requireClient();
    final uid = client.auth.currentUser?.id;
    if (uid == null) return null;

    final row = await client
        .from('profiles')
        .select('*, users!inner(account_status, suspended_until, platform_role)')
        .eq('user_id', uid)
        .maybeSingle();

    if (row == null) return null;
    return UserProfile.fromJson(row);
  }

  Future<UserProfile> updateMyProfile({
    required String displayName,
    String? username,
    required String bio,
    List<String>? languages,
    String? timezone,
    String? themePreference,
    bool? onboardingCompleted,
  }) async {
    final client = _requireClient();
    final uid = client.auth.currentUser?.id;
    if (uid == null) {
      throw const HearthApiException(
        statusCode: 401,
        code: 'UNAUTHORIZED',
        message: 'Please sign in to update your profile.',
      );
    }

    final patch = <String, dynamic>{
      'display_name': displayName.trim(),
      'bio': bio.trim(),
      if (username != null)
        'username': username.trim().isEmpty ? null : username.trim(),
      'languages': ?languages,
      'timezone': ?timezone,
      'theme_preference': ?themePreference,
      'onboarding_completed': ?onboardingCompleted,
    };

    final row = await client
        .from('profiles')
        .update(patch)
        .eq('user_id', uid)
        .select('*, users!inner(account_status, suspended_until, platform_role)')
        .single();
    return UserProfile.fromJson(row);
  }

  Future<List<Topic>> fetchTopics() async {
    final client = _requireClient();
    final rows = await client
        .from('topics')
        .select('id, slug, name, category, description')
        .eq('is_active', true)
        .order('category')
        .order('name');
    return rows.map((r) => Topic.fromJson(r)).toList();
  }

  Future<Set<String>> fetchMyTopicIds() async {
    final client = _requireClient();
    final uid = client.auth.currentUser?.id;
    if (uid == null) return {};
    final rows = await client
        .from('user_interests')
        .select('topic_id')
        .eq('user_id', uid);
    return rows.map((r) => r['topic_id'].toString()).toSet();
  }

  Future<void> saveMyInterests(List<String> topicIds) async {
    final client = _requireClient();
    final uid = client.auth.currentUser?.id;
    if (uid == null) return;
    await client.from('user_interests').delete().eq('user_id', uid);
    if (topicIds.isEmpty) return;
    await client.from('user_interests').insert(
          topicIds.map((id) => {'user_id': uid, 'topic_id': id}).toList(),
        );
  }

  Future<GuidelinesDocument> fetchCurrentGuidelines() async {
    final client = _requireClient();
    final row = await client
        .from('guidelines_documents')
        .select('version, title, body_markdown, published_at')
        .eq('is_current', true)
        .maybeSingle();

    if (row == null) {
      return const GuidelinesDocument(
        version: CuratedCatalog.currentGuidelinesFallbackVersion,
        title: 'Hearth Community Guidelines',
        bodyMarkdown: CuratedCatalog.platformGuidelinesFallback,
      );
    }
    return GuidelinesDocument.fromJson(row);
  }

  Future<void> acceptGuidelines(String version) async {
    final client = _requireClient();
    await client.rpc('accept_guidelines', params: {'p_version': version});
  }

  // ---------------------------------------------------------------------------
  // Discovery & Communities
  // ---------------------------------------------------------------------------

  Future<List<Community>> discoverCommunities({
    String query = '',
    String? language,
    String? topicId,
    int limit = 30,
    int offset = 0,
  }) async {
    final client = _requireClient();
    final result = await client.rpc(
      'discover_communities',
      params: {
        'p_query': query.trim().isEmpty ? null : query.trim(),
        'p_language': (language == null || language.isEmpty) ? null : language,
        'p_topic_id': (topicId == null || topicId.isEmpty) ? null : topicId,
        'p_limit': limit,
        'p_offset': offset,
      },
    );
    if (result is List) {
      return result
          .whereType<Map<String, dynamic>>()
          .map(Community.fromJson)
          .toList();
    }
    return const [];
  }

  Future<List<Community>> fetchMyCommunities() async {
    final client = _requireClient();
    final uid = client.auth.currentUser?.id;
    if (uid == null) return const [];

    final rows = await client
        .from('community_memberships')
        .select(
          'role, status, communities!inner(id, slug, name, description, cover_url, primary_language, visibility, guidelines_text, guidelines_version, max_room_size, created_by, created_at)',
        )
        .eq('user_id', uid)
        .inFilter('status', ['active', 'pending']);

    return rows.map((row) {
      final comm = Map<String, dynamic>.from(
        row['communities'] as Map<String, dynamic>,
      );
      comm['membership_role'] = row['role'];
      comm['membership_status'] = row['status'];
      return Community.fromJson(comm);
    }).toList();
  }

  Future<Community> fetchCommunity(String communityId) async {
    final client = _requireClient();
    final row = await client
        .from('communities')
        .select('*')
        .eq('id', communityId)
        .single();

    final uid = client.auth.currentUser?.id;
    String? role;
    String? status;
    if (uid != null) {
      final membership = await client
          .from('community_memberships')
          .select('role, status')
          .eq('community_id', communityId)
          .eq('user_id', uid)
          .maybeSingle();
      role = membership?['role'] as String?;
      status = membership?['status'] as String?;
    }

    final merged = Map<String, dynamic>.from(row)
      ..['membership_role'] = role
      ..['membership_status'] = status;
    return Community.fromJson(merged);
  }

  Future<Community> createCommunity({
    required String name,
    required String description,
    required String primaryLanguage,
    required String visibility,
    required String guidelinesText,
    required int maxRoomSize,
    List<String> topicIds = const [],
  }) async {
    final client = _requireClient();
    final uid = client.auth.currentUser?.id;
    if (uid == null) {
      throw const HearthApiException(
        statusCode: 401,
        code: 'UNAUTHORIZED',
        message: 'Sign in to create a community.',
      );
    }

    final slugBase = name
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    final suffix = DateTime.now().millisecondsSinceEpoch.toString().substring(8);
    final slug = '${slugBase.isEmpty ? 'community' : slugBase}-$suffix';

    final row = await client
        .from('communities')
        .insert({
          'name': name.trim(),
          'slug': slug,
          'description': description.trim(),
          'primary_language': primaryLanguage,
          'visibility': visibility,
          'guidelines_text': guidelinesText.trim(),
          'max_room_size': maxRoomSize,
          'created_by': uid,
        })
        .select('*')
        .single();

    final communityId = row['id'] as String;
    if (topicIds.isNotEmpty) {
      await client.from('community_topics').insert(
            topicIds
                .map((tid) => {'community_id': communityId, 'topic_id': tid})
                .toList(),
          );
    }

    final merged = Map<String, dynamic>.from(row)
      ..['membership_role'] = 'owner'
      ..['membership_status'] = 'active';
    return Community.fromJson(merged);
  }

  Future<String> joinCommunity(String communityId) async {
    final client = _requireClient();
    final result = await client.rpc(
      'join_community',
      params: {'p_community_id': communityId},
    );
    if (result is Map<String, dynamic>) {
      return (result['status'] ?? 'active').toString();
    }
    return 'active';
  }

  Future<List<LiveRoomMatch>> findMatchingRooms({
    List<String> topicIds = const [],
    String? language,
    String? excludeRoomId,
    int limit = 12,
  }) async {
    final client = _requireClient();
    final rows = await client.rpc(
      'find_matching_rooms',
      params: {
        'p_topic_ids': topicIds.isEmpty ? null : topicIds,
        'p_language': (language == null || language.isEmpty) ? null : language,
        'p_exclude_room_id': excludeRoomId,
        'p_limit': limit,
      },
    );
    if (rows is List) {
      return rows
          .whereType<Map>()
          .map((r) => LiveRoomMatch.fromJson(Map<String, dynamic>.from(r)))
          .toList();
    }
    return const [];
  }

  Future<void> leaveCommunity(String communityId) async {
    final client = _requireClient();
    final uid = client.auth.currentUser?.id;
    if (uid == null) return;
    await client
        .from('community_memberships')
        .update({'status': 'left'})
        .eq('community_id', communityId)
        .eq('user_id', uid);
  }

  Future<List<CommunityMember>> fetchCommunityMembers(String communityId) async {
    final client = _requireClient();
    final rows = await client
        .from('community_memberships')
        .select('user_id, role, status, joined_at')
        .eq('community_id', communityId)
        .eq('status', 'active')
        .order('role')
        .order('joined_at');

    if (rows.isEmpty) return const [];
    final userIds = rows
        .map((r) => r['user_id']?.toString() ?? '')
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList();

    final byId = <String, Map<String, dynamic>>{};
    if (userIds.isNotEmpty) {
      final profiles = await client
          .from('profiles')
          .select('user_id, display_name, username, avatar_url')
          .inFilter('user_id', userIds);
      for (final p in profiles) {
        final uid = p['user_id']?.toString();
        if (uid != null) byId[uid] = p;
      }
    }

    return rows.map((row) {
      final uid = row['user_id']?.toString() ?? '';
      final merged = Map<String, dynamic>.from(row);
      if (byId.containsKey(uid)) merged['profiles'] = byId[uid];
      return CommunityMember.fromJson(merged);
    }).toList();
  }

  // ---------------------------------------------------------------------------
  // Rooms & LiveKit Server Authorization
  // ---------------------------------------------------------------------------

  Future<List<Room>> fetchRooms(String communityId) async {
    final client = _requireClient();
    final rows = await client
        .from('rooms')
        .select('*')
        .eq('community_id', communityId)
        .neq('status', 'ended')
        .order('status')
        .order('created_at', ascending: false);
    return rows.map(Room.fromJson).toList();
  }

  Future<Room> fetchRoom(String roomId) async {
    final client = _requireClient();
    final row = await client.from('rooms').select('*').eq('id', roomId).single();
    return Room.fromJson(row);
  }

  Future<Room> createRoom({
    required String communityId,
    required String title,
    String description = '',
    int maxParticipants = 12,
    bool startImmediately = true,
  }) async {
    final client = _requireClient();
    final uid = client.auth.currentUser?.id;
    final roomSlug =
        'hearth-${DateTime.now().millisecondsSinceEpoch}-${communityId.substring(0, 8)}';
    final row = await client
        .from('rooms')
        .insert({
          'community_id': communityId,
          'host_id': uid,
          'title': title.trim(),
          'description': description.trim(),
          'livekit_room_name': roomSlug,
          'status': startImmediately ? 'live' : 'scheduled',
          'max_participants': maxParticipants,
          if (startImmediately)
            'started_at': DateTime.now().toUtc().toIso8601String(),
        })
        .select('*')
        .single();
    return Room.fromJson(row);
  }

  Future<LiveKitTokenGrant> requestLiveKitToken(String roomId) async {
    final json = await apiClient.postJson('/livekit-token', {'roomId': roomId});
    return LiveKitTokenGrant.fromJson(json);
  }

  Future<void> sendRoomControl({
    required String roomId,
    required String action,
    String? targetUserId,
    String? reason,
  }) async {
    await apiClient.postJson('/room-control', {
      'roomId': roomId,
      'action': action,
      'targetUserId': ?targetUserId,
      if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
    });
  }

  // ---------------------------------------------------------------------------
  // Text Chat & Realtime
  // ---------------------------------------------------------------------------

  Future<List<ChatMessage>> fetchMessages(
    String communityId, {
    String? roomId,
    int limit = 60,
  }) async {
    final client = _requireClient();
    var query = client
        .from('messages')
        .select('*')
        .eq('community_id', communityId)
        .isFilter('deleted_at', null);

    if (roomId != null) {
      query = query.eq('room_id', roomId);
    } else {
      query = query.isFilter('room_id', null);
    }

    final rows = await query
        .order('created_at', ascending: true)
        .limit(limit);

    if (rows.isEmpty) return const [];
    final authorIds = rows
        .map((r) => r['author_id']?.toString() ?? '')
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList();

    final byId = <String, Map<String, dynamic>>{};
    if (authorIds.isNotEmpty) {
      final profiles = await client
          .from('profiles')
          .select('user_id, display_name, avatar_url')
          .inFilter('user_id', authorIds);
      for (final p in profiles) {
        final uid = p['user_id']?.toString();
        if (uid != null) byId[uid] = p;
      }
    }

    return rows.map((row) {
      final authorId = row['author_id']?.toString() ?? '';
      final merged = Map<String, dynamic>.from(row);
      if (byId.containsKey(authorId)) merged['profiles'] = byId[authorId];
      return ChatMessage.fromJson(merged);
    }).toList();
  }

  Future<ChatMessage> sendMessage({
    required String communityId,
    required String body,
    String? roomId,
    String? replyToId,
  }) async {
    final client = _requireClient();
    final uid = client.auth.currentUser?.id;
    if (uid == null) {
      throw const HearthApiException(
        statusCode: 401,
        code: 'UNAUTHORIZED',
        message: 'Sign in to post messages.',
      );
    }
    final row = await client
        .from('messages')
        .insert({
          'community_id': communityId,
          'room_id': roomId,
          'author_id': uid,
          'reply_to_id': replyToId,
          'body': body.trim(),
        })
        .select('*')
        .single();

    final profile = await client
        .from('profiles')
        .select('user_id, display_name, avatar_url')
        .eq('user_id', uid)
        .maybeSingle();
    final merged = Map<String, dynamic>.from(row);
    if (profile != null) merged['profiles'] = profile;
    return ChatMessage.fromJson(merged);
  }

  Future<void> deleteMessage(String messageId) async {
    final client = _requireClient();
    final uid = client.auth.currentUser?.id;
    await client.from('messages').update({
      'deleted_at': DateTime.now().toUtc().toIso8601String(),
      'deleted_by': uid,
    }).eq('id', messageId);
  }

  RealtimeChannel? subscribeToCommunityMessages(
    String communityId,
    void Function() onChange,
  ) {
    final client = _client;
    if (client == null) return null;
    final channel = client
        .channel('community-messages-$communityId')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'messages',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'community_id',
            value: communityId,
          ),
          callback: (_) => onChange(),
        )
        .subscribe();
    return channel;
  }

  // ---------------------------------------------------------------------------
  // Invitations, Connections & Notifications
  // ---------------------------------------------------------------------------

  Future<List<Invitation>> fetchInvitations() async {
    final client = _requireClient();
    final uid = client.auth.currentUser?.id;
    if (uid == null) return const [];

    final rows = await client
        .from('invitations')
        .select('*, communities(name)')
        .or('inviter_id.eq.$uid,invitee_id.eq.$uid')
        .order('created_at', ascending: false);

    if (rows.isEmpty) return const [];
    final otherIds = rows
        .map((row) => row['invitee_id'] == uid
            ? row['inviter_id']?.toString() ?? ''
            : row['invitee_id']?.toString() ?? '')
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList();

    final byId = <String, Map<String, dynamic>>{};
    if (otherIds.isNotEmpty) {
      final profiles = await client
          .from('profiles')
          .select('user_id, display_name')
          .inFilter('user_id', otherIds);
      for (final p in profiles) {
        final pid = p['user_id']?.toString();
        if (pid != null) byId[pid] = p;
      }
    }

    return rows.map((row) {
      final isIncoming = row['invitee_id'] == uid;
      final otherId = (isIncoming ? row['inviter_id'] : row['invitee_id'])?.toString() ?? '';
      final otherProfile = byId[otherId];
      final merged = Map<String, dynamic>.from(row)
        ..['other_display_name'] =
            (otherProfile?['display_name'] ?? 'Member') as String;
      return Invitation.fromJson(merged);
    }).toList();
  }

  Future<void> sendInvitation({
    required String inviteeId,
    required String type,
    String? communityId,
    String? roomId,
    String message = '',
  }) async {
    final client = _requireClient();
    await client.rpc(
      'send_invitation',
      params: {
        'p_invitee_id': inviteeId,
        'p_type': type,
        'p_community_id': communityId,
        'p_room_id': roomId,
        'p_message': message.trim().isEmpty ? null : message.trim(),
      },
    );
  }

  Future<void> respondInvitation(String invitationId, String decision) async {
    final client = _requireClient();
    await client.rpc(
      'respond_invitation',
      params: {
        'p_invitation_id': invitationId,
        'p_decision': decision,
      },
    );
  }

  Future<List<ConnectionItem>> fetchConnections() async {
    final client = _requireClient();
    final uid = client.auth.currentUser?.id;
    if (uid == null) return const [];

    final rows = await client
        .from('connections')
        .select('user_a, user_b, created_at')
        .or('user_a.eq.$uid,user_b.eq.$uid')
        .order('created_at', ascending: false);

    if (rows.isEmpty) return const [];
    final otherIds = rows
        .map((r) => r['user_a'] == uid ? r['user_b'] as String : r['user_a'] as String)
        .toList();

    final profiles = await client
        .from('profiles')
        .select('user_id, display_name, username, avatar_url')
        .inFilter('user_id', otherIds);

    final byId = {for (final p in profiles) p['user_id'] as String: p};
    return rows.map((r) {
      final otherId =
          r['user_a'] == uid ? r['user_b'] as String : r['user_a'] as String;
      final profile = byId[otherId];
      return ConnectionItem(
        userId: otherId,
        displayName: (profile?['display_name'] ?? 'Connection') as String,
        username: profile?['username'] as String?,
        avatarUrl: profile?['avatar_url'] as String?,
        connectedAt: DateTime.tryParse(r['created_at']?.toString() ?? ''),
      );
    }).toList();
  }

  Future<List<AppNotification>> fetchNotifications() async {
    final client = _requireClient();
    final uid = client.auth.currentUser?.id;
    if (uid == null) return const [];
    final rows = await client
        .from('notifications')
        .select('*')
        .eq('user_id', uid)
        .order('created_at', ascending: false)
        .limit(50);
    return rows.map(AppNotification.fromJson).toList();
  }

  Future<void> markNotificationRead(String notificationId) async {
    final client = _requireClient();
    await client
        .from('notifications')
        .update({'read_at': DateTime.now().toUtc().toIso8601String()})
        .eq('id', notificationId);
  }

  // ---------------------------------------------------------------------------
  // Safety: Report & Block
  // ---------------------------------------------------------------------------

  Future<String?> submitReport({
    required String targetType,
    required String targetId,
    required String reason,
    String details = '',
  }) async {
    final client = _requireClient();
    final result = await client.rpc(
      'submit_report',
      params: {
        'p_target_type': targetType,
        'p_target_id': targetId,
        'p_reason': reason,
        'p_details': details.trim().isEmpty ? null : details.trim(),
      },
    );
    if (result is Map<String, dynamic>) {
      return result['id']?.toString();
    }
    return result?.toString();
  }

  Future<List<BlockedUser>> fetchBlockedUsers() async {
    final client = _requireClient();
    final uid = client.auth.currentUser?.id;
    if (uid == null) return const [];
    final rows = await client
        .from('blocks')
        .select('blocked_id, reason, created_at')
        .eq('blocker_id', uid)
        .order('created_at', ascending: false);
    return rows.map(BlockedUser.fromJson).toList();
  }

  Future<void> blockUser(String blockedId, {String? reason}) async {
    final client = _requireClient();
    final uid = client.auth.currentUser?.id;
    if (uid == null) return;
    await client.from('blocks').upsert({
      'blocker_id': uid,
      'blocked_id': blockedId,
      if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
    });
  }

  Future<void> unblockUser(String blockedId) async {
    final client = _requireClient();
    final uid = client.auth.currentUser?.id;
    if (uid == null) return;
    await client
        .from('blocks')
        .delete()
        .eq('blocker_id', uid)
        .eq('blocked_id', blockedId);
  }

  // ---------------------------------------------------------------------------
  // Privacy Settings & Account Management
  // ---------------------------------------------------------------------------

  Future<PrivacySettings> fetchPrivacySettings() async {
    final client = _requireClient();
    final uid = client.auth.currentUser?.id;
    if (uid == null) {
      throw const HearthApiException(
        statusCode: 401,
        code: 'UNAUTHORIZED',
        message: 'Sign in to view privacy settings.',
      );
    }
    final row = await client
        .from('user_privacy_settings')
        .select('*')
        .eq('user_id', uid)
        .maybeSingle();
    if (row == null) return PrivacySettings(userId: uid);
    return PrivacySettings.fromJson(row);
  }

  Future<PrivacySettings> savePrivacySettings(PrivacySettings settings) async {
    final client = _requireClient();
    final row = await client
        .from('user_privacy_settings')
        .upsert(settings.toJson())
        .select('*')
        .single();
    return PrivacySettings.fromJson(row);
  }

  Future<Map<String, dynamic>> exportMyData() async {
    final client = _requireClient();
    final result = await client.rpc('export_my_data');
    if (result is Map<String, dynamic>) return result;
    return {'data': result};
  }

  Future<void> deleteMyAccount(String confirmationPhrase) async {
    await apiClient.postJson('/account-delete', {
      'confirmation': confirmationPhrase,
    });
    await _client?.auth.signOut();
  }
}
