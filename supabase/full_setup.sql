-- ============================================================================
-- Hearth One-Shot Supabase Setup SQL (Migrations 0001-0006 + Seed)
-- Paste into Supabase Dashboard -> SQL Editor -> New query -> Run
-- ============================================================================


-- >>>>>>>>>>>>>>>> supabase/migrations/0001_extensions_and_enums.sql <<<<<<<<<<<<<<<<
-- ============================================================================
-- Hearth Migration 0001: Extensions and Enumerated Types
-- Compatible with PostgreSQL 16 (Supabase & standalone Postgres 16)
-- ============================================================================

-- Install extensions in `extensions` schema when available (Supabase standard),
-- otherwise fall back to default schema (standalone Postgres 16).
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_namespace WHERE nspname = 'extensions') THEN
    EXECUTE 'CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA extensions';
    EXECUTE 'CREATE EXTENSION IF NOT EXISTS pg_trgm WITH SCHEMA extensions';
    EXECUTE 'CREATE EXTENSION IF NOT EXISTS citext WITH SCHEMA extensions';
  ELSE
    CREATE EXTENSION IF NOT EXISTS pgcrypto;
    CREATE EXTENSION IF NOT EXISTS pg_trgm;
    CREATE EXTENSION IF NOT EXISTS citext;
  END IF;
END
$$;

-- ----------------------------------------------------------------------------
-- Enums
-- ----------------------------------------------------------------------------

DO $$ BEGIN
  CREATE TYPE public.platform_role AS ENUM (
    'user',
    'platform_moderator',
    'platform_admin'
  );
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
  CREATE TYPE public.account_status AS ENUM (
    'active',
    'suspended',
    'deleted'
  );
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
  CREATE TYPE public.discoverability_level AS ENUM (
    'community_members_only',
    'members',
    'hidden'
  );
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
  CREATE TYPE public.invitation_policy AS ENUM (
    'anyone_in_shared_community',
    'mutual_connections',
    'nobody'
  );
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
  CREATE TYPE public.community_visibility AS ENUM (
    'public',
    'request_to_join',
    'invite_only'
  );
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
  CREATE TYPE public.community_role AS ENUM (
    'owner',
    'moderator',
    'member'
  );
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
  CREATE TYPE public.membership_status AS ENUM (
    'active',
    'pending',
    'banned',
    'left'
  );
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
  CREATE TYPE public.room_status AS ENUM (
    'scheduled',
    'live',
    'ended',
    'locked'
  );
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
  CREATE TYPE public.room_participant_role AS ENUM (
    'host',
    'moderator',
    'speaker',
    'listener'
  );
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
  CREATE TYPE public.invitation_type AS ENUM (
    'connection',
    'community',
    'room'
  );
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
  CREATE TYPE public.invitation_status AS ENUM (
    'pending',
    'accepted',
    'declined',
    'revoked',
    'expired'
  );
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
  CREATE TYPE public.report_target_type AS ENUM (
    'user',
    'community',
    'room',
    'message'
  );
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
  CREATE TYPE public.report_status AS ENUM (
    'open',
    'under_review',
    'resolved',
    'dismissed'
  );
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
  CREATE TYPE public.moderation_action_type AS ENUM (
    'mute_participant',
    'remove_participant',
    'lock_room',
    'unlock_room',
    'end_room',
    'suspend_user',
    'unsuspend_user',
    'ban_from_community',
    'unban_from_community',
    'delete_message',
    'archive_community',
    'resolve_report',
    'dismiss_report',
    'assign_report'
  );
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
  CREATE TYPE public.notification_type AS ENUM (
    'room_live',
    'invite_received',
    'invite_accepted',
    'join_approved',
    'moderation_notice',
    'new_message'
  );
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
  CREATE TYPE public.theme_preference AS ENUM (
    'system',
    'light',
    'dark'
  );
EXCEPTION WHEN duplicate_object THEN NULL; END $$;


-- >>>>>>>>>>>>>>>> supabase/migrations/0002_core_schema.sql <<<<<<<<<<<<<<<<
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


-- >>>>>>>>>>>>>>>> supabase/migrations/0003_indexes_and_triggers.sql <<<<<<<<<<<<<<<<
-- ============================================================================
-- Hearth Migration 0003: Indexes and Triggers
-- ============================================================================

-- ----------------------------------------------------------------------------
-- Foreign Key & Query Performance Indexes
-- ----------------------------------------------------------------------------

-- users
CREATE INDEX idx_users_role_status ON public.users (platform_role, account_status);
CREATE INDEX idx_users_suspended_until ON public.users (suspended_until)
  WHERE suspended_until IS NOT NULL;

-- profiles
CREATE INDEX idx_profiles_onboarding ON public.profiles (onboarding_completed)
  WHERE onboarding_completed = true;
CREATE INDEX idx_profiles_languages_gin ON public.profiles USING gin (languages);
CREATE INDEX idx_profiles_display_name_trgm ON public.profiles USING gin (display_name gin_trgm_ops);

-- user_interests
CREATE INDEX idx_user_interests_topic_id ON public.user_interests (topic_id);

-- topics
CREATE INDEX idx_topics_category_active ON public.topics (category, is_active);

-- communities (discovery & trigram search)
CREATE INDEX idx_communities_created_by ON public.communities (created_by);
CREATE INDEX idx_communities_discovery ON public.communities (visibility, primary_language, is_archived, created_at DESC);
CREATE INDEX idx_communities_name_trgm ON public.communities USING gin (name gin_trgm_ops);
CREATE INDEX idx_communities_description_trgm ON public.communities USING gin (description gin_trgm_ops);

-- community_topics
CREATE INDEX idx_community_topics_topic_id ON public.community_topics (topic_id);

-- community_memberships
CREATE INDEX idx_community_memberships_user_status ON public.community_memberships (user_id, status);
CREATE INDEX idx_community_memberships_community_status ON public.community_memberships (community_id, status);
CREATE INDEX idx_community_memberships_community_role ON public.community_memberships (community_id, role)
  WHERE status = 'active';

-- rooms
CREATE INDEX idx_rooms_community_status ON public.rooms (community_id, status, created_at DESC);
CREATE INDEX idx_rooms_host_id ON public.rooms (host_id);
CREATE INDEX idx_rooms_scheduled_for ON public.rooms (scheduled_for)
  WHERE status = 'scheduled' AND scheduled_for IS NOT NULL;

-- room_participants
CREATE INDEX idx_room_participants_user_id ON public.room_participants (user_id, status);
CREATE INDEX idx_room_participants_room_active ON public.room_participants (room_id)
  WHERE status = 'joined';

-- messages
CREATE INDEX idx_messages_community_created ON public.messages (community_id, created_at DESC);
CREATE INDEX idx_messages_room_created ON public.messages (room_id, created_at DESC)
  WHERE room_id IS NOT NULL;
CREATE INDEX idx_messages_author_id ON public.messages (author_id);
CREATE INDEX idx_messages_reply_to_id ON public.messages (reply_to_id)
  WHERE reply_to_id IS NOT NULL;
CREATE INDEX idx_messages_deleted_by ON public.messages (deleted_by)
  WHERE deleted_by IS NOT NULL;

-- invitations
CREATE INDEX idx_invitations_invitee_status ON public.invitations (invitee_id, status, created_at DESC);
CREATE INDEX idx_invitations_inviter_status ON public.invitations (inviter_id, status, created_at DESC);
CREATE INDEX idx_invitations_community_id ON public.invitations (community_id)
  WHERE community_id IS NOT NULL;
CREATE INDEX idx_invitations_room_id ON public.invitations (room_id)
  WHERE room_id IS NOT NULL;
CREATE UNIQUE INDEX idx_invitations_unique_pending_connection
  ON public.invitations (LEAST(inviter_id, invitee_id), GREATEST(inviter_id, invitee_id))
  WHERE type = 'connection' AND status = 'pending';
CREATE UNIQUE INDEX idx_invitations_unique_pending_community
  ON public.invitations (invitee_id, community_id)
  WHERE type = 'community' AND status = 'pending';
CREATE UNIQUE INDEX idx_invitations_unique_pending_room
  ON public.invitations (invitee_id, room_id)
  WHERE type = 'room' AND status = 'pending';

-- connections
CREATE INDEX idx_connections_user_a ON public.connections (user_a);
CREATE INDEX idx_connections_user_b ON public.connections (user_b);

-- reports
CREATE INDEX idx_reports_status_created ON public.reports (status, created_at DESC);
CREATE INDEX idx_reports_reporter_id ON public.reports (reporter_id, created_at DESC);
CREATE INDEX idx_reports_assigned_moderator ON public.reports (assigned_moderator_id)
  WHERE assigned_moderator_id IS NOT NULL;
CREATE INDEX idx_reports_target ON public.reports (target_type, target_id);

-- blocks
CREATE INDEX idx_blocks_blocker_id ON public.blocks (blocker_id);
CREATE INDEX idx_blocks_blocked_id ON public.blocks (blocked_id);

-- moderation_actions
CREATE INDEX idx_moderation_actions_actor_id ON public.moderation_actions (actor_id);
CREATE INDEX idx_moderation_actions_target_user ON public.moderation_actions (target_user_id)
  WHERE target_user_id IS NOT NULL;
CREATE INDEX idx_moderation_actions_target_community ON public.moderation_actions (target_community_id, created_at DESC)
  WHERE target_community_id IS NOT NULL;
CREATE INDEX idx_moderation_actions_target_room ON public.moderation_actions (target_room_id)
  WHERE target_room_id IS NOT NULL;
CREATE INDEX idx_moderation_actions_report_id ON public.moderation_actions (report_id)
  WHERE report_id IS NOT NULL;
CREATE INDEX idx_moderation_actions_created ON public.moderation_actions (created_at DESC);

-- notifications
CREATE INDEX idx_notifications_user_read_created ON public.notifications (user_id, read_at, created_at DESC);

-- push_tokens
CREATE INDEX idx_push_tokens_user_id ON public.push_tokens (user_id);

-- rate_limit_buckets
CREATE INDEX idx_rate_limit_buckets_expires_at ON public.rate_limit_buckets (expires_at);

-- ----------------------------------------------------------------------------
-- Updated-at Trigger Function & Attachments
-- ----------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.set_updated_at()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = public, pg_temp
AS $$
BEGIN
  NEW.updated_at := now();
  RETURN NEW;
END;
$$;

DO $$
DECLARE
  t text;
  tables text[] := ARRAY[
    'users',
    'guidelines_documents',
    'profiles',
    'user_privacy_settings',
    'topics',
    'user_interests',
    'communities',
    'community_topics',
    'community_memberships',
    'rooms',
    'room_participants',
    'messages',
    'invitations',
    'connections',
    'reports',
    'blocks',
    'notifications',
    'push_tokens',
    'rate_limit_buckets'
  ];
BEGIN
  FOREACH t IN ARRAY tables LOOP
    EXECUTE format('DROP TRIGGER IF EXISTS trg_%I_set_updated_at ON public.%I', t, t);
    EXECUTE format(
      'CREATE TRIGGER trg_%I_set_updated_at BEFORE UPDATE ON public.%I FOR EACH ROW EXECUTE FUNCTION public.set_updated_at()',
      t, t
    );
  END LOOP;
END
$$;

-- ----------------------------------------------------------------------------
-- Auth User Provisioning Trigger
-- Automatically creates public.users, public.profiles, and
-- public.user_privacy_settings whenever a row is inserted into auth.users.
-- ----------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.handle_new_auth_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_display_name text;
BEGIN
  v_display_name := COALESCE(
    NULLIF(btrim(NEW.raw_user_meta_data ->> 'display_name'), ''),
    NULLIF(btrim(NEW.raw_user_meta_data ->> 'full_name'), ''),
    NULLIF(btrim(split_part(COALESCE(NEW.email, ''), '@', 1)), ''),
    'Hearth Member'
  );

  v_display_name := left(v_display_name, 80);

  INSERT INTO public.users (id, platform_role, account_status)
  VALUES (NEW.id, 'user', 'active')
  ON CONFLICT (id) DO NOTHING;

  INSERT INTO public.profiles (user_id, display_name)
  VALUES (NEW.id, v_display_name)
  ON CONFLICT (user_id) DO NOTHING;

  INSERT INTO public.user_privacy_settings (user_id)
  VALUES (NEW.id)
  ON CONFLICT (user_id) DO NOTHING;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.handle_new_auth_user() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
CREATE TRIGGER on_auth_user_created
  AFTER INSERT ON auth.users
  FOR EACH ROW
  EXECUTE FUNCTION public.handle_new_auth_user();

