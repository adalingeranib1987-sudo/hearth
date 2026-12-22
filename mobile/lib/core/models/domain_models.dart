// Domain models matching `docs/03-DATABASE-SCHEMA.md` and `docs/04-API-SPECIFICATION.md`.

enum AccountStatus {
  active,
  suspended,
  deleted;

  static AccountStatus fromString(String? value) {
    return switch (value) {
      'suspended' => AccountStatus.suspended,
      'deleted' => AccountStatus.deleted,
      _ => AccountStatus.active,
    };
  }
}

enum PlatformRole {
  user,
  platformModerator,
  platformAdmin;

  static PlatformRole fromString(String? value) {
    return switch (value) {
      'platform_moderator' => PlatformRole.platformModerator,
      'platform_admin' => PlatformRole.platformAdmin,
      _ => PlatformRole.user,
    };
  }

  bool get isModerator =>
      this == PlatformRole.platformModerator ||
      this == PlatformRole.platformAdmin;
}

class UserProfile {
  const UserProfile({
    required this.id,
    required this.displayName,
    this.username,
    this.bio = '',
    this.avatarUrl,
    this.languages = const [],
    this.timezone = 'UTC',
    this.themePreference = 'system',
    this.onboardingCompleted = false,
    this.guidelinesAcceptedVersion,
    this.guidelinesAcceptedAt,
    this.accountStatus = AccountStatus.active,
    this.suspendedUntil,
    this.platformRole = PlatformRole.user,
  });

  final String id;
  final String displayName;
  final String? username;
  final String bio;
  final String? avatarUrl;
  final List<String> languages;
  final String timezone;
  final String themePreference;
  final bool onboardingCompleted;
  final String? guidelinesAcceptedVersion;
  final DateTime? guidelinesAcceptedAt;
  final AccountStatus accountStatus;
  final DateTime? suspendedUntil;
  final PlatformRole platformRole;

  bool get isCurrentlySuspended {
    if (accountStatus != AccountStatus.suspended) return false;
    if (suspendedUntil == null) return true;
    return suspendedUntil!.isAfter(DateTime.now().toUtc());
  }

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    final userObj = json['users'] is Map<String, dynamic>
        ? json['users'] as Map<String, dynamic>
        : null;
    final rawLanguages = json['languages'];
    return UserProfile(
      id: (json['id'] ?? json['user_id'] ?? '') as String,
      displayName: (json['display_name'] ?? 'Member') as String,
      username: json['username'] as String?,
      bio: (json['bio'] ?? '') as String,
      avatarUrl: json['avatar_url'] as String?,
      languages: rawLanguages is List
          ? rawLanguages.map((e) => e.toString()).toList()
          : const [],
      timezone: (json['timezone'] ?? 'UTC') as String,
      themePreference: (json['theme_preference'] ?? 'system') as String,
      onboardingCompleted: (json['onboarding_completed'] ?? false) as bool,
      guidelinesAcceptedVersion: json['guidelines_accepted_version'] as String?,
      guidelinesAcceptedAt:
          _parseDateTime(json['guidelines_accepted_at'] as String?),
      accountStatus: AccountStatus.fromString(
        (json['account_status'] ?? userObj?['account_status']) as String?,
      ),
      suspendedUntil: _parseDateTime(
        (json['suspended_until'] ?? userObj?['suspended_until']) as String?,
      ),
      platformRole: PlatformRole.fromString(
        (json['platform_role'] ?? userObj?['platform_role']) as String?,
      ),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'user_id': id,
      'display_name': displayName,
      'username': username,
      'bio': bio,
      'avatar_url': avatarUrl,
      'languages': languages,
      'timezone': timezone,
      'theme_preference': themePreference,
      'onboarding_completed': onboardingCompleted,
      'guidelines_accepted_version': guidelinesAcceptedVersion,
      'guidelines_accepted_at': guidelinesAcceptedAt?.toUtc().toIso8601String(),
    };
  }

  UserProfile copyWith({
    String? displayName,
    String? username,
    String? bio,
    String? avatarUrl,
    List<String>? languages,
    String? timezone,
    String? themePreference,
    bool? onboardingCompleted,
    String? guidelinesAcceptedVersion,
    DateTime? guidelinesAcceptedAt,
  }) {
    return UserProfile(
      id: id,
      displayName: displayName ?? this.displayName,
      username: username ?? this.username,
      bio: bio ?? this.bio,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      languages: languages ?? this.languages,
      timezone: timezone ?? this.timezone,
      themePreference: themePreference ?? this.themePreference,
      onboardingCompleted: onboardingCompleted ?? this.onboardingCompleted,
      guidelinesAcceptedVersion:
          guidelinesAcceptedVersion ?? this.guidelinesAcceptedVersion,
      guidelinesAcceptedAt: guidelinesAcceptedAt ?? this.guidelinesAcceptedAt,
      accountStatus: accountStatus,
      suspendedUntil: suspendedUntil,
      platformRole: platformRole,
    );
  }
}

