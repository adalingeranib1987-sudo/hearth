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
