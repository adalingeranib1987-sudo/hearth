-- ============================================================================
-- Hearth Migration 0002: Core Relational Schema (20 tables)
-- Strict UUID PKs, timestamptz UTC columns, intentional FK ON DELETE rules,
-- CHECK constraints, and canonical uniqueness constraints.
-- ============================================================================

-- 1. users — Application mirror of auth.users (role & account lifecycle)
CREATE TABLE public.users (
  id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  platform_role public.platform_role NOT NULL DEFAULT 'user',
  account_status public.account_status NOT NULL DEFAULT 'active',
  suspended_until timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT users_suspended_until_check CHECK (
    account_status = 'suspended' OR suspended_until IS NULL
  )
);

-- 2. guidelines_documents — Versioned platform community guidelines
CREATE TABLE public.guidelines_documents (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  version text NOT NULL UNIQUE CHECK (char_length(version) BETWEEN 1 AND 32),
  title text NOT NULL CHECK (char_length(title) BETWEEN 1 AND 160),
  body_markdown text NOT NULL CHECK (char_length(body_markdown) >= 10),
  published_at timestamptz NOT NULL DEFAULT now(),
  is_current boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

-- Only one guidelines document may be marked current at a time
CREATE UNIQUE INDEX idx_guidelines_documents_single_current
  ON public.guidelines_documents (is_current)
  WHERE is_current = true;

-- 3. profiles — Public-facing user profile
CREATE TABLE public.profiles (
  user_id uuid PRIMARY KEY REFERENCES public.users(id) ON DELETE CASCADE,
  display_name text NOT NULL DEFAULT 'Hearth Member'
    CHECK (char_length(btrim(display_name)) BETWEEN 1 AND 80),
  username citext UNIQUE
    CHECK (username IS NULL OR username::text ~ '^[a-zA-Z0-9][a-zA-Z0-9_.-]{2,31}$'),
  bio text NOT NULL DEFAULT ''
    CHECK (char_length(bio) <= 500),
  avatar_url text
    CHECK (avatar_url IS NULL OR char_length(avatar_url) <= 1024),
  languages text[] NOT NULL DEFAULT ARRAY['en']::text[]
    CHECK (cardinality(languages) <= 10),
  timezone text NOT NULL DEFAULT 'UTC'
    CHECK (char_length(timezone) BETWEEN 1 AND 64),
  theme_preference public.theme_preference NOT NULL DEFAULT 'system',
  onboarding_completed boolean NOT NULL DEFAULT false,
  guidelines_accepted_version text,
  guidelines_accepted_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT profiles_guidelines_pair_check CHECK (
    (guidelines_accepted_version IS NULL AND guidelines_accepted_at IS NULL)
    OR (guidelines_accepted_version IS NOT NULL AND guidelines_accepted_at IS NOT NULL)
  )
);

-- 4. user_privacy_settings — Granular privacy & default media preferences
CREATE TABLE public.user_privacy_settings (
  user_id uuid PRIMARY KEY REFERENCES public.users(id) ON DELETE CASCADE,
  discoverability public.discoverability_level NOT NULL DEFAULT 'community_members_only',
  invitation_policy public.invitation_policy NOT NULL DEFAULT 'anyone_in_shared_community',
  show_online_status boolean NOT NULL DEFAULT true,
  default_mic_on boolean NOT NULL DEFAULT false,
  default_camera_on boolean NOT NULL DEFAULT false,
  notify_room_live boolean NOT NULL DEFAULT true,
  notify_invites boolean NOT NULL DEFAULT true,
  notify_join_approved boolean NOT NULL DEFAULT true,
  notify_new_messages boolean NOT NULL DEFAULT true,
  notify_moderation boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

-- 5. topics — Curated interest taxonomy
CREATE TABLE public.topics (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  slug citext NOT NULL UNIQUE
    CHECK (slug::text ~ '^[a-z0-9][a-z0-9-]{1,63}$'),
  name text NOT NULL CHECK (char_length(btrim(name)) BETWEEN 1 AND 80),
  category text NOT NULL CHECK (char_length(btrim(category)) BETWEEN 1 AND 80),
  description text NOT NULL DEFAULT '' CHECK (char_length(description) <= 300),
  icon text CHECK (icon IS NULL OR char_length(icon) <= 64),
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

-- 6. user_interests — Join table (users <-> topics)
CREATE TABLE public.user_interests (
  user_id uuid NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  topic_id uuid NOT NULL REFERENCES public.topics(id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, topic_id)
);

-- 7. communities — Interest-based communities
CREATE TABLE public.communities (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  slug citext NOT NULL UNIQUE
    CHECK (slug::text ~ '^[a-z0-9][a-z0-9-]{2,63}$'),
  name text NOT NULL CHECK (char_length(btrim(name)) BETWEEN 2 AND 100),
  description text NOT NULL DEFAULT '' CHECK (char_length(description) <= 1000),
  cover_url text CHECK (cover_url IS NULL OR char_length(cover_url) <= 1024),
  primary_language text NOT NULL DEFAULT 'en'
    CHECK (char_length(btrim(primary_language)) BETWEEN 2 AND 16),
  visibility public.community_visibility NOT NULL DEFAULT 'public',
  guidelines_text text NOT NULL DEFAULT ''
    CHECK (char_length(guidelines_text) <= 4000),
  guidelines_version text NOT NULL DEFAULT '1.0.0'
    CHECK (char_length(btrim(guidelines_version)) BETWEEN 1 AND 32),
  max_room_size integer NOT NULL DEFAULT 12
    CHECK (max_room_size BETWEEN 2 AND 50),
  created_by uuid REFERENCES public.users(id) ON DELETE SET NULL,
  is_archived boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

-- 8. community_topics — Join table (communities <-> topics)
CREATE TABLE public.community_topics (
  community_id uuid NOT NULL REFERENCES public.communities(id) ON DELETE CASCADE,
  topic_id uuid NOT NULL REFERENCES public.topics(id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (community_id, topic_id)
);

-- 9. community_memberships — Membership lifecycle & role per community
CREATE TABLE public.community_memberships (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  community_id uuid NOT NULL REFERENCES public.communities(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  role public.community_role NOT NULL DEFAULT 'member',
  status public.membership_status NOT NULL DEFAULT 'pending',
  guidelines_accepted_version text,
  joined_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT community_memberships_unique_pair UNIQUE (community_id, user_id)
);

-- 10. rooms — Moderated group video rooms
CREATE TABLE public.rooms (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  community_id uuid NOT NULL REFERENCES public.communities(id) ON DELETE CASCADE,
  host_id uuid REFERENCES public.users(id) ON DELETE SET NULL,
  title text NOT NULL CHECK (char_length(btrim(title)) BETWEEN 2 AND 120),
  description text NOT NULL DEFAULT '' CHECK (char_length(description) <= 1000),
  livekit_room_name text NOT NULL UNIQUE
    CHECK (char_length(btrim(livekit_room_name)) BETWEEN 3 AND 128),
  status public.room_status NOT NULL DEFAULT 'scheduled',
  is_locked boolean NOT NULL DEFAULT false,
  max_participants integer NOT NULL DEFAULT 12
    CHECK (max_participants BETWEEN 2 AND 50),
  scheduled_for timestamptz,
  started_at timestamptz,
  ended_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT rooms_ended_after_started_check CHECK (
    ended_at IS NULL OR started_at IS NULL OR ended_at >= started_at
  )
);

-- 11. room_participants — Session & role tracking within a room
CREATE TABLE public.room_participants (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  room_id uuid NOT NULL REFERENCES public.rooms(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  role public.room_participant_role NOT NULL DEFAULT 'speaker',
  status text NOT NULL DEFAULT 'joined'
    CHECK (status IN ('joined', 'left', 'removed')),
  is_muted_by_mod boolean NOT NULL DEFAULT false,
  joined_at timestamptz NOT NULL DEFAULT now(),
  left_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT room_participants_unique_pair UNIQUE (room_id, user_id),
  CONSTRAINT room_participants_left_after_joined_check CHECK (
    left_at IS NULL OR left_at >= joined_at
  )
);

-- 12. messages — Community & room text discussions (soft-delete supported)
CREATE TABLE public.messages (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  community_id uuid NOT NULL REFERENCES public.communities(id) ON DELETE CASCADE,
  room_id uuid REFERENCES public.rooms(id) ON DELETE SET NULL,
  author_id uuid REFERENCES public.users(id) ON DELETE SET NULL,
  reply_to_id uuid REFERENCES public.messages(id) ON DELETE SET NULL,
  body text NOT NULL CHECK (char_length(btrim(body)) BETWEEN 1 AND 2000),
  deleted_at timestamptz,
  deleted_by uuid REFERENCES public.users(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

-- 13. invitations — Explicit consent-based invitations
CREATE TABLE public.invitations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  inviter_id uuid NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  invitee_id uuid NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  type public.invitation_type NOT NULL,
  community_id uuid REFERENCES public.communities(id) ON DELETE CASCADE,
  room_id uuid REFERENCES public.rooms(id) ON DELETE CASCADE,
  message text CHECK (message IS NULL OR char_length(message) <= 500),
  status public.invitation_status NOT NULL DEFAULT 'pending',
  expires_at timestamptz NOT NULL DEFAULT (now() + interval '7 days'),
  responded_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT invitations_no_self_check CHECK (inviter_id <> invitee_id),
  CONSTRAINT invitations_target_consistency_check CHECK (
    (type = 'connection' AND community_id IS NULL AND room_id IS NULL)
    OR (type = 'community' AND community_id IS NOT NULL AND room_id IS NULL)
    OR (type = 'room' AND room_id IS NOT NULL)
  )
);

-- 14. connections — Canonical symmetric connection pairs (user_a < user_b)
CREATE TABLE public.connections (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_a uuid NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  user_b uuid NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT connections_canonical_order_check CHECK (user_a < user_b),
  CONSTRAINT connections_unique_pair UNIQUE (user_a, user_b)
);

-- 15. reports — Abuse & safety reports
CREATE TABLE public.reports (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  reporter_id uuid REFERENCES public.users(id) ON DELETE SET NULL,
  target_type public.report_target_type NOT NULL,
  target_id uuid NOT NULL,
  reason text NOT NULL CHECK (char_length(btrim(reason)) BETWEEN 2 AND 120),
  details text CHECK (details IS NULL OR char_length(details) <= 2000),
  status public.report_status NOT NULL DEFAULT 'open',
  assigned_moderator_id uuid REFERENCES public.users(id) ON DELETE SET NULL,
  resolution_note text CHECK (resolution_note IS NULL OR char_length(resolution_note) <= 2000),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

-- 16. blocks — Directional user blocks (enforced bidirectionally by helper)
CREATE TABLE public.blocks (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  blocker_id uuid NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  blocked_id uuid NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  reason text CHECK (reason IS NULL OR char_length(reason) <= 300),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT blocks_no_self_check CHECK (blocker_id <> blocked_id),
  CONSTRAINT blocks_unique_pair UNIQUE (blocker_id, blocked_id)
);

-- 17. moderation_actions — Immutable append-only audit log
CREATE TABLE public.moderation_actions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  actor_id uuid REFERENCES public.users(id) ON DELETE SET NULL,
  action_type public.moderation_action_type NOT NULL,
  target_user_id uuid REFERENCES public.users(id) ON DELETE SET NULL,
  target_community_id uuid REFERENCES public.communities(id) ON DELETE SET NULL,
  target_room_id uuid REFERENCES public.rooms(id) ON DELETE SET NULL,
  report_id uuid REFERENCES public.reports(id) ON DELETE SET NULL,
  reason text NOT NULL CHECK (char_length(btrim(reason)) BETWEEN 2 AND 1000),
  metadata jsonb NOT NULL DEFAULT '{}'::jsonb,
  expires_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

-- 18. notifications — Persistent in-app notifications
CREATE TABLE public.notifications (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  type public.notification_type NOT NULL,
  title text NOT NULL CHECK (char_length(btrim(title)) BETWEEN 1 AND 120),
  body text NOT NULL CHECK (char_length(btrim(body)) BETWEEN 1 AND 300),
  data jsonb NOT NULL DEFAULT '{}'::jsonb,
  read_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

-- 19. push_tokens — FCM device registration tokens
CREATE TABLE public.push_tokens (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  token text NOT NULL CHECK (char_length(btrim(token)) BETWEEN 10 AND 4096),
  platform text NOT NULL CHECK (platform IN ('ios', 'android', 'web')),
  device_label text CHECK (device_label IS NULL OR char_length(device_label) <= 100),
  last_seen_at timestamptz NOT NULL DEFAULT now(),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT push_tokens_unique_token UNIQUE (token)
);

-- 20. rate_limit_buckets — Atomic fixed/sliding-window throttle buckets
CREATE TABLE public.rate_limit_buckets (
  bucket_key text PRIMARY KEY CHECK (char_length(bucket_key) BETWEEN 1 AND 256),
  window_started_at timestamptz NOT NULL DEFAULT now(),
  hit_count integer NOT NULL DEFAULT 1 CHECK (hit_count >= 0),
  expires_at timestamptz NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