class PrivacySettings {
  const PrivacySettings({
    required this.userId,
    this.discoverability = 'members',
    this.invitationPolicy = 'anyone_in_shared_community',
    this.showOnlineStatus = true,
    this.defaultMicOn = false,
    this.defaultCameraOn = false,
    this.notifyRoomLive = true,
    this.notifyInvitations = true,
    this.notifyJoinApproved = true,
    this.notifyMessages = true,
    this.notifyModeration = true,
  });

  final String userId;
  final String discoverability; // community_members_only | members | hidden
  final String invitationPolicy; // anyone_in_shared_community | mutual_connections | nobody
  final bool showOnlineStatus;
  final bool defaultMicOn;
  final bool defaultCameraOn;
  final bool notifyRoomLive;
  final bool notifyInvitations;
  final bool notifyJoinApproved;
  final bool notifyMessages;
  final bool notifyModeration;

  factory PrivacySettings.fromJson(Map<String, dynamic> json) {
    return PrivacySettings(
      userId: (json['user_id'] ?? '') as String,
      discoverability: (json['discoverability'] ?? 'members') as String,
      invitationPolicy:
          (json['invitation_policy'] ?? 'anyone_in_shared_community') as String,
      showOnlineStatus: (json['show_online_status'] ?? true) as bool,
      // Safety default: pre-join lobby ALWAYS defaults mic & camera OFF unless user explicitly changes.
      defaultMicOn: (json['default_mic_on'] ?? false) as bool,
      defaultCameraOn: (json['default_camera_on'] ?? false) as bool,
      notifyRoomLive: (json['notify_room_live'] ?? true) as bool,
      notifyInvitations:
          (json['notify_invites'] ?? json['notify_invitations'] ?? true) as bool,
      notifyJoinApproved: (json['notify_join_approved'] ?? true) as bool,
      notifyMessages:
          (json['notify_new_messages'] ?? json['notify_messages'] ?? true) as bool,
      notifyModeration: (json['notify_moderation'] ?? true) as bool,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'user_id': userId,
      'discoverability': discoverability,
      'invitation_policy': invitationPolicy,
      'show_online_status': showOnlineStatus,
      'default_mic_on': defaultMicOn,
      'default_camera_on': defaultCameraOn,
      'notify_room_live': notifyRoomLive,
      'notify_invites': notifyInvitations,
      'notify_join_approved': notifyJoinApproved,
      'notify_new_messages': notifyMessages,
      'notify_moderation': notifyModeration,
    };
  }

  PrivacySettings copyWith({
    String? discoverability,
    String? invitationPolicy,
    bool? showOnlineStatus,
    bool? defaultMicOn,
    bool? defaultCameraOn,
    bool? notifyRoomLive,
    bool? notifyInvitations,
    bool? notifyJoinApproved,
    bool? notifyMessages,
    bool? notifyModeration,
  }) {
    return PrivacySettings(
      userId: userId,
      discoverability: discoverability ?? this.discoverability,
      invitationPolicy: invitationPolicy ?? this.invitationPolicy,
      showOnlineStatus: showOnlineStatus ?? this.showOnlineStatus,
      defaultMicOn: defaultMicOn ?? this.defaultMicOn,
      defaultCameraOn: defaultCameraOn ?? this.defaultCameraOn,
      notifyRoomLive: notifyRoomLive ?? this.notifyRoomLive,
      notifyInvitations: notifyInvitations ?? this.notifyInvitations,
      notifyJoinApproved: notifyJoinApproved ?? this.notifyJoinApproved,
      notifyMessages: notifyMessages ?? this.notifyMessages,
      notifyModeration: notifyModeration ?? this.notifyModeration,
    );
  }
}

class Topic {
  const Topic({
    required this.id,
    required this.slug,
    required this.name,
    this.category = 'General',
    this.description = '',
  });

  final String id;
  final String slug;
  final String name;
  final String category;
  final String description;

