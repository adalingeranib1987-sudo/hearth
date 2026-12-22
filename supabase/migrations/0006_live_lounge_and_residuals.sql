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
