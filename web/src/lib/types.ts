export type PlatformRole = "user" | "platform_moderator" | "platform_admin";
export type AccountStatus = "active" | "suspended" | "deleted";
export type ThemePreference = "light" | "dark" | "system";
export type Discoverability = "community_members_only" | "members" | "hidden";
export type InvitationPolicy =
  | "anyone_in_shared_community"
  | "mutual_connections"
  | "nobody";

export type CommunityVisibility = "public" | "request_to_join" | "invite_only";
export type MembershipRole = "owner" | "moderator" | "member";
export type MembershipStatus = "active" | "pending" | "banned" | "left";

export type RoomStatus = "scheduled" | "live" | "ended" | "locked";
export type RoomParticipantRole = "host" | "moderator" | "speaker" | "listener";
export type RoomParticipantStatus = "joined" | "left" | "removed";

export type InvitationType = "connection" | "community" | "room";
export type InvitationStatus =
  | "pending"
  | "accepted"
  | "declined"
  | "revoked"
  | "expired";

export type ReportTargetType = "user" | "community" | "room" | "message";
export type ReportStatus = "open" | "under_review" | "resolved" | "dismissed";

export type NotificationType =
  | "room_live"
  | "invite_received"
  | "invite_accepted"
  | "join_approved"
  | "moderation_notice"
  | "new_message";

export interface AppUser {
  id: string;
  platform_role: PlatformRole;
  account_status: AccountStatus;
  suspended_until: string | null;
  created_at: string;
  updated_at: string;
}

export interface UserProfile {
  user_id: string;
  display_name: string;
  username: string | null;
  bio: string;
  avatar_url: string | null;
  languages: string[];
  timezone: string;
  theme_preference: ThemePreference;
  onboarding_completed: boolean;
  guidelines_accepted_version: string | null;
  guidelines_accepted_at: string | null;
  created_at: string;
  updated_at: string;
}

export interface UserPrivacySettings {
  user_id: string;
  discoverability: Discoverability;
  invitation_policy: InvitationPolicy;
  show_online_status: boolean;
  default_mic_on: boolean;
  default_camera_on: boolean;
  notify_room_live: boolean;
  notify_invites: boolean;
  notify_join_approved: boolean;
  notify_new_messages: boolean;
  notify_moderation: boolean;
  updated_at: string;
}

export interface Topic {
  id: string;
  slug: string;
  name: string;
  category: string;
  description: string | null;
  icon: string | null;
  is_active: boolean;
}

export interface Community {
  id: string;
  slug: string;
  name: string;
  description: string;
  cover_url: string | null;
  primary_language: string;
  visibility: CommunityVisibility;
  guidelines_text: string | null;
  guidelines_version: string;
  max_room_size: number;
  created_by: string;
  is_archived: boolean;
  created_at: string;
  updated_at: string;
  // Computed / joined metadata
  member_count?: number;
  live_room_count?: number;
  topics?: Topic[];
  my_membership?: CommunityMembership | null;
}

export interface CommunityMembership {
  community_id: string;
  user_id: string;
  role: MembershipRole;
  status: MembershipStatus;
  guidelines_accepted_version: string | null;
  joined_at: string;
  updated_at: string;
  profile?: Pick<UserProfile, "user_id" | "display_name" | "username" | "avatar_url" | "languages">;
}

export interface Room {
  id: string;
  community_id: string;
  host_id: string;
  title: string;
  description: string | null;
  livekit_room_name: string;
  status: RoomStatus;
  is_locked: boolean;
  max_participants: number;
  scheduled_for: string | null;
  started_at: string | null;
  ended_at: string | null;
  created_at: string;
  updated_at: string;
  participant_count?: number;
  community?: Pick<Community, "id" | "slug" | "name" | "guidelines_text" | "guidelines_version">;
}

export interface Message {
  id: string;
  community_id: string;
  room_id: string | null;
  author_id: string;
  reply_to_id: string | null;
  body: string;
  deleted_at: string | null;
  deleted_by: string | null;
  created_at: string;
  updated_at: string;
  author?: Pick<UserProfile, "user_id" | "display_name" | "username" | "avatar_url">;
}

export interface Invitation {
  id: string;
  inviter_id: string;
  invitee_id: string;
  type: InvitationType;
  community_id: string | null;
  room_id: string | null;
  message: string | null;
  status: InvitationStatus;
  expires_at: string;
  created_at: string;
  updated_at: string;
  inviter?: Pick<UserProfile, "user_id" | "display_name" | "username" | "avatar_url">;
  invitee?: Pick<UserProfile, "user_id" | "display_name" | "username" | "avatar_url">;
  community?: Pick<Community, "id" | "slug" | "name">;
  room?: Pick<Room, "id" | "title">;
}

export interface Connection {
  user_a: string;
  user_b: string;
  created_at: string;
  peer?: Pick<UserProfile, "user_id" | "display_name" | "username" | "avatar_url" | "bio">;
}

export interface Report {
  id: string;
  reporter_id: string;
  target_type: ReportTargetType;
  target_id: string;
  reason: string;
  details: string | null;
  status: ReportStatus;
  assigned_moderator_id: string | null;
  resolution_note: string | null;
  created_at: string;
  updated_at: string;
  reporter?: Pick<UserProfile, "user_id" | "display_name" | "username">;
}

export interface UserBlock {
  blocker_id: string;
  blocked_id: string;
  reason: string | null;
  created_at: string;
  blocked_profile?: Pick<UserProfile, "user_id" | "display_name" | "username">;
}

export interface ModerationAction {
  id: string;
  actor_id: string;
  action_type: string;
  target_user_id: string | null;
  target_community_id: string | null;
  target_room_id: string | null;
  report_id: string | null;
  reason: string;
  metadata: Record<string, unknown> | null;
  expires_at: string | null;
  created_at: string;
  actor?: Pick<UserProfile, "user_id" | "display_name" | "username">;
}

export interface NotificationItem {
  id: string;
  user_id: string;
  type: NotificationType;
  title: string;
  body: string;
  data: Record<string, unknown> | null;
  read_at: string | null;
  created_at: string;
}

export interface GuidelinesDocument {
  id: string;
  version: string;
  title: string;
  body_markdown: string;
  published_at: string;
  is_current: boolean;
}

export interface LiveKitTokenResponse {
  url: string;
  token: string;
  roomName: string;
  participantIdentity: string;
  role: RoomParticipantRole;
  canPublish: boolean;
  expiresAt: string;
  blockedParticipantWarnings: Array<{
    participantId: string;
    message: string;
  }>;
}

export interface LiveRoomMatch {
  room_id: string;
  room_title: string;
  room_description: string;
  community_id: string;
  community_slug: string;
  community_name: string;
  community_visibility: CommunityVisibility;
  primary_language: string;
  cover_url: string | null;
  host_id: string | null;
  max_participants: number;
  active_participants: number;
  is_member: boolean;
  matched_topics: string[];
  match_score: number;
  started_at: string | null;
}

export interface HealthResponse {
  status: "ok";
  service: "hearth-web";
  timestamp: string;
  integrations: {
    supabaseConfigured: boolean;
    livekitConfigured: boolean;
    fcmConfigured: boolean;
  };
}