  factory Topic.fromJson(Map<String, dynamic> json) {
    return Topic(
      id: (json['id'] ?? '') as String,
      slug: (json['slug'] ?? '') as String,
      name: (json['name'] ?? '') as String,
      category: (json['category'] ?? 'General') as String,
      description: (json['description'] ?? '') as String,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'slug': slug,
      'name': name,
      'category': category,
      'description': description,
    };
  }
}

class Community {
  const Community({
    required this.id,
    required this.slug,
    required this.name,
    required this.description,
    this.coverUrl,
    this.primaryLanguage = 'en',
    this.visibility = 'public',
    this.guidelinesText = '',
    this.guidelinesVersion = '1.0',
    this.maxRoomSize = 12,
    this.createdBy,
    this.memberCount = 0,
    this.liveRoomCount = 0,
    this.topics = const [],
    this.membershipRole,
    this.membershipStatus,
    this.createdAt,
  });

  final String id;
  final String slug;
  final String name;
  final String description;
  final String? coverUrl;
  final String primaryLanguage;
  final String visibility; // public | request_to_join | invite_only
  final String guidelinesText;
  final String guidelinesVersion;
  final int maxRoomSize;
  final String? createdBy;
  final int memberCount;
  final int liveRoomCount;
  final List<String> topics;
  final String? membershipRole; // owner | moderator | member
  final String? membershipStatus; // active | pending | banned | left
  final DateTime? createdAt;

  bool get isMember => membershipStatus == 'active';
  bool get isPending => membershipStatus == 'pending';
  bool get isModerator =>
      isMember && (membershipRole == 'owner' || membershipRole == 'moderator');

  factory Community.fromJson(Map<String, dynamic> json) {
    final rawTopics = json['topics'] ?? json['topic_names'];
    final topicList = <String>[];
    if (rawTopics is List) {
      for (final item in rawTopics) {
        if (item is String) {
          topicList.add(item);
        } else if (item is Map<String, dynamic> && item['name'] != null) {
          topicList.add(item['name'].toString());
        }
      }
    }
    return Community(
      id: (json['id'] ?? json['community_id'] ?? '') as String,
      slug: (json['slug'] ?? '') as String,
      name: (json['name'] ?? '') as String,
      description: (json['description'] ?? '') as String,
      coverUrl: json['cover_url'] as String?,
      primaryLanguage: (json['primary_language'] ?? 'en') as String,
      visibility: (json['visibility'] ?? 'public') as String,
      guidelinesText: (json['guidelines_text'] ?? '') as String,
      guidelinesVersion: (json['guidelines_version'] ?? '1.0').toString(),
      maxRoomSize: _parseInt(json['max_room_size'], fallback: 12),
      createdBy: json['created_by'] as String?,
      memberCount: _parseInt(json['member_count']),
      liveRoomCount: _parseInt(json['live_room_count']),
      topics: topicList,
      membershipRole: json['membership_role'] as String?,
      membershipStatus: json['membership_status'] as String?,
      createdAt: _parseDateTime(json['created_at'] as String?),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'slug': slug,
      'name': name,
      'description': description,
      'cover_url': coverUrl,
      'primary_language': primaryLanguage,
      'visibility': visibility,
      'guidelines_text': guidelinesText,
      'guidelines_version': guidelinesVersion,
      'max_room_size': maxRoomSize,
      'created_by': createdBy,
      'member_count': memberCount,
      'live_room_count': liveRoomCount,
      'topics': topics,
      'membership_role': membershipRole,
      'membership_status': membershipStatus,
      'created_at': createdAt?.toUtc().toIso8601String(),
    };
  }
}

class CommunityMember {
  const CommunityMember({
    required this.userId,
    required this.displayName,
    this.username,
    this.avatarUrl,
    this.role = 'member',
    this.status = 'active',
    this.joinedAt,
  });

  final String userId;
  final String displayName;
  final String? username;
  final String? avatarUrl;
  final String role;
  final String status;
  final DateTime? joinedAt;

  bool get isModOrOwner => role == 'owner' || role == 'moderator';

  factory CommunityMember.fromJson(Map<String, dynamic> json) {
    final profile = json['profiles'] is Map<String, dynamic>
        ? json['profiles'] as Map<String, dynamic>
        : null;
    return CommunityMember(
      userId: (json['user_id'] ?? '') as String,
      displayName: (profile?['display_name'] ??
              json['display_name'] ??
              'Community Member')
          as String,
      username: (profile?['username'] ?? json['username']) as String?,
      avatarUrl: (profile?['avatar_url'] ?? json['avatar_url']) as String?,
      role: (json['role'] ?? 'member') as String,
      status: (json['status'] ?? 'active') as String,
      joinedAt: _parseDateTime(json['joined_at'] as String?),
    );
  }
}

