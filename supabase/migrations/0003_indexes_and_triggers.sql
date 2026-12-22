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