-- ----------------------------------------------------------------------------
-- New Community Owner Membership Trigger
-- Ensures the community creator automatically receives an active `owner` row.
-- ----------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.handle_new_community()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF NEW.created_by IS NOT NULL THEN
    INSERT INTO public.community_memberships (
      community_id,
      user_id,
      role,
      status,
      guidelines_accepted_version,
      joined_at
    )
    VALUES (
      NEW.id,
      NEW.created_by,
      'owner',
      'active',
      NEW.guidelines_version,
      now()
    )
    ON CONFLICT (community_id, user_id) DO UPDATE
      SET role = 'owner',
          status = 'active',
          joined_at = COALESCE(public.community_memberships.joined_at, now()),
          updated_at = now();
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.handle_new_community() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS on_community_created ON public.communities;
CREATE TRIGGER on_community_created
  AFTER INSERT ON public.communities
  FOR EACH ROW
  EXECUTE FUNCTION public.handle_new_community();

-- ----------------------------------------------------------------------------
-- Immutable Audit Log Trigger on moderation_actions
-- ----------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.prevent_moderation_action_mutation()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = public, pg_temp
AS $$
BEGIN
  RAISE EXCEPTION 'moderation_actions is immutable and cannot be modified or deleted'
    USING ERRCODE = '42501';
END;
$$;

DROP TRIGGER IF EXISTS trg_moderation_actions_immutable ON public.moderation_actions;
CREATE TRIGGER trg_moderation_actions_immutable
  BEFORE UPDATE OR DELETE ON public.moderation_actions
  FOR EACH ROW
  EXECUTE FUNCTION public.prevent_moderation_action_mutation();

-- ----------------------------------------------------------------------------
-- Block Enforcement Trigger
-- When user A blocks user B, remove any existing symmetric connection and
-- revoke any pending invitations between them in either direction.
-- ----------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.handle_new_block()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  DELETE FROM public.connections
  WHERE user_a = LEAST(NEW.blocker_id, NEW.blocked_id)
    AND user_b = GREATEST(NEW.blocker_id, NEW.blocked_id);

  UPDATE public.invitations
  SET status = 'revoked',
      responded_at = now(),
      updated_at = now()
  WHERE status = 'pending'
    AND (
      (inviter_id = NEW.blocker_id AND invitee_id = NEW.blocked_id)
      OR (inviter_id = NEW.blocked_id AND invitee_id = NEW.blocker_id)
    );

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.handle_new_block() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_blocks_cleanup_relations ON public.blocks;
CREATE TRIGGER trg_blocks_cleanup_relations
  AFTER INSERT ON public.blocks
  FOR EACH ROW
  EXECUTE FUNCTION public.handle_new_block();

-- ----------------------------------------------------------------------------
-- Protect immutable fields on messages during client updates (soft-delete guard)
-- ----------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.protect_message_immutable_fields()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = public, pg_temp
AS $$
BEGIN
  IF NEW.community_id <> OLD.community_id
     OR NEW.room_id IS DISTINCT FROM OLD.room_id
     OR NEW.author_id IS DISTINCT FROM OLD.author_id
     OR NEW.reply_to_id IS DISTINCT FROM OLD.reply_to_id
     OR NEW.created_at <> OLD.created_at THEN
    RAISE EXCEPTION 'Message identity and routing fields are immutable'
      USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_messages_protect_fields ON public.messages;
CREATE TRIGGER trg_messages_protect_fields
  BEFORE UPDATE ON public.messages
  FOR EACH ROW
  EXECUTE FUNCTION public.protect_message_immutable_fields();


-- >>>>>>>>>>>>>>>> supabase/migrations/0004_rls_policies.sql <<<<<<<<<<<<<<<<
-- ============================================================================
-- Hearth Migration 0004: Security Helper Functions & Row Level Security
-- 100% of public tables have RLS enabled with strict least-privilege policies.
-- Every SECURITY DEFINER helper sets `search_path = public, pg_temp`.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- Schema & Role Baseline Grants
-- ----------------------------------------------------------------------------

GRANT USAGE ON SCHEMA public TO anon, authenticated, service_role;

-- Start from zero privileges for client roles on all existing tables in public
REVOKE ALL ON ALL TABLES IN SCHEMA public FROM PUBLIC, anon, authenticated;
GRANT ALL ON ALL TABLES IN SCHEMA public TO service_role;