class Room {
  const Room({
    required this.id,
    required this.communityId,
    required this.title,
    this.hostId,
    this.description = '',
    this.livekitRoomName = '',
    this.status = 'scheduled',
    this.isLocked = false,
    this.maxParticipants = 12,
    this.scheduledFor,
    this.startedAt,
    this.endedAt,
    this.participantCount = 0,
  });

  final String id;
  final String communityId;
  final String? hostId;
  final String title;
  final String description;
  final String livekitRoomName;
  final String status; // scheduled | live | ended | locked
  final bool isLocked;
  final int maxParticipants;
  final DateTime? scheduledFor;
  final DateTime? startedAt;
  final DateTime? endedAt;
  final int participantCount;

  bool get isLive => status == 'live';
  bool get isEnded => status == 'ended';

  factory Room.fromJson(Map<String, dynamic> json) {
    return Room(
      id: (json['id'] ?? '') as String,
      communityId: (json['community_id'] ?? '') as String,
      hostId: json['host_id'] as String?,
      title: (json['title'] ?? 'Community Room') as String,
      description: (json['description'] ?? '') as String,
      livekitRoomName: (json['livekit_room_name'] ?? '') as String,
      status: (json['status'] ?? 'scheduled') as String,
      isLocked: (json['is_locked'] ?? false) as bool,
      maxParticipants: _parseInt(json['max_participants'], fallback: 12),
      scheduledFor: _parseDateTime(json['scheduled_for'] as String?),
      startedAt: _parseDateTime(json['started_at'] as String?),
      endedAt: _parseDateTime(json['ended_at'] as String?),
      participantCount: _parseInt(json['participant_count']),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'community_id': communityId,
      'host_id': hostId,
      'title': title,
      'description': description,
      'livekit_room_name': livekitRoomName,
      'status': status,
      'is_locked': isLocked,
      'max_participants': maxParticipants,
      'scheduled_for': scheduledFor?.toUtc().toIso8601String(),
      'started_at': startedAt?.toUtc().toIso8601String(),
      'ended_at': endedAt?.toUtc().toIso8601String(),
      'participant_count': participantCount,
    };
  }
}

class LiveKitTokenGrant {
  const LiveKitTokenGrant({
    required this.url,
    required this.token,
    required this.roomName,
    required this.participantIdentity,
    required this.role,
    required this.canPublish,
    this.expiresAt,
    this.blockedParticipantWarnings = const [],
  });

  final String url;
  final String token;
  final String roomName;
  final String participantIdentity;
  final String role;
  final bool canPublish;
  final DateTime? expiresAt;
  final List<String> blockedParticipantWarnings;

  bool get isModerator =>
      role == 'host' || role == 'moderator' || role == 'owner';

  factory LiveKitTokenGrant.fromJson(Map<String, dynamic> json) {
    final warnings = json['blockedParticipantWarnings'];
    return LiveKitTokenGrant(
      url: (json['url'] ?? '') as String,
      token: (json['token'] ?? '') as String,
      roomName: (json['roomName'] ?? '') as String,
      participantIdentity: (json['participantIdentity'] ?? '') as String,
      role: (json['role'] ?? 'speaker') as String,
      canPublish: (json['canPublish'] ?? true) as bool,
      expiresAt: _parseDateTime(json['expiresAt'] as String?),
      blockedParticipantWarnings: warnings is List
          ? warnings.map((e) {
              if (e is Map) {
                final msg = e['message'];
                if (msg is String && msg.isNotEmpty) return msg;
                return 'A member you have a privacy block with is currently in this room.';
              }
              return e.toString();
            }).toList()
          : const [],
    );
  }
}

class LiveRoomMatch {
  const LiveRoomMatch({
    required this.roomId,
    required this.roomTitle,
    required this.roomDescription,
    required this.communityId,
    required this.communitySlug,
    required this.communityName,
    required this.communityVisibility,
    required this.primaryLanguage,
    required this.maxParticipants,
    required this.activeParticipants,
    required this.isMember,
    required this.matchedTopics,
    required this.matchScore,
    this.coverUrl,
    this.hostId,
    this.startedAt,
  });

