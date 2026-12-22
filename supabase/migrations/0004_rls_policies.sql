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
