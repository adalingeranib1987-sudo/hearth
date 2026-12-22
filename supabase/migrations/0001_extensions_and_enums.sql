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