-- ----------------------------------------------------------------------------
-- Security Helper Functions (SECURITY DEFINER, search_path = public, pg_temp)
-- ----------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.is_account_active(uid uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT COALESCE((
    SELECT u.account_status = 'active'
           AND (u.suspended_until IS NULL OR u.suspended_until <= now())
    FROM public.users u
    WHERE u.id = uid
  ), false);
$$;

CREATE OR REPLACE FUNCTION public.current_platform_role()
RETURNS public.platform_role
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT u.platform_role
  FROM public.users u
  WHERE u.id = auth.uid();
$$;

CREATE OR REPLACE FUNCTION public.is_platform_moderator()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT COALESCE((
    SELECT u.platform_role IN ('platform_moderator', 'platform_admin')
           AND u.account_status = 'active'
           AND (u.suspended_until IS NULL OR u.suspended_until <= now())
    FROM public.users u
    WHERE u.id = auth.uid()
  ), false);
$$;

CREATE OR REPLACE FUNCTION public.is_platform_admin()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT COALESCE((
    SELECT u.platform_role = 'platform_admin'
           AND u.account_status = 'active'
           AND (u.suspended_until IS NULL OR u.suspended_until <= now())
    FROM public.users u
    WHERE u.id = auth.uid()
  ), false);
$$;

CREATE OR REPLACE FUNCTION public.is_blocked(a uuid, b uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT CASE
    WHEN a IS NULL OR b IS NULL THEN false
    ELSE EXISTS (
      SELECT 1
      FROM public.blocks bl
      WHERE (bl.blocker_id = a AND bl.blocked_id = b)
         OR (bl.blocker_id = b AND bl.blocked_id = a)
    )
  END;
$$;

CREATE OR REPLACE FUNCTION public.is_community_member(cid uuid, uid uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT CASE
    WHEN cid IS NULL OR uid IS NULL THEN false
    ELSE EXISTS (
      SELECT 1
      FROM public.community_memberships cm
      WHERE cm.community_id = cid
        AND cm.user_id = uid
        AND cm.status = 'active'
    )
  END;
$$;

CREATE OR REPLACE FUNCTION public.is_community_moderator(cid uuid, uid uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT CASE
    WHEN cid IS NULL OR uid IS NULL THEN false
    ELSE EXISTS (
      SELECT 1
      FROM public.community_memberships cm
      WHERE cm.community_id = cid
        AND cm.user_id = uid
        AND cm.status = 'active'
        AND cm.role IN ('owner', 'moderator')
    )
  END;
$$;

CREATE OR REPLACE FUNCTION public.is_community_owner(cid uuid, uid uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT CASE
    WHEN cid IS NULL OR uid IS NULL THEN false
    ELSE EXISTS (
      SELECT 1
      FROM public.community_memberships cm
      WHERE cm.community_id = cid
        AND cm.user_id = uid
        AND cm.status = 'active'
        AND cm.role = 'owner'
    )
  END;
$$;

CREATE OR REPLACE FUNCTION public.is_community_banned(cid uuid, uid uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT CASE
    WHEN cid IS NULL OR uid IS NULL THEN false
    ELSE EXISTS (
      SELECT 1
      FROM public.community_memberships cm
      WHERE cm.community_id = cid
        AND cm.user_id = uid
        AND cm.status = 'banned'
    )
  END;
$$;

CREATE OR REPLACE FUNCTION public.has_shared_active_community(a uuid, b uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT CASE
    WHEN a IS NULL OR b IS NULL THEN false
    ELSE EXISTS (
      SELECT 1
      FROM public.community_memberships cm1
      JOIN public.community_memberships cm2
        ON cm1.community_id = cm2.community_id
      WHERE cm1.user_id = a
        AND cm2.user_id = b
        AND cm1.status = 'active'
        AND cm2.status = 'active'
    )
  END;
$$;

CREATE OR REPLACE FUNCTION public.can_view_profile(viewer_id uuid, target_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT CASE
    WHEN viewer_id IS NULL OR target_id IS NULL THEN false
    WHEN viewer_id = target_id THEN true
    WHEN NOT public.is_account_active(viewer_id) THEN false
    WHEN NOT public.is_account_active(target_id) THEN false
    WHEN public.is_blocked(viewer_id, target_id) THEN false
    ELSE COALESCE((
      SELECT CASE ups.discoverability
        WHEN 'members' THEN true
        WHEN 'community_members_only' THEN public.has_shared_active_community(viewer_id, target_id)
        WHEN 'hidden' THEN false
        ELSE false
      END
      FROM public.user_privacy_settings ups
      WHERE ups.user_id = target_id
    ), false)
  END;
$$;

CREATE OR REPLACE FUNCTION public.has_accepted_current_guidelines(uid uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT CASE
    WHEN uid IS NULL THEN false
    ELSE EXISTS (
      SELECT 1
      FROM public.profiles p
      JOIN public.guidelines_documents g
        ON g.is_current = true
       AND g.version = p.guidelines_accepted_version
      WHERE p.user_id = uid
        AND p.guidelines_accepted_at IS NOT NULL
    )
  END;
$$;

-- Minimal execute grants on security helper functions
REVOKE ALL ON FUNCTION public.is_account_active(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.current_platform_role() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.is_platform_moderator() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.is_platform_admin() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.is_blocked(uuid, uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.is_community_member(uuid, uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.is_community_moderator(uuid, uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.is_community_owner(uuid, uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.is_community_banned(uuid, uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.has_shared_active_community(uuid, uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_view_profile(uuid, uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.has_accepted_current_guidelines(uuid) FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.is_account_active(uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.current_platform_role() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.is_platform_moderator() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.is_platform_admin() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.is_blocked(uuid, uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.is_community_member(uuid, uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.is_community_moderator(uuid, uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.is_community_owner(uuid, uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.is_community_banned(uuid, uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.has_shared_active_community(uuid, uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.can_view_profile(uuid, uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.has_accepted_current_guidelines(uuid) TO authenticated, service_role;

-- ----------------------------------------------------------------------------
-- Guard Triggers for Complex Role/Ownership Integrity on Client Updates
-- (Runs as SECURITY INVOKER so `current_user` distinguishes client roles
--  from SECURITY DEFINER RPCs and service_role.)
-- ----------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.enforce_membership_update_rules()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_is_plat_mod boolean := public.is_platform_moderator();
  v_is_owner boolean := public.is_community_owner(OLD.community_id, v_uid);
  v_is_mod boolean := public.is_community_moderator(OLD.community_id, v_uid);
BEGIN
  IF current_user NOT IN ('authenticated', 'anon') THEN
    RETURN NEW;
  END IF;

  -- Never allow reassigning membership identity
  IF NEW.community_id <> OLD.community_id OR NEW.user_id <> OLD.user_id THEN
    RAISE EXCEPTION 'Cannot change community_id or user_id on a membership'
      USING ERRCODE = '42501';
  END IF;

  -- Platform moderator/admin may manage status/role (except deleting last owner via direct update)
  IF v_is_plat_mod THEN
    RETURN NEW;
  END IF;

  -- Self-service leave (member or mod voluntarily leaving)
  IF NEW.user_id = v_uid AND NOT (v_is_owner OR v_is_mod) THEN
    IF NEW.role <> OLD.role OR NEW.status <> 'left' OR OLD.status NOT IN ('active', 'pending') THEN
      RAISE EXCEPTION 'Members may only leave an active or pending membership'
        USING ERRCODE = '42501';
    END IF;
    RETURN NEW;
  END IF;

  -- Community owner rules
  IF v_is_owner THEN
    IF OLD.role = 'owner' AND NEW.user_id <> v_uid THEN
      RAISE EXCEPTION 'Cannot modify another owner membership'
        USING ERRCODE = '42501';
    END IF;
    IF NEW.role = 'owner' AND OLD.role <> 'owner' THEN
      RAISE EXCEPTION 'Owner promotion requires an explicit transfer flow'
        USING ERRCODE = '42501';
    END IF;
    IF OLD.role = 'owner' AND (NEW.role <> 'owner' OR NEW.status <> 'active') THEN
      RAISE EXCEPTION 'Community owner cannot demote or ban self directly'
        USING ERRCODE = '42501';
    END IF;
    RETURN NEW;
  END IF;

  -- Community moderator (non-owner) rules
  IF v_is_mod THEN
    IF NEW.user_id = v_uid AND NEW.status = 'left' AND NEW.role = OLD.role THEN
      RETURN NEW;
    END IF;
    IF OLD.role IN ('owner', 'moderator') OR NEW.role <> OLD.role THEN
      RAISE EXCEPTION 'Moderators cannot change roles or act on owners/moderators'
        USING ERRCODE = '42501';
    END IF;
    IF NEW.status NOT IN ('active', 'banned', 'left') THEN
      RAISE EXCEPTION 'Invalid membership status transition'
        USING ERRCODE = '42501';
    END IF;
    RETURN NEW;
  END IF;

  RAISE EXCEPTION 'Not authorized to update community membership'
    USING ERRCODE = '42501';
END;
$$;

DROP TRIGGER IF EXISTS trg_community_memberships_guard ON public.community_memberships;
CREATE TRIGGER trg_community_memberships_guard
  BEFORE UPDATE ON public.community_memberships
  FOR EACH ROW
  EXECUTE FUNCTION public.enforce_membership_update_rules();

CREATE OR REPLACE FUNCTION public.enforce_message_update_rules()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_is_mod boolean := public.is_platform_moderator()
    OR public.is_community_moderator(OLD.community_id, v_uid);
BEGIN
  IF current_user NOT IN ('authenticated', 'anon') THEN
    RETURN NEW;
  END IF;

  -- Moderators can only soft-delete, not rewrite another user's body
  IF OLD.author_id IS DISTINCT FROM v_uid THEN
    IF NOT v_is_mod THEN
      RAISE EXCEPTION 'Not authorized to modify this message'
        USING ERRCODE = '42501';
    END IF;
    IF NEW.body <> OLD.body THEN
      RAISE EXCEPTION 'Moderators may soft-delete messages but cannot edit message text'
        USING ERRCODE = '42501';
    END IF;
  END IF;

  -- Enforce deleted_by attribution when soft-deleting
  IF NEW.deleted_at IS NOT NULL AND OLD.deleted_at IS NULL THEN
    NEW.deleted_by := v_uid;
  END IF;

  -- Prevent un-deleting someone else's deleted message
  IF OLD.deleted_at IS NOT NULL AND NEW.deleted_at IS NULL AND NOT public.is_platform_admin() THEN
    RAISE EXCEPTION 'Deleted messages cannot be restored by clients'
      USING ERRCODE = '42501';
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_messages_update_guard ON public.messages;
CREATE TRIGGER trg_messages_update_guard
  BEFORE UPDATE ON public.messages
  FOR EACH ROW
  EXECUTE FUNCTION public.enforce_message_update_rules();

-- ----------------------------------------------------------------------------
-- Enable ROW LEVEL SECURITY on ALL 20 public tables
-- ----------------------------------------------------------------------------

ALTER TABLE public.users ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.guidelines_documents ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.user_privacy_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.topics ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.user_interests ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.communities ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.community_topics ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.community_memberships ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.rooms ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.room_participants ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.messages ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.invitations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.connections ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.reports ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.blocks ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.moderation_actions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.notifications ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.push_tokens ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.rate_limit_buckets ENABLE ROW LEVEL SECURITY;

-- ============================================================================
-- Table Policies & Least-Privilege Client Grants
-- ============================================================================

-- 1. users (NO client INSERT/UPDATE/DELETE — prevents role/status self-escalation)
GRANT SELECT ON public.users TO authenticated;

CREATE POLICY users_select_own_or_mod
  ON public.users FOR SELECT
  TO authenticated
  USING (
    id = auth.uid()
    OR public.is_platform_moderator()
  );

-- 2. guidelines_documents (read by authenticated; write by platform_admin)
GRANT SELECT, INSERT, UPDATE, DELETE ON public.guidelines_documents TO authenticated;

CREATE POLICY guidelines_select_authenticated
  ON public.guidelines_documents FOR SELECT
  TO authenticated
  USING (auth.uid() IS NOT NULL);

CREATE POLICY guidelines_admin_insert
  ON public.guidelines_documents FOR INSERT
  TO authenticated
  WITH CHECK (public.is_platform_admin());

CREATE POLICY guidelines_admin_update
  ON public.guidelines_documents FOR UPDATE
  TO authenticated
  USING (public.is_platform_admin())
  WITH CHECK (public.is_platform_admin());

CREATE POLICY guidelines_admin_delete
  ON public.guidelines_documents FOR DELETE
  TO authenticated
  USING (public.is_platform_admin());

-- 3. profiles (owner reads/updates safe columns; others filtered by active/block/discoverability)
GRANT SELECT ON public.profiles TO authenticated;
GRANT UPDATE (
  display_name,
  username,
  bio,
  avatar_url,
  languages,
  timezone,
  theme_preference,
  onboarding_completed,
  updated_at
) ON public.profiles TO authenticated;

CREATE POLICY profiles_select_scoped
  ON public.profiles FOR SELECT
  TO authenticated
  USING (
    user_id = auth.uid()
    OR public.is_platform_moderator()
    OR public.can_view_profile(auth.uid(), user_id)
  );

CREATE POLICY profiles_update_own
  ON public.profiles FOR UPDATE
  TO authenticated
  USING (
    user_id = auth.uid()
    AND public.is_account_active(auth.uid())
  )
  WITH CHECK (
    user_id = auth.uid()
    AND public.is_account_active(auth.uid())
  );

-- 4. user_privacy_settings (strictly owner + platform_admin)
GRANT SELECT, UPDATE ON public.user_privacy_settings TO authenticated;

CREATE POLICY privacy_select_own_or_admin
  ON public.user_privacy_settings FOR SELECT
  TO authenticated
  USING (
    user_id = auth.uid()
    OR public.is_platform_admin()
  );

CREATE POLICY privacy_update_own_or_admin
  ON public.user_privacy_settings FOR UPDATE
  TO authenticated
  USING (
    (user_id = auth.uid() AND public.is_account_active(auth.uid()))
    OR public.is_platform_admin()
  )
  WITH CHECK (
    (user_id = auth.uid() AND public.is_account_active(auth.uid()))
    OR public.is_platform_admin()
  );

-- 5. topics (authenticated read; platform_admin write)
GRANT SELECT, INSERT, UPDATE, DELETE ON public.topics TO authenticated;

CREATE POLICY topics_select_authenticated
  ON public.topics FOR SELECT
  TO authenticated
  USING (is_active = true OR public.is_platform_admin());

CREATE POLICY topics_admin_insert
  ON public.topics FOR INSERT
  TO authenticated
  WITH CHECK (public.is_platform_admin());

CREATE POLICY topics_admin_update
  ON public.topics FOR UPDATE
  TO authenticated
  USING (public.is_platform_admin())
  WITH CHECK (public.is_platform_admin());

CREATE POLICY topics_admin_delete
  ON public.topics FOR DELETE
  TO authenticated
  USING (public.is_platform_admin());

-- 6. user_interests (owner manages; readable if viewer can view target's profile)
GRANT SELECT, INSERT, DELETE ON public.user_interests TO authenticated;

CREATE POLICY user_interests_select_scoped
  ON public.user_interests FOR SELECT
  TO authenticated
  USING (
    user_id = auth.uid()
    OR public.is_platform_moderator()
    OR public.can_view_profile(auth.uid(), user_id)
  );

CREATE POLICY user_interests_insert_own
  ON public.user_interests FOR INSERT
  TO authenticated
  WITH CHECK (
    user_id = auth.uid()
    AND public.is_account_active(auth.uid())
  );

CREATE POLICY user_interests_delete_own
  ON public.user_interests FOR DELETE
  TO authenticated
  USING (user_id = auth.uid());

-- 7. communities (honors visibility, bans, archive status, and ownership)
GRANT SELECT, INSERT, UPDATE, DELETE ON public.communities TO authenticated;

CREATE POLICY communities_select_scoped
  ON public.communities FOR SELECT
  TO authenticated
  USING (
    public.is_platform_moderator()
    OR (
      public.is_account_active(auth.uid())
      AND NOT public.is_community_banned(id, auth.uid())
      AND (
        public.is_community_member(id, auth.uid())
        OR created_by = auth.uid()
        OR (visibility IN ('public', 'request_to_join') AND is_archived = false)
      )
    )
  );

CREATE POLICY communities_insert_authenticated
  ON public.communities FOR INSERT
  TO authenticated
  WITH CHECK (
    public.is_account_active(auth.uid())
    AND public.has_accepted_current_guidelines(auth.uid())
    AND created_by = auth.uid()
    AND is_archived = false
  );

CREATE POLICY communities_update_mod
  ON public.communities FOR UPDATE
  TO authenticated
  USING (
    public.is_platform_moderator()
    OR (
      public.is_account_active(auth.uid())
      AND public.is_community_moderator(id, auth.uid())
    )
  )
  WITH CHECK (
    public.is_platform_moderator()
    OR (
      public.is_account_active(auth.uid())
      AND public.is_community_moderator(id, auth.uid())
    )
  );

CREATE POLICY communities_delete_owner_or_admin
  ON public.communities FOR DELETE
  TO authenticated
  USING (
    public.is_platform_admin()
    OR public.is_community_owner(id, auth.uid())
  );

-- 8. community_topics (follows parent community visibility; owner/mod manage)
GRANT SELECT, INSERT, DELETE ON public.community_topics TO authenticated;

CREATE POLICY community_topics_select_scoped
  ON public.community_topics FOR SELECT
  TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.communities c
      WHERE c.id = community_id
    )
  );

CREATE POLICY community_topics_insert_mod
  ON public.community_topics FOR INSERT
  TO authenticated
  WITH CHECK (
    public.is_platform_moderator()
    OR (
      public.is_account_active(auth.uid())
      AND public.is_community_moderator(community_id, auth.uid())
    )
  );

CREATE POLICY community_topics_delete_mod
  ON public.community_topics FOR DELETE
  TO authenticated
  USING (
    public.is_platform_moderator()
    OR (
      public.is_account_active(auth.uid())
      AND public.is_community_moderator(community_id, auth.uid())
    )
  );

-- 9. community_memberships (members see active non-blocked peers; owner/mod manage;
--    direct INSERT revoked so joins go through join_community() / respond_invitation())
GRANT SELECT, UPDATE ON public.community_memberships TO authenticated;

CREATE POLICY memberships_select_scoped
  ON public.community_memberships FOR SELECT
  TO authenticated
  USING (
    user_id = auth.uid()
    OR public.is_platform_moderator()
    OR (
      public.is_account_active(auth.uid())
      AND public.is_community_moderator(community_id, auth.uid())
    )
    OR (
      public.is_account_active(auth.uid())
      AND public.is_community_member(community_id, auth.uid())
      AND status = 'active'
      AND NOT public.is_blocked(auth.uid(), user_id)
    )
  );

CREATE POLICY memberships_update_scoped
  ON public.community_memberships FOR UPDATE
  TO authenticated
  USING (
    public.is_platform_moderator()
    OR (
      public.is_account_active(auth.uid())
      AND (
        user_id = auth.uid()
        OR public.is_community_moderator(community_id, auth.uid())
      )
    )
  )
  WITH CHECK (
    public.is_platform_moderator()
    OR (
      public.is_account_active(auth.uid())
      AND (
        user_id = auth.uid()
        OR public.is_community_moderator(community_id, auth.uid())
      )
    )
  );

-- 10. rooms (strictly active community members & platform mods)
GRANT SELECT, INSERT, UPDATE, DELETE ON public.rooms TO authenticated;

CREATE POLICY rooms_select_members
  ON public.rooms FOR SELECT
  TO authenticated
  USING (
    public.is_platform_moderator()
    OR (
      public.is_account_active(auth.uid())
      AND public.is_community_member(community_id, auth.uid())
    )
  );

CREATE POLICY rooms_insert_members
  ON public.rooms FOR INSERT
  TO authenticated
  WITH CHECK (
    public.is_account_active(auth.uid())
    AND public.has_accepted_current_guidelines(auth.uid())
    AND (
      public.is_community_moderator(community_id, auth.uid())
      OR (
        public.is_community_member(community_id, auth.uid())
        AND host_id = auth.uid()
      )
    )
    AND status IN ('scheduled', 'live')
  );

CREATE POLICY rooms_update_host_or_mod
  ON public.rooms FOR UPDATE
  TO authenticated
  USING (
    public.is_platform_moderator()
    OR (
      public.is_account_active(auth.uid())
      AND (
        public.is_community_moderator(community_id, auth.uid())
        OR (host_id = auth.uid() AND public.is_community_member(community_id, auth.uid()))
      )
    )
  )
  WITH CHECK (
    public.is_platform_moderator()
    OR (
      public.is_account_active(auth.uid())
      AND (
        public.is_community_moderator(community_id, auth.uid())
        OR (host_id = auth.uid() AND public.is_community_member(community_id, auth.uid()))
      )
    )
  );

CREATE POLICY rooms_delete_owner_or_admin
  ON public.rooms FOR DELETE
  TO authenticated
  USING (
    public.is_platform_admin()
    OR public.is_community_owner(community_id, auth.uid())
  );

-- 11. room_participants (strictly active community members; mutations via Edge Functions/mods)
GRANT SELECT, UPDATE ON public.room_participants TO authenticated;

CREATE POLICY room_participants_select_members
  ON public.room_participants FOR SELECT
  TO authenticated
  USING (
    public.is_platform_moderator()
    OR (
      public.is_account_active(auth.uid())
      AND EXISTS (
        SELECT 1
        FROM public.rooms r
        WHERE r.id = room_id
          AND public.is_community_member(r.community_id, auth.uid())
      )
      AND (
        user_id = auth.uid()
        OR NOT public.is_blocked(auth.uid(), user_id)
      )
    )
  );

CREATE POLICY room_participants_update_mod
  ON public.room_participants FOR UPDATE
  TO authenticated
  USING (
    public.is_platform_moderator()
    OR (
      public.is_account_active(auth.uid())
      AND EXISTS (
        SELECT 1
        FROM public.rooms r
        WHERE r.id = room_id
          AND (
            public.is_community_moderator(r.community_id, auth.uid())
            OR (r.host_id = auth.uid() AND public.is_community_member(r.community_id, auth.uid()))
          )
      )
    )
  )
  WITH CHECK (
    public.is_platform_moderator()
    OR (
      public.is_account_active(auth.uid())
      AND EXISTS (
        SELECT 1
        FROM public.rooms r
        WHERE r.id = room_id
          AND (
            public.is_community_moderator(r.community_id, auth.uid())
            OR (r.host_id = auth.uid() AND public.is_community_member(r.community_id, auth.uid()))
          )
      )
    )
  );

-- 12. messages (active community members only; hides blocked authors; soft-delete by author/mod)
GRANT SELECT, INSERT, UPDATE ON public.messages TO authenticated;

CREATE POLICY messages_select_scoped
  ON public.messages FOR SELECT
  TO authenticated
  USING (
    public.is_platform_moderator()
    OR (
      public.is_account_active(auth.uid())
      AND public.is_community_moderator(community_id, auth.uid())
      AND (author_id IS NULL OR NOT public.is_blocked(auth.uid(), author_id))
    )
    OR (
      public.is_account_active(auth.uid())
      AND public.is_community_member(community_id, auth.uid())
      AND deleted_at IS NULL
      AND (author_id IS NULL OR NOT public.is_blocked(auth.uid(), author_id))
    )
  );

CREATE POLICY messages_insert_member
  ON public.messages FOR INSERT
  TO authenticated
  WITH CHECK (
    public.is_account_active(auth.uid())
    AND public.has_accepted_current_guidelines(auth.uid())
    AND author_id = auth.uid()
    AND public.is_community_member(community_id, auth.uid())
    AND deleted_at IS NULL
    AND deleted_by IS NULL
    AND (
      room_id IS NULL
      OR EXISTS (
        SELECT 1
        FROM public.rooms r
        WHERE r.id = room_id
          AND r.community_id = messages.community_id
      )
    )
    AND (
      reply_to_id IS NULL
      OR EXISTS (
        SELECT 1
        FROM public.messages m
        WHERE m.id = reply_to_id
          AND m.community_id = messages.community_id
      )
    )
  );

CREATE POLICY messages_update_author_or_mod
  ON public.messages FOR UPDATE
  TO authenticated
  USING (
    public.is_platform_moderator()
    OR (
      public.is_account_active(auth.uid())
      AND (
        public.is_community_moderator(community_id, auth.uid())
        OR (author_id = auth.uid() AND public.is_community_member(community_id, auth.uid()))
      )
    )
  )
  WITH CHECK (
    public.is_platform_moderator()
    OR (
      public.is_account_active(auth.uid())
      AND (
        public.is_community_moderator(community_id, auth.uid())
        OR (author_id = auth.uid() AND public.is_community_member(community_id, auth.uid()))
      )
    )
  );

-- 13. invitations (strictly inviter/invitee read; writes via RPCs only)
GRANT SELECT ON public.invitations TO authenticated;

CREATE POLICY invitations_select_participants
  ON public.invitations FOR SELECT
  TO authenticated
  USING (
    inviter_id = auth.uid()
    OR invitee_id = auth.uid()
    OR public.is_platform_moderator()
  );

-- 14. connections (strictly participants read/delete; created only via respond_invitation RPC)
GRANT SELECT, DELETE ON public.connections TO authenticated;

CREATE POLICY connections_select_participants
  ON public.connections FOR SELECT
  TO authenticated
  USING (
    user_a = auth.uid()
    OR user_b = auth.uid()
  );

CREATE POLICY connections_delete_participants
  ON public.connections FOR DELETE
  TO authenticated
  USING (
    user_a = auth.uid()
    OR user_b = auth.uid()
  );

-- 15. reports (reporter sees own; platform mods/admins see & triage all; insert via submit_report RPC)
GRANT SELECT, UPDATE ON public.reports TO authenticated;

CREATE POLICY reports_select_own_or_mod
  ON public.reports FOR SELECT
  TO authenticated
  USING (
    reporter_id = auth.uid()
    OR public.is_platform_moderator()
  );

CREATE POLICY reports_update_mod
  ON public.reports FOR UPDATE
  TO authenticated
  USING (public.is_platform_moderator())
  WITH CHECK (public.is_platform_moderator());

-- 16. blocks (strictly blocker read/insert/delete)
GRANT SELECT, INSERT, DELETE ON public.blocks TO authenticated;

CREATE POLICY blocks_select_blocker
  ON public.blocks FOR SELECT
  TO authenticated
  USING (blocker_id = auth.uid());

CREATE POLICY blocks_insert_blocker
  ON public.blocks FOR INSERT
  TO authenticated
  WITH CHECK (
    blocker_id = auth.uid()
    AND blocker_id <> blocked_id
    AND public.is_account_active(auth.uid())
  );

CREATE POLICY blocks_delete_blocker
  ON public.blocks FOR DELETE
  TO authenticated
  USING (blocker_id = auth.uid());

-- 17. moderation_actions (immutable audit log; read by platform mods & scoped community mods; NO client writes)
GRANT SELECT ON public.moderation_actions TO authenticated;

CREATE POLICY moderation_actions_select_scoped
  ON public.moderation_actions FOR SELECT
  TO authenticated
  USING (
    public.is_platform_moderator()
    OR (
      target_community_id IS NOT NULL
      AND public.is_account_active(auth.uid())
      AND public.is_community_moderator(target_community_id, auth.uid())
    )
  );

-- 18. notifications (strictly recipient read, mark-read, delete; NO client inserts)
GRANT SELECT, DELETE ON public.notifications TO authenticated;
GRANT UPDATE (read_at, updated_at) ON public.notifications TO authenticated;

CREATE POLICY notifications_select_owner
  ON public.notifications FOR SELECT
  TO authenticated
  USING (user_id = auth.uid());

CREATE POLICY notifications_update_owner
  ON public.notifications FOR UPDATE
  TO authenticated
  USING (user_id = auth.uid())
  WITH CHECK (user_id = auth.uid());

CREATE POLICY notifications_delete_owner
  ON public.notifications FOR DELETE
  TO authenticated
  USING (user_id = auth.uid());

-- 19. push_tokens (strictly owner manage)
GRANT SELECT, INSERT, UPDATE, DELETE ON public.push_tokens TO authenticated;

CREATE POLICY push_tokens_select_owner
  ON public.push_tokens FOR SELECT
  TO authenticated
  USING (user_id = auth.uid());

CREATE POLICY push_tokens_insert_owner
  ON public.push_tokens FOR INSERT
  TO authenticated
  WITH CHECK (
    user_id = auth.uid()
    AND public.is_account_active(auth.uid())
  );

CREATE POLICY push_tokens_update_owner
  ON public.push_tokens FOR UPDATE
  TO authenticated
  USING (user_id = auth.uid())
  WITH CHECK (user_id = auth.uid());

CREATE POLICY push_tokens_delete_owner
  ON public.push_tokens FOR DELETE
  TO authenticated
  USING (user_id = auth.uid());

-- 20. rate_limit_buckets (DENY ALL direct client access; service_role / SECURITY DEFINER RPC only)
-- Zero grants to anon/authenticated and zero permissive policies.
REVOKE ALL ON public.rate_limit_buckets FROM PUBLIC, anon, authenticated;


-- >>>>>>>>>>>>>>>> supabase/migrations/0005_rpc_functions.sql <<<<<<<<<<<<<<<<
-- ============================================================================
-- Hearth Migration 0005: SECURITY DEFINER RPC Functions
-- All functions set `search_path = public, pg_temp`, enforce explicit
-- auth.uid() & authorization checks, and carry minimal EXECUTE grants.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. check_rate_limit — Atomic window counter (service_role & internal RPCs)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.check_rate_limit(
  p_key text,
  p_max_hits integer,
  p_window_seconds integer
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_now timestamptz := clock_timestamp();
  v_window interval;
  v_count integer;
  v_expires_at timestamptz;
BEGIN
  IF p_key IS NULL OR char_length(btrim(p_key)) = 0 OR char_length(p_key) > 256 THEN
    RAISE EXCEPTION 'Invalid rate limit key' USING ERRCODE = '22023';
  END IF;
  IF p_max_hits IS NULL OR p_max_hits < 1 THEN
    RAISE EXCEPTION 'p_max_hits must be >= 1' USING ERRCODE = '22023';
  END IF;
  IF p_window_seconds IS NULL OR p_window_seconds < 1 THEN
    RAISE EXCEPTION 'p_window_seconds must be >= 1' USING ERRCODE = '22023';
  END IF;

  v_window := make_interval(secs => p_window_seconds);

  INSERT INTO public.rate_limit_buckets (bucket_key, window_started_at, hit_count, expires_at)
  VALUES (p_key, v_now, 1, v_now + v_window)
  ON CONFLICT (bucket_key) DO UPDATE
    SET window_started_at = CASE
          WHEN public.rate_limit_buckets.expires_at <= v_now THEN v_now
          ELSE public.rate_limit_buckets.window_started_at
        END,
        hit_count = CASE
          WHEN public.rate_limit_buckets.expires_at <= v_now THEN 1
          ELSE public.rate_limit_buckets.hit_count + 1
        END,
        expires_at = CASE
          WHEN public.rate_limit_buckets.expires_at <= v_now THEN v_now + v_window
          ELSE public.rate_limit_buckets.expires_at
        END,
        updated_at = v_now
  RETURNING hit_count, expires_at INTO v_count, v_expires_at;

  RETURN jsonb_build_object(
    'allowed', v_count <= p_max_hits,
    'remaining', GREATEST(0, p_max_hits - v_count),
    'reset_at', v_expires_at,
    'count', v_count
  );
END;
$$;

-- ----------------------------------------------------------------------------
-- 2. accept_guidelines — Records acceptance of the current platform guidelines
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.accept_guidelines(p_version text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_current_version text;
  v_accepted_at timestamptz := now();
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;

  IF NOT public.is_account_active(v_uid) THEN
    RAISE EXCEPTION 'Account is not active' USING ERRCODE = '42501';
  END IF;

  SELECT g.version
  INTO v_current_version
  FROM public.guidelines_documents g
  WHERE g.is_current = true
  LIMIT 1;

  IF v_current_version IS NULL THEN
    RAISE EXCEPTION 'No current guidelines document configured' USING ERRCODE = 'P0002';
  END IF;

  IF p_version IS NULL OR p_version <> v_current_version THEN
    RAISE EXCEPTION 'Version mismatch: current guidelines version is %', v_current_version
      USING ERRCODE = '22023';
  END IF;

  UPDATE public.profiles
  SET guidelines_accepted_version = v_current_version,
      guidelines_accepted_at = v_accepted_at,
      updated_at = v_accepted_at
  WHERE user_id = v_uid;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Profile not found' USING ERRCODE = 'P0002';
  END IF;

  RETURN jsonb_build_object(
    'ok', true,
    'version', v_current_version,
    'accepted_at', v_accepted_at
  );
END;
$$;

-- ----------------------------------------------------------------------------
-- 3. create_community_with_topics — Atomic community creation + topics + owner
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.create_community_with_topics(
  p_name text,
  p_slug text,
  p_description text DEFAULT '',
  p_primary_language text DEFAULT 'en',
  p_visibility public.community_visibility DEFAULT 'public',
  p_guidelines_text text DEFAULT '',
  p_max_room_size integer DEFAULT 12,
  p_topic_ids uuid[] DEFAULT ARRAY[]::uuid[]
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_rl jsonb;
  v_community public.communities%ROWTYPE;
  v_clean_slug text;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;
  IF NOT public.is_account_active(v_uid) THEN
    RAISE EXCEPTION 'Account is not active' USING ERRCODE = '42501';
  END IF;
  IF NOT public.has_accepted_current_guidelines(v_uid) THEN
    RAISE EXCEPTION 'You must accept the current platform guidelines first'
      USING ERRCODE = '42501';
  END IF;

  v_rl := public.check_rate_limit('create_community:' || v_uid::text, 10, 3600);
  IF NOT (v_rl ->> 'allowed')::boolean THEN
    RAISE EXCEPTION 'Rate limit exceeded for creating communities' USING ERRCODE = 'P0001';
  END IF;

  v_clean_slug := lower(btrim(COALESCE(p_slug, '')));

  INSERT INTO public.communities (
    name,
    slug,
    description,
    primary_language,
    visibility,
    guidelines_text,
    max_room_size,
    created_by
  )
  VALUES (
    btrim(p_name),
    v_clean_slug,
    COALESCE(btrim(p_description), ''),
    COALESCE(NULLIF(btrim(p_primary_language), ''), 'en'),
    COALESCE(p_visibility, 'public'),
    COALESCE(btrim(p_guidelines_text), ''),
    COALESCE(p_max_room_size, 12),
    v_uid
  )
  RETURNING * INTO v_community;

  -- Link valid active topics (deduplicated)
  IF p_topic_ids IS NOT NULL AND cardinality(p_topic_ids) > 0 THEN
    INSERT INTO public.community_topics (community_id, topic_id)
    SELECT DISTINCT v_community.id, t.id
    FROM public.topics t
    WHERE t.id = ANY(p_topic_ids)
      AND t.is_active = true
    ON CONFLICT (community_id, topic_id) DO NOTHING;
  END IF;

  -- Trigger `on_community_created` ensures owner membership exists.
  RETURN jsonb_build_object(
    'id', v_community.id,
    'slug', v_community.slug::text,
    'name', v_community.name,
    'description', v_community.description,
    'primary_language', v_community.primary_language,
    'visibility', v_community.visibility,
    'max_room_size', v_community.max_room_size,
    'created_by', v_community.created_by,
    'created_at', v_community.created_at
  );
END;
$$;

-- ----------------------------------------------------------------------------
-- 4. join_community — Join public or request_to_join; block banned/invite_only
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.join_community(p_community_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_community public.communities%ROWTYPE;
  v_existing public.community_memberships%ROWTYPE;
  v_new_status public.membership_status;
  v_guidelines_ver text;
  v_membership public.community_memberships%ROWTYPE;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;
  IF NOT public.is_account_active(v_uid) THEN
    RAISE EXCEPTION 'Account is not active' USING ERRCODE = '42501';
  END IF;
  IF NOT public.has_accepted_current_guidelines(v_uid) THEN
    RAISE EXCEPTION 'You must accept the current platform guidelines first'
      USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_community
  FROM public.communities c
  WHERE c.id = p_community_id;

  IF NOT FOUND OR v_community.is_archived THEN
    RAISE EXCEPTION 'Community not found or archived' USING ERRCODE = 'P0002';
  END IF;

  SELECT * INTO v_existing
  FROM public.community_memberships cm
  WHERE cm.community_id = p_community_id
    AND cm.user_id = v_uid;

  IF FOUND THEN
    IF v_existing.status = 'banned' THEN
      RAISE EXCEPTION 'You are banned from this community' USING ERRCODE = '42501';
    END IF;
    IF v_existing.status = 'active' THEN
      RETURN jsonb_build_object(
        'ok', true,
        'community_id', p_community_id,
        'status', 'active',
        'role', v_existing.role,
        'already_member', true
      );
    END IF;
    IF v_existing.status = 'pending' THEN
      RETURN jsonb_build_object(
        'ok', true,
        'community_id', p_community_id,
        'status', 'pending',
        'role', v_existing.role,
        'already_pending', true
      );
    END IF;
  END IF;

  IF v_community.visibility = 'invite_only' THEN
    RAISE EXCEPTION 'This community is invite-only' USING ERRCODE = '42501';
  ELSIF v_community.visibility = 'request_to_join' THEN
    v_new_status := 'pending';
  ELSE
    v_new_status := 'active';
  END IF;

  SELECT p.guidelines_accepted_version INTO v_guidelines_ver
  FROM public.profiles p
  WHERE p.user_id = v_uid;

  INSERT INTO public.community_memberships (
    community_id,
    user_id,
    role,
    status,
    guidelines_accepted_version,
    joined_at
  )
  VALUES (
    p_community_id,
    v_uid,
    'member',
    v_new_status,
    v_guidelines_ver,
    CASE WHEN v_new_status = 'active' THEN now() ELSE NULL END
  )
  ON CONFLICT (community_id, user_id) DO UPDATE
    SET status = v_new_status,
        role = 'member',
        guidelines_accepted_version = v_guidelines_ver,
        joined_at = CASE WHEN v_new_status = 'active' THEN now() ELSE public.community_memberships.joined_at END,
        updated_at = now()
  RETURNING * INTO v_membership;

  RETURN jsonb_build_object(
    'ok', true,
    'community_id', v_membership.community_id,
    'status', v_membership.status,
    'role', v_membership.role,
    'joined_at', v_membership.joined_at
  );
END;
$$;

-- ----------------------------------------------------------------------------
-- 5. send_invitation — Consent-based invite with block, policy, & rate limit
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.send_invitation(
  p_invitee_id uuid,
  p_type public.invitation_type,
  p_community_id uuid DEFAULT NULL,
  p_room_id uuid DEFAULT NULL,
  p_message text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_rl jsonb;
  v_policy public.invitation_policy;
  v_community public.communities%ROWTYPE;
  v_room public.rooms%ROWTYPE;
  v_inv public.invitations%ROWTYPE;
  v_has_relation boolean := false;
  v_target_community_id uuid := p_community_id;
  v_clean_msg text;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;
  IF NOT public.is_account_active(v_uid) THEN
    RAISE EXCEPTION 'Account is not active' USING ERRCODE = '42501';
  END IF;
  IF NOT public.has_accepted_current_guidelines(v_uid) THEN
    RAISE EXCEPTION 'You must accept the current platform guidelines first'
      USING ERRCODE = '42501';
  END IF;
  IF p_invitee_id IS NULL OR p_invitee_id = v_uid THEN
    RAISE EXCEPTION 'Invalid invitee' USING ERRCODE = '22023';
  END IF;
  IF NOT public.is_account_active(p_invitee_id) THEN
    RAISE EXCEPTION 'Recipient account is not available' USING ERRCODE = 'P0002';
  END IF;

  -- Bidirectional block check
  IF public.is_blocked(v_uid, p_invitee_id) THEN
    RAISE EXCEPTION 'Unable to send invitation to this user' USING ERRCODE = '42501';
  END IF;

  -- Rate limit: 30 invitations / hour per user
  v_rl := public.check_rate_limit('send_invitation:' || v_uid::text, 30, 3600);
  IF NOT (v_rl ->> 'allowed')::boolean THEN
    RAISE EXCEPTION 'Invitation rate limit exceeded' USING ERRCODE = 'P0001';
  END IF;

  -- Check recipient invitation policy
  SELECT ups.invitation_policy
  INTO v_policy
  FROM public.user_privacy_settings ups
  WHERE ups.user_id = p_invitee_id;

  v_policy := COALESCE(v_policy, 'anyone_in_shared_community');

  IF v_policy = 'nobody' AND NOT public.is_platform_moderator() THEN
    RAISE EXCEPTION 'This user is not accepting invitations' USING ERRCODE = '42501';
  ELSIF v_policy = 'mutual_connections' AND NOT public.is_platform_moderator() THEN
    SELECT (
      EXISTS (
        SELECT 1 FROM public.connections c
        WHERE c.user_a = LEAST(v_uid, p_invitee_id)
          AND c.user_b = GREATEST(v_uid, p_invitee_id)
      )
      OR EXISTS (
        SELECT 1
        FROM public.connections c1
        JOIN public.connections c2
          ON (CASE WHEN c1.user_a = v_uid THEN c1.user_b ELSE c1.user_a END)
           = (CASE WHEN c2.user_a = p_invitee_id THEN c2.user_b ELSE c2.user_a END)
        WHERE (c1.user_a = v_uid OR c1.user_b = v_uid)
          AND (c2.user_a = p_invitee_id OR c2.user_b = p_invitee_id)
      )
    ) INTO v_has_relation;

    IF NOT v_has_relation THEN
      RAISE EXCEPTION 'Recipient only accepts invitations from mutual connections'
        USING ERRCODE = '42501';
    END IF;
  ELSIF v_policy = 'anyone_in_shared_community' AND NOT public.is_platform_moderator() THEN
    IF NOT public.has_shared_active_community(v_uid, p_invitee_id)
       AND NOT EXISTS (
         SELECT 1 FROM public.connections c
         WHERE c.user_a = LEAST(v_uid, p_invitee_id)
           AND c.user_b = GREATEST(v_uid, p_invitee_id)
       ) THEN
      -- Allow community mods to invite someone directly into their own community
      IF p_type <> 'community' OR p_community_id IS NULL
         OR NOT public.is_community_moderator(p_community_id, v_uid) THEN
        RAISE EXCEPTION 'Recipient only accepts invitations from shared communities'
          USING ERRCODE = '42501';
      END IF;
    END IF;
  END IF;

  -- Type-specific validation
  IF p_type = 'connection' THEN
    IF p_community_id IS NOT NULL OR p_room_id IS NOT NULL THEN
      RAISE EXCEPTION 'Connection invitations must not specify community_id or room_id'
        USING ERRCODE = '22023';
    END IF;
    IF EXISTS (
      SELECT 1 FROM public.connections c
      WHERE c.user_a = LEAST(v_uid, p_invitee_id)
        AND c.user_b = GREATEST(v_uid, p_invitee_id)
    ) THEN
      RAISE EXCEPTION 'Users are already connected' USING ERRCODE = '23505';
    END IF;

  ELSIF p_type = 'community' THEN
    IF p_community_id IS NULL OR p_room_id IS NOT NULL THEN
      RAISE EXCEPTION 'Community invitations require community_id only' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO v_community FROM public.communities WHERE id = p_community_id;
    IF NOT FOUND OR v_community.is_archived THEN
      RAISE EXCEPTION 'Community not found or archived' USING ERRCODE = 'P0002';
    END IF;
    IF v_community.visibility = 'invite_only' THEN
      IF NOT (public.is_community_moderator(p_community_id, v_uid) OR public.is_platform_moderator()) THEN
        RAISE EXCEPTION 'Only moderators can invite to an invite-only community'
          USING ERRCODE = '42501';
      END IF;
    ELSE
      IF NOT (public.is_community_member(p_community_id, v_uid) OR public.is_platform_moderator()) THEN
        RAISE EXCEPTION 'You must be an active member to invite others to this community'
          USING ERRCODE = '42501';
      END IF;
    END IF;
    IF public.is_community_banned(p_community_id, p_invitee_id) THEN
      RAISE EXCEPTION 'Recipient is banned from this community' USING ERRCODE = '42501';
    END IF;
    IF public.is_community_member(p_community_id, p_invitee_id) THEN
      RAISE EXCEPTION 'Recipient is already a member of this community' USING ERRCODE = '23505';
    END IF;

  ELSIF p_type = 'room' THEN
    IF p_room_id IS NULL THEN
      RAISE EXCEPTION 'Room invitations require room_id' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO v_room FROM public.rooms WHERE id = p_room_id;
    IF NOT FOUND OR v_room.status = 'ended' THEN
      RAISE EXCEPTION 'Room not found or already ended' USING ERRCODE = 'P0002';
    END IF;
    v_target_community_id := v_room.community_id;
    IF NOT (public.is_community_member(v_room.community_id, v_uid) OR public.is_platform_moderator()) THEN
      RAISE EXCEPTION 'You must be an active member of the room community'
        USING ERRCODE = '42501';
    END IF;
    IF public.is_community_banned(v_room.community_id, p_invitee_id) THEN
      RAISE EXCEPTION 'Recipient is banned from this community' USING ERRCODE = '42501';
    END IF;
    IF NOT public.is_community_member(v_room.community_id, p_invitee_id)
       AND NOT (public.is_community_moderator(v_room.community_id, v_uid) OR public.is_platform_moderator()) THEN
      RAISE EXCEPTION 'Recipient must be a member of the community to receive a room invite'
        USING ERRCODE = '42501';
    END IF;
  END IF;

  v_clean_msg := NULLIF(left(btrim(COALESCE(p_message, '')), 500), '');

  INSERT INTO public.invitations (
    inviter_id,
    invitee_id,
    type,
    community_id,
    room_id,
    message,
    status,
    expires_at
  )
  VALUES (
    v_uid,
    p_invitee_id,
    p_type,
    v_target_community_id,
    p_room_id,
    v_clean_msg,
    'pending',
    now() + interval '7 days'
  )
  RETURNING * INTO v_inv;

  INSERT INTO public.notifications (user_id, type, title, body, data)
  VALUES (
    p_invitee_id,
    'invite_received',
    CASE p_type
      WHEN 'connection' THEN 'New connection invitation'
      WHEN 'community' THEN 'Community invitation'
      WHEN 'room' THEN 'Room invitation'
    END,
    COALESCE(v_clean_msg, 'You received a new invitation on Hearth.'),
    jsonb_build_object(
      'invitation_id', v_inv.id,
      'type', v_inv.type,
      'community_id', v_inv.community_id,
      'room_id', v_inv.room_id,
      'inviter_id', v_uid
    )
  );

  RETURN jsonb_build_object(
    'id', v_inv.id,
    'type', v_inv.type,
    'status', v_inv.status,
    'invitee_id', v_inv.invitee_id,
    'community_id', v_inv.community_id,
    'room_id', v_inv.room_id,
    'expires_at', v_inv.expires_at,
    'created_at', v_inv.created_at
  );
END;
$$;

-- ----------------------------------------------------------------------------
-- 6. respond_invitation — Atomic accept / decline / revoke
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.respond_invitation(
  p_invitation_id uuid,
  p_decision text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_decision text := lower(btrim(COALESCE(p_decision, '')));
  v_inv public.invitations%ROWTYPE;
  v_room public.rooms%ROWTYPE;
  v_new_status public.invitation_status;
  v_guidelines_ver text;
  v_connection_id uuid;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;
  IF NOT public.is_account_active(v_uid) THEN
    RAISE EXCEPTION 'Account is not active' USING ERRCODE = '42501';
  END IF;
  IF v_decision NOT IN ('accept', 'decline', 'revoke') THEN
    RAISE EXCEPTION 'Invalid decision; expected accept, decline, or revoke'
      USING ERRCODE = '22023';
  END IF;

  SELECT * INTO v_inv
  FROM public.invitations
  WHERE id = p_invitation_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Invitation not found' USING ERRCODE = 'P0002';
  END IF;

  IF v_decision IN ('accept', 'decline') AND v_inv.invitee_id <> v_uid THEN
    RAISE EXCEPTION 'Only the invitee may accept or decline an invitation'
      USING ERRCODE = '42501';
  END IF;
  IF v_decision = 'revoke' AND v_inv.inviter_id <> v_uid THEN
    RAISE EXCEPTION 'Only the inviter may revoke an invitation'
      USING ERRCODE = '42501';
  END IF;

  IF v_inv.status <> 'pending' THEN
    RAISE EXCEPTION 'Invitation is no longer pending (status: %)', v_inv.status
      USING ERRCODE = '22023';
  END IF;

  IF v_inv.expires_at <= now() THEN
    UPDATE public.invitations
    SET status = 'expired',
        responded_at = now(),
        updated_at = now()
    WHERE id = v_inv.id;
    RAISE EXCEPTION 'Invitation has expired' USING ERRCODE = '22023';
  END IF;

  IF v_decision = 'accept' THEN
    IF public.is_blocked(v_inv.inviter_id, v_inv.invitee_id) THEN
      UPDATE public.invitations
      SET status = 'revoked',
          responded_at = now(),
          updated_at = now()
      WHERE id = v_inv.id;
      RAISE EXCEPTION 'Invitation cannot be accepted due to a block' USING ERRCODE = '42501';
    END IF;

    IF v_inv.type = 'connection' THEN
      INSERT INTO public.connections (user_a, user_b)
      VALUES (
        LEAST(v_inv.inviter_id, v_inv.invitee_id),
        GREATEST(v_inv.inviter_id, v_inv.invitee_id)
      )
      ON CONFLICT (user_a, user_b) DO NOTHING
      RETURNING id INTO v_connection_id;

    ELSIF v_inv.type = 'community' THEN
      IF public.is_community_banned(v_inv.community_id, v_uid) THEN
        RAISE EXCEPTION 'You are banned from this community' USING ERRCODE = '42501';
      END IF;
      SELECT p.guidelines_accepted_version INTO v_guidelines_ver
      FROM public.profiles p WHERE p.user_id = v_uid;

      INSERT INTO public.community_memberships (
        community_id, user_id, role, status, guidelines_accepted_version, joined_at
      )
      VALUES (
        v_inv.community_id, v_uid, 'member', 'active', v_guidelines_ver, now()
      )
      ON CONFLICT (community_id, user_id) DO UPDATE
        SET status = 'active',
            guidelines_accepted_version = COALESCE(v_guidelines_ver, public.community_memberships.guidelines_accepted_version),
            joined_at = COALESCE(public.community_memberships.joined_at, now()),
            updated_at = now()
        WHERE public.community_memberships.status <> 'banned';

    ELSIF v_inv.type = 'room' THEN
      SELECT * INTO v_room FROM public.rooms WHERE id = v_inv.room_id;
      IF NOT FOUND OR v_room.status = 'ended' THEN
        RAISE EXCEPTION 'Room no longer exists or has ended' USING ERRCODE = 'P0002';
      END IF;
      IF public.is_community_banned(v_room.community_id, v_uid) THEN
        RAISE EXCEPTION 'You are banned from this community' USING ERRCODE = '42501';
      END IF;
      SELECT p.guidelines_accepted_version INTO v_guidelines_ver
      FROM public.profiles p WHERE p.user_id = v_uid;

      INSERT INTO public.community_memberships (
        community_id, user_id, role, status, guidelines_accepted_version, joined_at
      )
      VALUES (
        v_room.community_id, v_uid, 'member', 'active', v_guidelines_ver, now()
      )
      ON CONFLICT (community_id, user_id) DO NOTHING;
    END IF;

    v_new_status := 'accepted';

    INSERT INTO public.notifications (user_id, type, title, body, data)
    VALUES (
      v_inv.inviter_id,
      'invite_accepted',
      'Invitation accepted',
      'Your invitation was accepted.',
      jsonb_build_object(
        'invitation_id', v_inv.id,
        'type', v_inv.type,
        'invitee_id', v_inv.invitee_id,
        'community_id', v_inv.community_id,
        'room_id', v_inv.room_id
      )
    );

  ELSIF v_decision = 'decline' THEN
    v_new_status := 'declined';
  ELSE
    v_new_status := 'revoked';
  END IF;

  UPDATE public.invitations
  SET status = v_new_status,
      responded_at = now(),
      updated_at = now()
  WHERE id = v_inv.id;

  RETURN jsonb_build_object(
    'ok', true,
    'id', v_inv.id,
    'status', v_new_status,
    'type', v_inv.type,
    'connection_id', v_connection_id,
    'community_id', v_inv.community_id,
    'room_id', v_inv.room_id
  );
END;
$$;

-- ----------------------------------------------------------------------------
-- 7. discover_communities — Search & rank discoverable communities
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.discover_communities(
  p_query text DEFAULT NULL,
  p_language text DEFAULT NULL,
  p_topic_id uuid DEFAULT NULL,
  p_limit integer DEFAULT 20,
  p_offset integer DEFAULT 0
)
RETURNS TABLE (
  id uuid,
  slug text,
  name text,
  description text,
  cover_url text,
  primary_language text,
  visibility public.community_visibility,
  max_room_size integer,
  member_count bigint,
  live_room_count bigint,
  is_member boolean,
  membership_status public.membership_status,
  topics jsonb,
  created_at timestamptz
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_limit integer := LEAST(GREATEST(COALESCE(p_limit, 20), 1), 50);
  v_offset integer := GREATEST(COALESCE(p_offset, 0), 0);
  v_query text := NULLIF(btrim(COALESCE(p_query, '')), '');
  v_pattern text;
  v_language text := NULLIF(lower(btrim(COALESCE(p_language, ''))), '');
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;
  IF NOT public.is_account_active(v_uid) THEN
    RAISE EXCEPTION 'Account is not active' USING ERRCODE = '42501';
  END IF;

  IF v_query IS NOT NULL THEN
    v_pattern := '%' || replace(replace(replace(v_query, '\', '\\'), '%', '\%'), '_', '\_') || '%';
  END IF;

  RETURN QUERY
  SELECT
    c.id,
    c.slug::text,
    c.name,
    c.description,
    c.cover_url,
    c.primary_language,
    c.visibility,
    c.max_room_size,
    (
      SELECT count(*)
      FROM public.community_memberships cm_cnt
      WHERE cm_cnt.community_id = c.id
        AND cm_cnt.status = 'active'
    ) AS member_count,
    (
      SELECT count(*)
      FROM public.rooms r_cnt
      WHERE r_cnt.community_id = c.id
        AND r_cnt.status = 'live'
    ) AS live_room_count,
    COALESCE(my_cm.status = 'active', false) AS is_member,
    my_cm.status AS membership_status,
    COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object(
          'id', t.id,
          'slug', t.slug::text,
          'name', t.name,
          'category', t.category
        ) ORDER BY t.name
      )
      FROM public.community_topics ct
      JOIN public.topics t ON t.id = ct.topic_id
      WHERE ct.community_id = c.id
        AND t.is_active = true
    ), '[]'::jsonb) AS topics,
    c.created_at
  FROM public.communities c
  LEFT JOIN public.community_memberships my_cm
    ON my_cm.community_id = c.id
   AND my_cm.user_id = v_uid
  WHERE c.is_archived = false
    AND c.visibility IN ('public', 'request_to_join')
    AND COALESCE(my_cm.status::text, '') <> 'banned'
    AND (
      v_pattern IS NULL
      OR c.name ILIKE v_pattern ESCAPE '\'
      OR c.description ILIKE v_pattern ESCAPE '\'
      OR c.slug::text ILIKE v_pattern ESCAPE '\'
    )
    AND (
      v_language IS NULL
      OR lower(c.primary_language) = v_language
    )
    AND (
      p_topic_id IS NULL
      OR EXISTS (
        SELECT 1
        FROM public.community_topics ct_f
        WHERE ct_f.community_id = c.id
          AND ct_f.topic_id = p_topic_id
      )
    )
  ORDER BY
    live_room_count DESC,
    member_count DESC,
    c.created_at DESC
  LIMIT v_limit
  OFFSET v_offset;
END;
$$;

-- ----------------------------------------------------------------------------
-- 8. submit_report — Rate-limited abuse report submission
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.submit_report(
  p_target_type public.report_target_type,
  p_target_id uuid,
  p_reason text,
  p_details text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_rl jsonb;
  v_clean_reason text;
  v_clean_details text;
  v_report public.reports%ROWTYPE;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;
  IF NOT public.is_account_active(v_uid) THEN
    RAISE EXCEPTION 'Account is not active' USING ERRCODE = '42501';
  END IF;
  IF p_target_id IS NULL THEN
    RAISE EXCEPTION 'target_id is required' USING ERRCODE = '22023';
  END IF;
  IF p_target_type = 'user' AND p_target_id = v_uid THEN
    RAISE EXCEPTION 'You cannot report yourself' USING ERRCODE = '22023';
  END IF;

  v_clean_reason := btrim(COALESCE(p_reason, ''));
  IF char_length(v_clean_reason) < 2 OR char_length(v_clean_reason) > 120 THEN
    RAISE EXCEPTION 'Reason must be between 2 and 120 characters' USING ERRCODE = '22023';
  END IF;
  v_clean_details := NULLIF(left(btrim(COALESCE(p_details, '')), 2000), '');

  -- Rate limit: 10 reports / hour per user
  v_rl := public.check_rate_limit('submit_report:' || v_uid::text, 10, 3600);
  IF NOT (v_rl ->> 'allowed')::boolean THEN
    RAISE EXCEPTION 'Report submission rate limit exceeded' USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO public.reports (
    reporter_id,
    target_type,
    target_id,
    reason,
    details,
    status
  )
  VALUES (
    v_uid,
    p_target_type,
    p_target_id,
    v_clean_reason,
    v_clean_details,
    'open'
  )
  RETURNING * INTO v_report;

  RETURN jsonb_build_object(
    'id', v_report.id,
    'status', v_report.status,
    'created_at', v_report.created_at
  );
END;
$$;

-- ----------------------------------------------------------------------------
-- 9. export_my_data — Caller-only GDPR JSON data snapshot
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.export_my_data()
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_result jsonb;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;

  SELECT jsonb_build_object(
    'exported_at', now(),
    'user', (
      SELECT jsonb_build_object(
        'id', u.id,
        'platform_role', u.platform_role,
        'account_status', u.account_status,
        'suspended_until', u.suspended_until,
        'created_at', u.created_at
      )
      FROM public.users u
      WHERE u.id = v_uid
    ),
    'profile', (
      SELECT jsonb_build_object(
        'display_name', p.display_name,
        'username', p.username::text,
        'bio', p.bio,
        'avatar_url', p.avatar_url,
        'languages', p.languages,
        'timezone', p.timezone,
        'theme_preference', p.theme_preference,
        'onboarding_completed', p.onboarding_completed,
        'guidelines_accepted_version', p.guidelines_accepted_version,
        'guidelines_accepted_at', p.guidelines_accepted_at
      )
      FROM public.profiles p
      WHERE p.user_id = v_uid
    ),
    'privacy_settings', (
      SELECT jsonb_build_object(
        'discoverability', ups.discoverability,
        'invitation_policy', ups.invitation_policy,
        'show_online_status', ups.show_online_status,
        'default_mic_on', ups.default_mic_on,
        'default_camera_on', ups.default_camera_on,
        'notify_room_live', ups.notify_room_live,
        'notify_invites', ups.notify_invites,
        'notify_join_approved', ups.notify_join_approved,
        'notify_new_messages', ups.notify_new_messages,
        'notify_moderation', ups.notify_moderation
      )
      FROM public.user_privacy_settings ups
      WHERE ups.user_id = v_uid
    ),
    'interests', COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object('topic_id', t.id, 'slug', t.slug::text, 'name', t.name)
        ORDER BY t.name
      )
      FROM public.user_interests ui
      JOIN public.topics t ON t.id = ui.topic_id
      WHERE ui.user_id = v_uid
    ), '[]'::jsonb),
    'memberships', COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object(
          'community_id', cm.community_id,
          'community_name', c.name,
          'role', cm.role,
          'status', cm.status,
          'joined_at', cm.joined_at
        )
        ORDER BY cm.created_at DESC
      )
      FROM public.community_memberships cm
      JOIN public.communities c ON c.id = cm.community_id
      WHERE cm.user_id = v_uid
    ), '[]'::jsonb),
    'connections', COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object(
          'connection_id', conn.id,
          'peer_user_id', CASE WHEN conn.user_a = v_uid THEN conn.user_b ELSE conn.user_a END,
          'created_at', conn.created_at
        )
        ORDER BY conn.created_at DESC
      )
      FROM public.connections conn
      WHERE conn.user_a = v_uid OR conn.user_b = v_uid
    ), '[]'::jsonb),
    'blocks', COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object(
          'blocked_id', b.blocked_id,
          'reason', b.reason,
          'created_at', b.created_at
        )
        ORDER BY b.created_at DESC
      )
      FROM public.blocks b
      WHERE b.blocker_id = v_uid
    ), '[]'::jsonb),
    'notifications', COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object(
          'id', n.id,
          'type', n.type,
          'title', n.title,
          'body', n.body,
          'read_at', n.read_at,
          'created_at', n.created_at
        )
        ORDER BY n.created_at DESC
      )
      FROM public.notifications n
      WHERE n.user_id = v_uid
    ), '[]'::jsonb)
  ) INTO v_result;

  RETURN v_result;
END;
$$;

-- ----------------------------------------------------------------------------
-- Explicit RPC Function Grants (REVOKE from PUBLIC/anon; minimal GRANTs)
-- ----------------------------------------------------------------------------

REVOKE ALL ON FUNCTION public.check_rate_limit(text, integer, integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.check_rate_limit(text, integer, integer) TO service_role;

REVOKE ALL ON FUNCTION public.accept_guidelines(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.accept_guidelines(text) TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.create_community_with_topics(text, text, text, text, public.community_visibility, text, integer, uuid[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_community_with_topics(text, text, text, text, public.community_visibility, text, integer, uuid[]) TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.join_community(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.join_community(uuid) TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.send_invitation(uuid, public.invitation_type, uuid, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.send_invitation(uuid, public.invitation_type, uuid, uuid, text) TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.respond_invitation(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.respond_invitation(uuid, text) TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.discover_communities(text, text, uuid, integer, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.discover_communities(text, text, uuid, integer, integer) TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.submit_report(public.report_target_type, uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_report(public.report_target_type, uuid, text, text) TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.export_my_data() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.export_my_data() TO authenticated, service_role;


-- >>>>>>>>>>>>>>>> supabase/migrations/0006_live_lounge_and_residuals.sql <<<<<<<<<<<<<<<<
-- ============================================================================
-- Hearth Migration 0006: Safe Interest-Matched Live Lounge & Audit Parity
-- Adds `find_matching_rooms()` — Hearth's safe, moderated alternative to
-- Omegle's interest-tag matchmaking queue (zero anonymous stranger roulette).
-- Also enforces guidelines acceptance when accepting community/room invites.
-- ============================================================================

-- 1. Safe Interest-Matched Live Room Discovery RPC
-- Ranks active, unlocked, non-full live rooms across discoverable or joined
-- communities by shared interest tags, language match, membership, and activity.
-- Strictly excludes:
--   - ended or locked rooms
--   - archived communities
--   - communities where caller is banned
--   - rooms whose host has a bidirectional block with caller
--   - rooms where caller was previously removed by a moderator
--   - full rooms (active joined count >= max_participants)
--   - optional p_exclude_room_id (powers one-tap "Next Room" rotation)
CREATE OR REPLACE FUNCTION public.find_matching_rooms(
  p_topic_ids uuid[] DEFAULT NULL,
  p_language text DEFAULT NULL,
  p_exclude_room_id uuid DEFAULT NULL,
  p_limit integer DEFAULT 12
)
RETURNS TABLE (
  room_id uuid,
  room_title text,
  room_description text,
  community_id uuid,
  community_slug citext,
  community_name text,
  community_visibility public.community_visibility,
  primary_language text,
  cover_url text,
  host_id uuid,
  max_participants integer,
  active_participants bigint,
  is_member boolean,
  matched_topics text[],
  match_score integer,
  started_at timestamptz
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_safe_limit integer := LEAST(GREATEST(COALESCE(p_limit, 12), 1), 30);
  v_filter_topics uuid[];
  v_lang text := NULLIF(lower(btrim(COALESCE(p_language, ''))), '');
BEGIN
  IF v_uid IS NULL OR NOT public.is_account_active(v_uid) THEN
    RAISE EXCEPTION 'Authentication and active account required.'
      USING ERRCODE = '42501';
  END IF;

  -- If caller did not pass explicit topics, fall back to their saved interests
  IF p_topic_ids IS NOT NULL AND cardinality(p_topic_ids) > 0 THEN
    v_filter_topics := p_topic_ids;
  ELSE
    SELECT COALESCE(array_agg(ui.topic_id), ARRAY[]::uuid[])
    INTO v_filter_topics
    FROM public.user_interests ui
    WHERE ui.user_id = v_uid;
  END IF;

  RETURN QUERY
  WITH room_stats AS (
    SELECT
      r.id AS r_id,
      r.title AS r_title,
      r.description AS r_desc,
      r.community_id AS c_id,
      c.slug AS c_slug,
      c.name AS c_name,
      c.visibility AS c_visibility,
      c.primary_language AS c_lang,
      c.cover_url AS c_cover,
      r.host_id AS r_host_id,
      r.max_participants AS r_max,
      r.started_at AS r_started_at,
      COALESCE(cm.status = 'active', false) AS caller_is_member,
      (
        SELECT count(*)
        FROM public.room_participants rp
        WHERE rp.room_id = r.id
          AND rp.status = 'joined'
          AND rp.left_at IS NULL
      ) AS live_count,
      COALESCE(
        (
          SELECT array_agg(t.name ORDER BY t.name)
          FROM public.community_topics ct
          JOIN public.topics t ON t.id = ct.topic_id
          WHERE ct.community_id = c.id
            AND cardinality(v_filter_topics) > 0
            AND ct.topic_id = ANY(v_filter_topics)
        ),
        ARRAY[]::text[]
      ) AS overlap_topics
    FROM public.rooms r
    JOIN public.communities c ON c.id = r.community_id
    LEFT JOIN public.community_memberships cm
      ON cm.community_id = c.id AND cm.user_id = v_uid
    LEFT JOIN public.room_participants rp_self
      ON rp_self.room_id = r.id AND rp_self.user_id = v_uid
    WHERE r.status = 'live'
      AND r.is_locked = false
      AND c.is_archived = false
      AND (p_exclude_room_id IS NULL OR r.id <> p_exclude_room_id)
      -- Exclude communities where user is banned
      AND cm.status IS DISTINCT FROM 'banned'::public.membership_status
      -- Must be an active member OR community must be public (never expose private/invite-only rooms)
      AND (
        COALESCE(cm.status = 'active', false)
        OR c.visibility = 'public'
      )
      -- Never show rooms where caller was removed by moderator
      AND COALESCE(rp_self.status, 'none') <> 'removed'
      -- Bidirectional host block suppression
      AND (r.host_id IS NULL OR NOT public.is_blocked(v_uid, r.host_id))
  )
  SELECT
    rs.r_id,
    rs.r_title,
    rs.r_desc,
    rs.c_id,
    rs.c_slug,
    rs.c_name,
    rs.c_visibility,
    rs.c_lang,
    rs.c_cover,
    rs.r_host_id,
    rs.r_max,
    rs.live_count,
    rs.caller_is_member,
    rs.overlap_topics,
    (
      (cardinality(rs.overlap_topics) * 3)
      + (CASE WHEN v_lang IS NOT NULL AND lower(rs.c_lang) = v_lang THEN 2 ELSE 0 END)
      + (CASE WHEN rs.caller_is_member THEN 2 ELSE 0 END)
      + (CASE WHEN rs.live_count > 0 THEN 1 ELSE 0 END)
    )::integer AS score,
    rs.r_started_at
  FROM room_stats rs
  WHERE rs.live_count < rs.r_max
  ORDER BY
    score DESC,
    rs.live_count DESC,
    rs.r_started_at DESC NULLS LAST
  LIMIT v_safe_limit;
END;
$$;

REVOKE ALL ON FUNCTION public.find_matching_rooms(uuid[], text, uuid, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.find_matching_rooms(uuid[], text, uuid, integer) TO authenticated;

-- 2. Residual fix: enforce current guidelines acknowledgement before accepting
-- community or room invitations (parity with messaging RLS & livekit-token).
CREATE OR REPLACE FUNCTION public.respond_invitation(
  p_invitation_id uuid,
  p_decision text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_decision text := lower(btrim(COALESCE(p_decision, '')));
  v_inv public.invitations%ROWTYPE;
  v_room public.rooms%ROWTYPE;
  v_new_status public.invitation_status;
  v_guidelines_ver text;
  v_connection_id uuid;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;
  IF NOT public.is_account_active(v_uid) THEN
    RAISE EXCEPTION 'Account is not active' USING ERRCODE = '42501';
  END IF;
  IF v_decision NOT IN ('accept', 'decline', 'revoke') THEN
    RAISE EXCEPTION 'Invalid decision; expected accept, decline, or revoke'
      USING ERRCODE = '22023';
  END IF;

  SELECT * INTO v_inv
  FROM public.invitations
  WHERE id = p_invitation_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Invitation not found' USING ERRCODE = 'P0002';
  END IF;

  IF v_decision IN ('accept', 'decline') AND v_inv.invitee_id <> v_uid THEN
    RAISE EXCEPTION 'Only the invitee may accept or decline an invitation'
      USING ERRCODE = '42501';
  END IF;
  IF v_decision = 'revoke' AND v_inv.inviter_id <> v_uid THEN
    RAISE EXCEPTION 'Only the inviter may revoke an invitation'
      USING ERRCODE = '42501';
  END IF;

  IF v_inv.status <> 'pending' THEN
    RAISE EXCEPTION 'Invitation is no longer pending (status: %)', v_inv.status
      USING ERRCODE = '22023';
  END IF;

  IF v_inv.expires_at <= now() THEN
    UPDATE public.invitations
    SET status = 'expired',
        responded_at = now(),
        updated_at = now()
    WHERE id = v_inv.id;
    RAISE EXCEPTION 'Invitation has expired' USING ERRCODE = '22023';
  END IF;

  IF v_decision = 'accept' THEN
    IF public.is_blocked(v_inv.inviter_id, v_inv.invitee_id) THEN
      UPDATE public.invitations
      SET status = 'revoked',
          responded_at = now(),
          updated_at = now()
      WHERE id = v_inv.id;
      RAISE EXCEPTION 'Invitation cannot be accepted due to a block' USING ERRCODE = '42501';
    END IF;

    IF v_inv.type IN ('community', 'room') AND NOT public.has_accepted_current_guidelines(v_uid) THEN
      RAISE EXCEPTION 'You must accept the current community guidelines before joining'
        USING ERRCODE = '42501';
    END IF;

    IF v_inv.type = 'connection' THEN
      INSERT INTO public.connections (user_a, user_b)
      VALUES (
        LEAST(v_inv.inviter_id, v_inv.invitee_id),
        GREATEST(v_inv.inviter_id, v_inv.invitee_id)
      )
      ON CONFLICT (user_a, user_b) DO NOTHING
      RETURNING id INTO v_connection_id;

    ELSIF v_inv.type = 'community' THEN
      IF public.is_community_banned(v_inv.community_id, v_uid) THEN
        RAISE EXCEPTION 'You are banned from this community' USING ERRCODE = '42501';
      END IF;
      SELECT p.guidelines_accepted_version INTO v_guidelines_ver
      FROM public.profiles p WHERE p.user_id = v_uid;

      INSERT INTO public.community_memberships (
        community_id, user_id, role, status, guidelines_accepted_version, joined_at
      )
      VALUES (
        v_inv.community_id, v_uid, 'member', 'active', v_guidelines_ver, now()
      )
      ON CONFLICT (community_id, user_id) DO UPDATE
        SET status = 'active',
            guidelines_accepted_version = COALESCE(v_guidelines_ver, public.community_memberships.guidelines_accepted_version),
            joined_at = COALESCE(public.community_memberships.joined_at, now()),
            updated_at = now()
        WHERE public.community_memberships.status <> 'banned';

    ELSIF v_inv.type = 'room' THEN
      SELECT * INTO v_room FROM public.rooms WHERE id = v_inv.room_id;
      IF NOT FOUND OR v_room.status = 'ended' THEN
        RAISE EXCEPTION 'Room no longer exists or has ended' USING ERRCODE = 'P0002';
      END IF;
      IF public.is_community_banned(v_room.community_id, v_uid) THEN
        RAISE EXCEPTION 'You are banned from this community' USING ERRCODE = '42501';
      END IF;
      SELECT p.guidelines_accepted_version INTO v_guidelines_ver
      FROM public.profiles p WHERE p.user_id = v_uid;

      INSERT INTO public.community_memberships (
        community_id, user_id, role, status, guidelines_accepted_version, joined_at
      )
      VALUES (
        v_room.community_id, v_uid, 'member', 'active', v_guidelines_ver, now()
      )
      ON CONFLICT (community_id, user_id) DO NOTHING;
    END IF;

    v_new_status := 'accepted';

    INSERT INTO public.notifications (user_id, type, title, body, data)
    VALUES (
      v_inv.inviter_id,
      'invite_accepted',
      'Invitation accepted',
      'Your invitation was accepted.',
      jsonb_build_object(
        'invitation_id', v_inv.id,
        'type', v_inv.type,
        'invitee_id', v_inv.invitee_id,
        'community_id', v_inv.community_id,
        'room_id', v_inv.room_id
      )
    );

  ELSIF v_decision = 'decline' THEN
    v_new_status := 'declined';
  ELSE
    v_new_status := 'revoked';
  END IF;

  UPDATE public.invitations
  SET status = v_new_status,
      responded_at = now(),
      updated_at = now()
  WHERE id = v_inv.id;

  RETURN jsonb_build_object(
    'ok', true,
    'id', v_inv.id,
    'status', v_new_status,
    'type', v_inv.type,
    'connection_id', v_connection_id,
    'community_id', v_inv.community_id,
    'room_id', v_inv.room_id
  );
END;
$$;

REVOKE ALL ON FUNCTION public.respond_invitation(uuid, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.respond_invitation(uuid, text) TO authenticated;


-- >>>>>>>>>>>>>>>> supabase/seed/seed.sql <<<<<<<<<<<<<<<<
-- ============================================================================
-- Hearth Seed Data (Idempotent)
-- Safe to run multiple times without duplicating rows or errors.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 16 Curated Interest Topics across 8 Categories
-- ----------------------------------------------------------------------------
INSERT INTO public.topics (slug, name, category, description, icon, is_active)
VALUES
  -- Arts & Film
  ('independent-film', 'Independent Film', 'Arts & Film', 'Discussions on world cinema, indie directors, and festival picks.', 'film', true),
  ('photography-visual-arts', 'Photography & Visual Arts', 'Arts & Film', 'Composition, analog craft, sketching, and visual storytelling.', 'camera', true),

  -- Science & Tech
  ('open-source-engineering', 'Open Source & Engineering', 'Science & Tech', 'Software craftsmanship, systems thinking, and humane technology.', 'code', true),
  ('astronomy-earth-science', 'Astronomy & Earth Science', 'Science & Tech', 'Stargazing, space exploration, climate science, and natural history.', 'telescope', true),

  -- Languages & Culture
  ('language-exchange', 'Language Exchange', 'Languages & Culture', 'Small-group conversational practice in a welcoming space.', 'languages', true),
  ('world-history-culture', 'World History & Culture', 'Languages & Culture', 'Cultural traditions, folklore, and historical perspectives.', 'globe', true),

  -- Outdoors
  ('hiking-trail-craft', 'Hiking & Trail Craft', 'Outdoors', 'Day hikes, backpacking gear, Leave No Trace, and trail stories.', 'mountain', true),
  ('urban-gardening-nature', 'Urban Gardening & Nature', 'Outdoors', 'Balcony herbs, native pollinators, foraging basics, and birdwatching.', 'sprout', true),

  -- Books & Ideas
  ('contemporary-fiction', 'Contemporary Fiction', 'Books & Ideas', 'Thoughtful book club chats on novels, short stories, and essays.', 'book-open', true),
  ('philosophy-ethics', 'Philosophy & Ethics', 'Books & Ideas', 'Curious, respectful dialogue on everyday ethics and classic ideas.', 'compass', true),

  -- Food & Craft
  ('home-cooking-baking', 'Home Cooking & Baking', 'Food & Craft', 'Sourdough, regional recipes, fermentation, and kitchen tips.', 'chef-hat', true),
  ('woodworking-makers', 'Woodworking & Makers', 'Food & Craft', 'Hand tools, ceramics, fiber arts, and making things to last.', 'hammer', true),

  -- Wellness
  ('mindfulness-reflection', 'Mindfulness & Reflection', 'Wellness', 'Calm check-ins, journaling habits, and restorative routines.', 'heart', true),
  ('movement-everyday-fitness', 'Movement & Everyday Fitness', 'Wellness', 'Running, mobility, climbing, and sustainable active living.', 'activity', true),

  -- Music
  ('acoustic-songwriting', 'Acoustic & Songwriting', 'Music', 'Unplugged sessions, lyric workshops, and instrument chat.', 'guitar', true),
  ('vinyl-music-discovery', 'Vinyl & Music Discovery', 'Music', 'Album listening clubs, jazz, ambient, and global soundscapes.', 'music', true)
ON CONFLICT (slug) DO UPDATE
  SET name = EXCLUDED.name,
      category = EXCLUDED.category,
      description = EXCLUDED.description,
      icon = EXCLUDED.icon,
      is_active = EXCLUDED.is_active,
      updated_at = now();

-- ----------------------------------------------------------------------------
-- Current Platform Guidelines (v1.0.0)
-- ----------------------------------------------------------------------------
-- Ensure no conflicting current version exists before upserting v1.0.0
UPDATE public.guidelines_documents
SET is_current = false,
    updated_at = now()
WHERE version <> '1.0.0'
  AND is_current = true;

INSERT INTO public.guidelines_documents (version, title, body_markdown, published_at, is_current)
VALUES (
  '1.0.0',
  'Hearth Community Guidelines',
  E'## Welcome to Hearth\n\nHearth is a calm, consent-first space for interest-based conversation. By participating in communities and live rooms, you agree to uphold these core standards:\n\n1. **Respect & Kindness:** Treat every member with dignity. Harassment, hate speech, intimidation, personal attacks, and persistent unwanted contact are strictly prohibited.\n2. **Zero Tolerance for Unsolicited Exposure or Explicit Content:** Live video rooms and community spaces must remain safe for everyone. Non-consensual sexual content, nudity, or graphic violence will result in immediate removal and permanent suspension.\n3. **Privacy & Consent First:** Do not record, screenshot, or redistribute conversations or another member''s likeness without explicit permission from everyone involved. Respect each member''s invitation and privacy settings.\n4. **Stay Authentic & On-Topic:** Impersonation, spam, scams, and disruptive behavior undermine community trust. Keep rooms focused on shared interests and follow host moderation.\n5. **Moderation & Reporting:** Community hosts and platform moderators may mute, remove, or ban participants to keep spaces welcoming. If you witness harmful behavior, use the in-app Report button or block the user immediately — blocks take effect instantly in both directions.\n\nThank you for helping keep Hearth warm, safe, and welcoming.',
  now(),
  true
)
ON CONFLICT (version) DO UPDATE
  SET title = EXCLUDED.title,
      body_markdown = EXCLUDED.body_markdown,
      is_current = true,
      updated_at = now();


-- >>>>>>>>>>>>>>>> supabase/storage_setup.sql <<<<<<<<<<<<<<<<
-- ============================================================================
-- Hearth — Supabase Storage Buckets & RLS Policies
-- Run in Supabase Dashboard -> SQL Editor AFTER migrations 0001-0006.
-- (Included automatically at the end of supabase/full_setup.sql.)
-- ============================================================================

-- 1. Create public-read buckets with strict file size & MIME limits
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES
  (
    'avatars',
    'avatars',
    true,
    2097152, -- 2 MB
    ARRAY['image/jpeg', 'image/png', 'image/webp']
  ),
  (
    'community-covers',
    'community-covers',
    true,
    4194304, -- 4 MB
    ARRAY['image/jpeg', 'image/png', 'image/webp']
  )
ON CONFLICT (id) DO UPDATE
SET
  public = EXCLUDED.public,
  file_size_limit = EXCLUDED.file_size_limit,
  allowed_mime_types = EXCLUDED.allowed_mime_types;

-- 2. Reset policies idempotently
DROP POLICY IF EXISTS "avatars_public_read" ON storage.objects;
DROP POLICY IF EXISTS "avatars_owner_insert" ON storage.objects;
DROP POLICY IF EXISTS "avatars_owner_update" ON storage.objects;
DROP POLICY IF EXISTS "avatars_owner_delete" ON storage.objects;

DROP POLICY IF EXISTS "community_covers_public_read" ON storage.objects;
DROP POLICY IF EXISTS "community_covers_mod_insert" ON storage.objects;
DROP POLICY IF EXISTS "community_covers_mod_update" ON storage.objects;
DROP POLICY IF EXISTS "community_covers_mod_delete" ON storage.objects;

-- 3. Avatars bucket policies (users manage only their own <auth.uid()>/... path)
CREATE POLICY "avatars_public_read"
  ON storage.objects FOR SELECT
  USING (bucket_id = 'avatars');

CREATE POLICY "avatars_owner_insert"
  ON storage.objects FOR INSERT
  TO authenticated
  WITH CHECK (
    bucket_id = 'avatars'
    AND (storage.foldername(name))[1] = auth.uid()::text
  );

CREATE POLICY "avatars_owner_update"
  ON storage.objects FOR UPDATE
  TO authenticated
  USING (
    bucket_id = 'avatars'
    AND (storage.foldername(name))[1] = auth.uid()::text
  )
  WITH CHECK (
    bucket_id = 'avatars'
    AND (storage.foldername(name))[1] = auth.uid()::text
  );

CREATE POLICY "avatars_owner_delete"
  ON storage.objects FOR DELETE
  TO authenticated
  USING (
    bucket_id = 'avatars'
    AND (storage.foldername(name))[1] = auth.uid()::text
  );

-- 4. Community covers bucket policies (<community_id>/... managed by community mods/admins)
CREATE POLICY "community_covers_public_read"
  ON storage.objects FOR SELECT
  USING (bucket_id = 'community-covers');

CREATE POLICY "community_covers_mod_insert"
  ON storage.objects FOR INSERT
  TO authenticated
  WITH CHECK (
    bucket_id = 'community-covers'
    AND (storage.foldername(name))[1] ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    AND (
      public.is_community_moderator(((storage.foldername(name))[1])::uuid, auth.uid())
      OR public.is_platform_admin()
    )
  );

CREATE POLICY "community_covers_mod_update"
  ON storage.objects FOR UPDATE
  TO authenticated
  USING (
    bucket_id = 'community-covers'
    AND (storage.foldername(name))[1] ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    AND (
      public.is_community_moderator(((storage.foldername(name))[1])::uuid, auth.uid())
      OR public.is_platform_admin()
    )
  )
  WITH CHECK (
    bucket_id = 'community-covers'
    AND (storage.foldername(name))[1] ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    AND (
      public.is_community_moderator(((storage.foldername(name))[1])::uuid, auth.uid())
      OR public.is_platform_admin()
    )
  );

CREATE POLICY "community_covers_mod_delete"
  ON storage.objects FOR DELETE
  TO authenticated
  USING (
    bucket_id = 'community-covers'
    AND (storage.foldername(name))[1] ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    AND (
      public.is_community_moderator(((storage.foldername(name))[1])::uuid, auth.uid())
      OR public.is_platform_admin()
    )
  );