  final String roomId;
  final String roomTitle;
  final String roomDescription;
  final String communityId;
  final String communitySlug;
  final String communityName;
  final String communityVisibility;
  final String primaryLanguage;
  final String? coverUrl;
  final String? hostId;
  final int maxParticipants;
  final int activeParticipants;
  final bool isMember;
  final List<String> matchedTopics;
  final int matchScore;
  final DateTime? startedAt;

  factory LiveRoomMatch.fromJson(Map<String, dynamic> json) {
    final topicsRaw = json['matched_topics'];
    return LiveRoomMatch(
      roomId: (json['room_id'] ?? '') as String,
      roomTitle: (json['room_title'] ?? 'Live Room') as String,
      roomDescription: (json['room_description'] ?? '') as String,
      communityId: (json['community_id'] ?? '') as String,
      communitySlug: (json['community_slug'] ?? '') as String,
      communityName: (json['community_name'] ?? 'Community') as String,
      communityVisibility: (json['community_visibility'] ?? 'public') as String,
      primaryLanguage: (json['primary_language'] ?? 'en') as String,
      coverUrl: json['cover_url'] as String?,
      hostId: json['host_id'] as String?,
      maxParticipants: (json['max_participants'] as num?)?.toInt() ?? 12,
      activeParticipants: (json['active_participants'] as num?)?.toInt() ?? 0,
      isMember: (json['is_member'] ?? false) as bool,
      matchedTopics: topicsRaw is List
          ? topicsRaw.map((e) => e.toString()).toList()
          : const [],
      matchScore: (json['match_score'] as num?)?.toInt() ?? 0,
      startedAt: _parseDateTime(json['started_at'] as String?),
    );
  }
}

class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.communityId,
    required this.authorId,
    required this.body,
    this.roomId,
    this.replyToId,
    this.authorName = 'Member',
    this.authorAvatarUrl,
    this.deletedAt,
    this.createdAt,
  });

  final String id;
  final String communityId;
  final String? roomId;
  final String authorId;
  final String? replyToId;
  final String body;
  final String authorName;
  final String? authorAvatarUrl;
  final DateTime? deletedAt;
  final DateTime? createdAt;

  bool get isDeleted => deletedAt != null;

  factory ChatMessage.fromJson(Map<String, dynamic> json) {
    final profile = json['profiles'] is Map<String, dynamic>
        ? json['profiles'] as Map<String, dynamic>
        : null;
    return ChatMessage(
      id: (json['id'] ?? '') as String,
      communityId: (json['community_id'] ?? '') as String,
      roomId: json['room_id'] as String?,
      authorId: (json['author_id'] ?? '') as String,
      replyToId: json['reply_to_id'] as String?,
      body: (json['body'] ?? '') as String,
      authorName:
          (profile?['display_name'] ?? json['author_name'] ?? 'Member')
              as String,
      authorAvatarUrl:
          (profile?['avatar_url'] ?? json['author_avatar_url']) as String?,
      deletedAt: _parseDateTime(json['deleted_at'] as String?),
      createdAt: _parseDateTime(json['created_at'] as String?),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'community_id': communityId,
      'room_id': roomId,
      'author_id': authorId,
      'reply_to_id': replyToId,
      'body': body,
      'author_name': authorName,
      'author_avatar_url': authorAvatarUrl,
      'deleted_at': deletedAt?.toUtc().toIso8601String(),
      'created_at': createdAt?.toUtc().toIso8601String(),
    };
  }
}

class Invitation {
  const Invitation({
    required this.id,
    required this.inviterId,
    required this.inviteeId,
    required this.type,
    this.communityId,
    this.roomId,
    this.message = '',
    this.status = 'pending',
    this.otherDisplayName = 'Member',
    this.communityName,
    this.createdAt,
    this.expiresAt,
  });

  final String id;
  final String inviterId;
  final String inviteeId;
  final String type; // connection | community | room
  final String? communityId;
  final String? roomId;
  final String message;
  final String status; // pending | accepted | declined | revoked | expired
  final String otherDisplayName;
  final String? communityName;
  final DateTime? createdAt;
  final DateTime? expiresAt;

  bool get isPending => status == 'pending';

  factory Invitation.fromJson(Map<String, dynamic> json) {
    final inviter = json['inviter'] is Map<String, dynamic>
        ? json['inviter'] as Map<String, dynamic>
        : null;
    final invitee = json['invitee'] is Map<String, dynamic>
        ? json['invitee'] as Map<String, dynamic>
        : null;
    final community = json['communities'] is Map<String, dynamic>
        ? json['communities'] as Map<String, dynamic>
        : null;
    return Invitation(
      id: (json['id'] ?? '') as String,
      inviterId: (json['inviter_id'] ?? '') as String,
      inviteeId: (json['invitee_id'] ?? '') as String,
      type: (json['type'] ?? 'connection') as String,
      communityId: json['community_id'] as String?,
      roomId: json['room_id'] as String?,
      message: (json['message'] ?? '') as String,
      status: (json['status'] ?? 'pending') as String,
      otherDisplayName: (json['other_display_name'] ??
              inviter?['display_name'] ??
              invitee?['display_name'] ??
              'Member')
          as String,
      communityName:
          (json['community_name'] ?? community?['name']) as String?,
      createdAt: _parseDateTime(json['created_at'] as String?),
      expiresAt: _parseDateTime(json['expires_at'] as String?),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'inviter_id': inviterId,
      'invitee_id': inviteeId,
      'type': type,
      'community_id': communityId,
      'room_id': roomId,
      'message': message,
      'status': status,
      'other_display_name': otherDisplayName,
      'community_name': communityName,
      'created_at': createdAt?.toUtc().toIso8601String(),
      'expires_at': expiresAt?.toUtc().toIso8601String(),
    };
  }
}

class ConnectionItem {
  const ConnectionItem({
    required this.userId,
    required this.displayName,
    this.username,
    this.avatarUrl,
    this.connectedAt,
  });

  final String userId;
  final String displayName;
  final String? username;
  final String? avatarUrl;
  final DateTime? connectedAt;

  factory ConnectionItem.fromJson(Map<String, dynamic> json) {
    return ConnectionItem(
      userId: (json['user_id'] ?? '') as String,
      displayName: (json['display_name'] ?? 'Connection') as String,
      username: json['username'] as String?,
      avatarUrl: json['avatar_url'] as String?,
      connectedAt: _parseDateTime(json['created_at'] as String?),
    );
  }
}

class AppNotification {
  const AppNotification({
    required this.id,
    required this.type,
    required this.title,
    required this.body,
    this.data = const {},
    this.readAt,
    this.createdAt,
  });

  final String id;
  final String type;
  final String title;
  final String body;
  final Map<String, dynamic> data;
  final DateTime? readAt;
  final DateTime? createdAt;

  bool get isRead => readAt != null;

  factory AppNotification.fromJson(Map<String, dynamic> json) {
    final rawData = json['data'];
    return AppNotification(
      id: (json['id'] ?? '') as String,
      type: (json['type'] ?? 'general') as String,
      title: (json['title'] ?? '') as String,
      body: (json['body'] ?? '') as String,
      data: rawData is Map<String, dynamic> ? rawData : const {},
      readAt: _parseDateTime(json['read_at'] as String?),
      createdAt: _parseDateTime(json['created_at'] as String?),
    );
  }
}

class BlockedUser {
  const BlockedUser({
    required this.blockedId,
    required this.displayName,
    this.reason,
    this.createdAt,
  });

  final String blockedId;
  final String displayName;
  final String? reason;
  final DateTime? createdAt;

  factory BlockedUser.fromJson(Map<String, dynamic> json) {
    final profile = json['profiles'] is Map<String, dynamic>
        ? json['profiles'] as Map<String, dynamic>
        : null;
    return BlockedUser(
      blockedId: (json['blocked_id'] ?? '') as String,
      displayName:
          (profile?['display_name'] ?? json['display_name'] ?? 'Blocked user')
              as String,
      reason: json['reason'] as String?,
      createdAt: _parseDateTime(json['created_at'] as String?),
    );
  }
}

class GuidelinesDocument {
  const GuidelinesDocument({
    required this.version,
    required this.title,
    required this.bodyMarkdown,
    this.publishedAt,
  });

  final String version;
  final String title;
  final String bodyMarkdown;
  final DateTime? publishedAt;

  factory GuidelinesDocument.fromJson(Map<String, dynamic> json) {
    return GuidelinesDocument(
      version: (json['version'] ?? '1.0.0').toString(),
      title: (json['title'] ?? 'Hearth Community Guidelines') as String,
      bodyMarkdown: (json['body_markdown'] ?? '') as String,
      publishedAt: _parseDateTime(json['published_at'] as String?),
    );
  }
}

DateTime? _parseDateTime(String? raw) {
  if (raw == null || raw.isEmpty) return null;
  return DateTime.tryParse(raw);
}

int _parseInt(dynamic value, {int fallback = 0}) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value) ?? fallback;
  return fallback;
}
