-- ============================================================================
-- Hearth Automated Database Test Suite (Schema, Triggers, RLS, & RPCs)
-- Runs against a real PostgreSQL 16 database with mock `auth` schema fixture.
-- Raises an EXCEPTION on any failed assertion and prints PASS lines otherwise.
-- ============================================================================

\set ON_ERROR_STOP on

CREATE OR REPLACE FUNCTION pg_temp.assert_true(p_cond boolean, p_label text)
RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_cond IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'ASSERTION FAILED: %', p_label;
  END IF;
  RAISE NOTICE 'PASS: %', p_label;
END;
$$;

CREATE OR REPLACE FUNCTION pg_temp.set_actor(p_uid uuid, p_role text DEFAULT 'authenticated')
RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  PERFORM set_config('request.jwt.claim.sub', COALESCE(p_uid::text, ''), false);
  PERFORM set_config('request.jwt.claim.role', p_role, false);
END;
$$;

DO $$
DECLARE
  v_table_count integer;
  v_rls_count integer;
  v_unprotected text;
  v_secdef_missing_sp text;

  u_alice uuid := '11111111-1111-4111-8111-111111111111';
  u_bob   uuid := '22222222-2222-4222-8222-222222222222';
  u_carol uuid := '33333333-3333-4333-8333-333333333333';
  u_mod   uuid := '44444444-4444-4444-8444-444444444444';
  u_admin uuid := '55555555-5555-4555-8555-555555555555';

  v_topic_film uuid;
  v_topic_code uuid;
  v_pub_comm uuid;
  v_req_comm uuid;
  v_priv_comm uuid;
  v_room_priv uuid;
  v_room_pub uuid;
  v_msg_alice uuid;
  v_msg_bob uuid;
  v_inv_conn uuid;
  v_inv_rev uuid;
  v_report_id uuid;
  v_mod_action_id uuid;
  v_res jsonb;
  v_cnt integer;
  v_err_caught boolean;
  v_tmp text;
  v_export jsonb;
  v_rl1 jsonb;
  v_rl2 jsonb;
  v_rl3 jsonb;
  v_rl_reset jsonb;
  v_user_a uuid;
  v_user_b uuid;
  i integer;
BEGIN
  RAISE NOTICE '--- Starting Hearth DB Verification Suite ---';

  -- ==========================================================================
  -- 1. Schema & RLS Baseline Checks
  -- ==========================================================================
  SELECT count(*) INTO v_table_count
  FROM pg_class c
  JOIN pg_namespace n ON n.oid = c.relnamespace
  WHERE n.nspname = 'public' AND c.relkind = 'r';

  SELECT count(*) INTO v_rls_count
  FROM pg_class c
  JOIN pg_namespace n ON n.oid = c.relnamespace
  WHERE n.nspname = 'public' AND c.relkind = 'r' AND c.relrowsecurity = true;

  SELECT string_agg(c.relname, ', ') INTO v_unprotected
  FROM pg_class c
  JOIN pg_namespace n ON n.oid = c.relnamespace
  WHERE n.nspname = 'public' AND c.relkind = 'r' AND c.relrowsecurity = false;

  PERFORM pg_temp.assert_true(v_table_count = 20, format('Expected 20 public tables (got %s)', v_table_count));
  PERFORM pg_temp.assert_true(v_rls_count = 20 AND v_unprotected IS NULL,
    format('100%% of public tables have RLS enabled (unprotected: %s)', COALESCE(v_unprotected, 'none')));

  SELECT string_agg(p.proname, ', ') INTO v_secdef_missing_sp
  FROM pg_proc p
  JOIN pg_namespace n ON n.oid = p.pronamespace
  WHERE n.nspname = 'public'
    AND p.prosecdef = true
    AND (
      p.proconfig IS NULL
      OR NOT EXISTS (
        SELECT 1 FROM unnest(p.proconfig) cfg WHERE cfg = 'search_path=public, pg_temp'
      )
    );
  PERFORM pg_temp.assert_true(v_secdef_missing_sp IS NULL,
    format('All SECURITY DEFINER functions set search_path = public, pg_temp (missing: %s)', COALESCE(v_secdef_missing_sp, 'none')));

  -- Seed verification
  SELECT count(*) INTO v_cnt FROM public.topics WHERE is_active = true;
  PERFORM pg_temp.assert_true(v_cnt = 16, format('Seeded 16 active curated topics (got %s)', v_cnt));

  SELECT count(*) INTO v_cnt FROM public.guidelines_documents WHERE is_current = true AND version = '1.0.0';
  PERFORM pg_temp.assert_true(v_cnt = 1, 'Seeded single current guidelines v1.0.0');

  SELECT id INTO v_topic_film FROM public.topics WHERE slug = 'independent-film';
  SELECT id INTO v_topic_code FROM public.topics WHERE slug = 'open-source-engineering';

  -- ==========================================================================
  -- 2. Auth User Provisioning Trigger Tests
  -- ==========================================================================
  INSERT INTO auth.users (id, email, raw_user_meta_data)
  VALUES
    (u_alice, 'alice@hearth.test', '{"display_name":"Alice"}'::jsonb),
    (u_bob,   'bob@hearth.test',   '{"full_name":"Bob Reader"}'::jsonb),
    (u_carol, 'carol@hearth.test', '{}'::jsonb),
    (u_mod,   'mod@hearth.test',   '{"display_name":"Maya Mod"}'::jsonb),
    (u_admin, 'admin@hearth.test', '{"display_name":"Arun Admin"}'::jsonb);

  SELECT count(*) INTO v_cnt FROM public.users WHERE id IN (u_alice, u_bob, u_carol, u_mod, u_admin);
  PERFORM pg_temp.assert_true(v_cnt = 5, 'on_auth_user_created populated public.users for 5 users');

  SELECT count(*) INTO v_cnt FROM public.profiles WHERE user_id IN (u_alice, u_bob, u_carol, u_mod, u_admin);
  PERFORM pg_temp.assert_true(v_cnt = 5, 'on_auth_user_created populated public.profiles for 5 users');

  SELECT count(*) INTO v_cnt FROM public.user_privacy_settings WHERE user_id IN (u_alice, u_bob, u_carol, u_mod, u_admin);
  PERFORM pg_temp.assert_true(v_cnt = 5, 'on_auth_user_created populated public.user_privacy_settings for 5 users');

  SELECT display_name INTO v_tmp FROM public.profiles WHERE user_id = u_carol;
  PERFORM pg_temp.assert_true(v_tmp = 'carol', format('Fallback display_name derived from email prefix (got %s)', v_tmp));

  -- Promote mod & admin as owner
  UPDATE public.users SET platform_role = 'platform_moderator' WHERE id = u_mod;
  UPDATE public.users SET platform_role = 'platform_admin' WHERE id = u_admin;

  -- ==========================================================================
  -- 3. Self-Role Escalation & Tampering Prevention
  -- ==========================================================================
  PERFORM pg_temp.set_actor(u_alice, 'authenticated');
  SET LOCAL ROLE authenticated;

  v_err_caught := false;
  BEGIN
    UPDATE public.users SET platform_role = 'platform_admin' WHERE id = u_alice;
  EXCEPTION WHEN insufficient_privilege THEN
    v_err_caught := true;
  END;
  PERFORM pg_temp.assert_true(v_err_caught, 'User cannot escalate own platform_role');

  v_err_caught := false;
  BEGIN
    UPDATE public.users SET account_status = 'suspended' WHERE id = u_alice;
  EXCEPTION WHEN insufficient_privilege THEN
    v_err_caught := true;
  END;
  PERFORM pg_temp.assert_true(v_err_caught, 'User cannot alter own account_status');

  v_err_caught := false;
  BEGIN
    UPDATE public.profiles
    SET guidelines_accepted_version = '1.0.0', guidelines_accepted_at = now()
    WHERE user_id = u_alice;
  EXCEPTION WHEN insufficient_privilege THEN
    v_err_caught := true;
  END;
  PERFORM pg_temp.assert_true(v_err_caught, 'User cannot directly forge guidelines_accepted_version');

  v_err_caught := false;
  BEGIN
    PERFORM public.create_community_with_topics('Too Soon', 'too-soon', 'desc', 'en', 'public', '', 10, ARRAY[v_topic_film]);
  EXCEPTION WHEN insufficient_privilege THEN
    v_err_caught := true;
  END;
  PERFORM pg_temp.assert_true(v_err_caught, 'Cannot create community before accepting guidelines');

  -- Cannot access check_rate_limit directly as authenticated
  v_err_caught := false;
  BEGIN
    PERFORM public.check_rate_limit('client_probe', 5, 60);
  EXCEPTION WHEN insufficient_privilege THEN
    v_err_caught := true;
  END;
  PERFORM pg_temp.assert_true(v_err_caught, 'authenticated cannot invoke check_rate_limit directly');

  -- Cannot read rate_limit_buckets directly as authenticated
  v_err_caught := false;
  BEGIN
    PERFORM count(*) FROM public.rate_limit_buckets;
  EXCEPTION WHEN insufficient_privilege THEN
    v_err_caught := true;
  END;
  PERFORM pg_temp.assert_true(v_err_caught, 'authenticated cannot read rate_limit_buckets directly');

  RESET ROLE;

  -- ==========================================================================
  -- 4. Guidelines Acceptance RPC
  -- ==========================================================================
  PERFORM pg_temp.set_actor(u_alice, 'authenticated');
  SET LOCAL ROLE authenticated;

  v_err_caught := false;
  BEGIN
    PERFORM public.accept_guidelines('9.9.9');
  EXCEPTION WHEN invalid_parameter_value THEN
    v_err_caught := true;
  END;
  PERFORM pg_temp.assert_true(v_err_caught, 'accept_guidelines rejects mismatched version');

  v_res := public.accept_guidelines('1.0.0');
  PERFORM pg_temp.assert_true((v_res ->> 'ok')::boolean = true AND (v_res ->> 'version') = '1.0.0',
    'Alice accepted guidelines v1.0.0');

  RESET ROLE;

  FOR i IN 1..3 LOOP
    IF i = 1 THEN PERFORM pg_temp.set_actor(u_bob, 'authenticated');
    ELSIF i = 2 THEN PERFORM pg_temp.set_actor(u_carol, 'authenticated');
    ELSE PERFORM pg_temp.set_actor(u_mod, 'authenticated');
    END IF;
    SET LOCAL ROLE authenticated;
    PERFORM public.accept_guidelines('1.0.0');
    RESET ROLE;
  END LOOP;

  -- ==========================================================================
  -- 5. Community Creation, Discovery & Membership Gating
  -- ==========================================================================
  PERFORM pg_temp.set_actor(u_alice, 'authenticated');
  SET LOCAL ROLE authenticated;

  v_res := public.create_community_with_topics(
    'Indie Cinema Club', 'indie-cinema-club', 'Weekly chats on world cinema and festivals',
    'en', 'public', 'Be kind and spoiler-tag.', 12, ARRAY[v_topic_film]
  );
  v_pub_comm := (v_res ->> 'id')::uuid;

  v_res := public.create_community_with_topics(
    'Systems Builders', 'systems-builders', 'Distributed systems and Rust craft',
    'en', 'request_to_join', 'Respectful engineering debate.', 10, ARRAY[v_topic_code]
  );
  v_req_comm := (v_res ->> 'id')::uuid;

  v_res := public.create_community_with_topics(
    'Secret Film Vault', 'secret-film-vault', 'Private directors circle',
    'en', 'invite_only', 'Chatham House rule.', 8, ARRAY[v_topic_film]
  );
  v_priv_comm := (v_res ->> 'id')::uuid;

  SELECT count(*) INTO v_cnt
  FROM public.community_memberships
  WHERE user_id = u_alice AND role = 'owner' AND status = 'active'
    AND community_id IN (v_pub_comm, v_req_comm, v_priv_comm);
  PERFORM pg_temp.assert_true(v_cnt = 3, 'Creator automatically receives active owner membership for all 3 communities');

  INSERT INTO public.rooms (community_id, host_id, title, livekit_room_name, status)
  VALUES (v_priv_comm, u_alice, 'Secret Screening Debrief', 'hearth-priv-room-1', 'live')
  RETURNING id INTO v_room_priv;

  INSERT INTO public.rooms (community_id, host_id, title, livekit_room_name, status)
  VALUES (v_pub_comm, u_alice, 'Cannes Watch Party', 'hearth-pub-room-1', 'live')
  RETURNING id INTO v_room_pub;

  INSERT INTO public.messages (community_id, room_id, author_id, body)
  VALUES (v_priv_comm, v_room_priv, u_alice, 'Private room secret note');

  INSERT INTO public.messages (community_id, room_id, author_id, body)
  VALUES (v_pub_comm, v_room_pub, u_alice, 'Hello from Alice in public room')
  RETURNING id INTO v_msg_alice;

  RESET ROLE;

  -- Seed room_participants as privileged owner
  INSERT INTO public.room_participants (room_id, user_id, role, status)
  VALUES
    (v_room_priv, u_alice, 'host', 'joined'),
    (v_room_pub,  u_alice, 'host', 'joined');

  -- Bob tests discovery & non-member isolation
  PERFORM pg_temp.set_actor(u_bob, 'authenticated');
  SET LOCAL ROLE authenticated;

  SELECT count(*) INTO v_cnt FROM public.discover_communities(NULL, 'en', NULL, 20, 0);
  PERFORM pg_temp.assert_true(v_cnt = 2, format('discover_communities returns 2 discoverable communities (got %s)', v_cnt));

  SELECT count(*) INTO v_cnt FROM public.discover_communities('cinema', 'en', v_topic_film, 20, 0);
  PERFORM pg_temp.assert_true(v_cnt = 1, 'discover_communities filters by query + language + topic');

  SELECT count(*) INTO v_cnt FROM public.communities WHERE id = v_priv_comm;
  PERFORM pg_temp.assert_true(v_cnt = 0, 'Non-member cannot read invite_only community');

  SELECT count(*) INTO v_cnt FROM public.rooms WHERE id = v_room_priv;
  PERFORM pg_temp.assert_true(v_cnt = 0, 'Non-member cannot read private community room');

  SELECT count(*) INTO v_cnt FROM public.room_participants WHERE room_id = v_room_priv;
  PERFORM pg_temp.assert_true(v_cnt = 0, 'Non-member cannot read private room participants');

  SELECT count(*) INTO v_cnt FROM public.messages WHERE community_id = v_priv_comm;
  PERFORM pg_temp.assert_true(v_cnt = 0, 'Non-member cannot read private community messages');

  -- Join public -> active; join request_to_join -> pending; join invite_only -> rejected
  v_res := public.join_community(v_pub_comm);
  PERFORM pg_temp.assert_true((v_res ->> 'status') = 'active', 'Joining public community returns active');

  v_res := public.join_community(v_req_comm);
  PERFORM pg_temp.assert_true((v_res ->> 'status') = 'pending', 'Joining request_to_join community returns pending');

  v_err_caught := false;
  BEGIN
    PERFORM public.join_community(v_priv_comm);
  EXCEPTION WHEN insufficient_privilege THEN
    v_err_caught := true;
  END;
  PERFORM pg_temp.assert_true(v_err_caught, 'Cannot self-join invite_only community');

  -- Cross-community room_id injection blocked
  v_err_caught := false;
  BEGIN
    INSERT INTO public.messages (community_id, room_id, author_id, body)
    VALUES (v_pub_comm, v_room_priv, u_bob, 'Spoofed cross-community message');
  EXCEPTION WHEN check_violation OR insufficient_privilege THEN
    v_err_caught := true;
  END;
  PERFORM pg_temp.assert_true(v_err_caught, 'Cross-community room_id injection blocked by RLS');

  -- Bob posts in public room & reads Alice's message/profile
  INSERT INTO public.messages (community_id, room_id, author_id, body)
  VALUES (v_pub_comm, v_room_pub, u_bob, 'Hey Alice, excited for the watch party!')
  RETURNING id INTO v_msg_bob;

  SELECT count(*) INTO v_cnt FROM public.messages WHERE id = v_msg_alice;
  PERFORM pg_temp.assert_true(v_cnt = 1, 'Active member reads peer message in shared community');

  SELECT count(*) INTO v_cnt FROM public.profiles WHERE user_id = u_alice;
  PERFORM pg_temp.assert_true(v_cnt = 1, 'Shared community member reads Alice profile');

  RESET ROLE;

  -- Carol (not in any community with Alice) cannot see Alice's community_members_only profile
  PERFORM pg_temp.set_actor(u_carol, 'authenticated');
  SET LOCAL ROLE authenticated;

  SELECT count(*) INTO v_cnt FROM public.profiles WHERE user_id = u_alice;
  PERFORM pg_temp.assert_true(v_cnt = 0, 'Unshared user cannot view community_members_only profile');

  SELECT count(*) INTO v_cnt FROM public.room_participants WHERE room_id = v_room_pub;
  PERFORM pg_temp.assert_true(v_cnt = 0, 'Non-member cannot read public room participants');

  RESET ROLE;

  -- Test banned user cannot discover or rejoin public community
  UPDATE public.community_memberships
  SET status = 'banned'
  WHERE community_id = v_req_comm AND user_id = u_bob;

  PERFORM pg_temp.set_actor(u_bob, 'authenticated');
  SET LOCAL ROLE authenticated;

  SELECT count(*) INTO v_cnt FROM public.discover_communities(NULL, 'en', NULL, 20, 0);
  PERFORM pg_temp.assert_true(v_cnt = 1, format('Banned community excluded from discover_communities (got %s)', v_cnt));

  v_err_caught := false;
  BEGIN
    PERFORM public.join_community(v_req_comm);
  EXCEPTION WHEN insufficient_privilege THEN
    v_err_caught := true;
  END;
  PERFORM pg_temp.assert_true(v_err_caught, 'Banned user cannot rejoin community');

  RESET ROLE;

  -- ==========================================================================
  -- 6. Invitations & Canonical Connections
  -- ==========================================================================
  -- Carol has no shared community with Alice -> connection invite denied
  PERFORM pg_temp.set_actor(u_alice, 'authenticated');
  SET LOCAL ROLE authenticated;

  v_err_caught := false;
  BEGIN
    PERFORM public.send_invitation(u_carol, 'connection', NULL, NULL, 'Hi Carol!');
  EXCEPTION WHEN insufficient_privilege THEN
    v_err_caught := true;
  END;
  PERFORM pg_temp.assert_true(v_err_caught, 'send_invitation respects anyone_in_shared_community policy');

  -- Alice and Bob share Indie Cinema Club -> connection invite succeeds
  v_res := public.send_invitation(u_bob, 'connection', NULL, NULL, 'Want to connect?');
  v_inv_conn := (v_res ->> 'id')::uuid;
  PERFORM pg_temp.assert_true((v_res ->> 'status') = 'pending', 'Connection invitation created as pending');

  -- Duplicate pending connection invitation fails
  v_err_caught := false;
  BEGIN
    PERFORM public.send_invitation(u_bob, 'connection', NULL, NULL, 'Duplicate!');
  EXCEPTION WHEN unique_violation THEN
    v_err_caught := true;
  END;
  PERFORM pg_temp.assert_true(v_err_caught, 'Duplicate pending connection invitation rejected');

  -- Alice sends community invite to Bob for Secret Film Vault, then revokes it
  v_res := public.send_invitation(u_bob, 'community', v_priv_comm, NULL, 'Welcome to the vault');
  v_inv_rev := (v_res ->> 'id')::uuid;
  v_res := public.respond_invitation(v_inv_rev, 'revoke');
  PERFORM pg_temp.assert_true((v_res ->> 'status') = 'revoked', 'Inviter can revoke pending invitation');

  -- Alice cannot accept her own sent invitation
  v_err_caught := false;
  BEGIN
    PERFORM public.respond_invitation(v_inv_conn, 'accept');
  EXCEPTION WHEN insufficient_privilege THEN
    v_err_caught := true;
  END;
  PERFORM pg_temp.assert_true(v_err_caught, 'Inviter cannot accept own invitation');

  RESET ROLE;

  -- Carol cannot read Alice->Bob invitation
  PERFORM pg_temp.set_actor(u_carol, 'authenticated');
  SET LOCAL ROLE authenticated;

  SELECT count(*) INTO v_cnt FROM public.invitations WHERE id = v_inv_conn;
  PERFORM pg_temp.assert_true(v_cnt = 0, 'Third party cannot read private invitation');

  RESET ROLE;

  -- Bob accepts connection invite -> creates canonical (user_a < user_b) row
  PERFORM pg_temp.set_actor(u_bob, 'authenticated');
  SET LOCAL ROLE authenticated;

  v_res := public.respond_invitation(v_inv_conn, 'accept');
  PERFORM pg_temp.assert_true((v_res ->> 'status') = 'accepted' AND (v_res ->> 'connection_id') IS NOT NULL,
    'Bob accepted connection invite and created connection');

  -- Re-accepting revoked or already accepted invitation fails
  v_err_caught := false;
  BEGIN
    PERFORM public.respond_invitation(v_inv_rev, 'accept');
  EXCEPTION WHEN invalid_parameter_value THEN
    v_err_caught := true;
  END;
  PERFORM pg_temp.assert_true(v_err_caught, 'Cannot accept revoked invitation');

  SELECT user_a, user_b INTO v_user_a, v_user_b
  FROM public.connections
  WHERE id = (v_res ->> 'connection_id')::uuid;
  PERFORM pg_temp.assert_true(v_user_a = LEAST(u_alice, u_bob) AND v_user_b = GREATEST(u_alice, u_bob) AND v_user_a < v_user_b,
    'Connection pair stored in canonical order (user_a < user_b)');

  RESET ROLE;

  -- ==========================================================================
  -- 7. Bidirectional Block Enforcement
  -- ==========================================================================
  PERFORM pg_temp.set_actor(u_alice, 'authenticated');
  SET LOCAL ROLE authenticated;

  INSERT INTO public.blocks (blocker_id, blocked_id, reason)
  VALUES (u_alice, u_bob, 'Need space');

  -- Alice can no longer see Bob's messages or profile
  SELECT count(*) INTO v_cnt FROM public.messages WHERE id = v_msg_bob;
  PERFORM pg_temp.assert_true(v_cnt = 0, 'Blocker cannot see blocked user messages');

  SELECT count(*) INTO v_cnt FROM public.profiles WHERE user_id = u_bob;
  PERFORM pg_temp.assert_true(v_cnt = 0, 'Blocker cannot see blocked user profile');

  -- Connection was automatically cleaned up by trg_blocks_cleanup_relations
  SELECT count(*) INTO v_cnt
  FROM public.connections
  WHERE user_a = LEAST(u_alice, u_bob) AND user_b = GREATEST(u_alice, u_bob);
  PERFORM pg_temp.assert_true(v_cnt = 0, 'Block trigger removed existing connection pair');

  RESET ROLE;

  -- Bob (the blocked user) also cannot see Alice's messages, profile, or Alice's block row, and cannot invite Alice
  PERFORM pg_temp.set_actor(u_bob, 'authenticated');
  SET LOCAL ROLE authenticated;

  SELECT count(*) INTO v_cnt FROM public.blocks WHERE blocker_id = u_alice;
  PERFORM pg_temp.assert_true(v_cnt = 0, 'Blocked user cannot read blocker blocks row');

  SELECT count(*) INTO v_cnt FROM public.messages WHERE id = v_msg_alice;
  PERFORM pg_temp.assert_true(v_cnt = 0, 'Blocked user cannot see blocker messages');

  SELECT count(*) INTO v_cnt FROM public.profiles WHERE user_id = u_alice;
  PERFORM pg_temp.assert_true(v_cnt = 0, 'Blocked user cannot see blocker profile');

  v_err_caught := false;
  BEGIN
    PERFORM public.send_invitation(u_alice, 'connection', NULL, NULL, 'Still trying');
  EXCEPTION WHEN insufficient_privilege THEN
    v_err_caught := true;
  END;
  PERFORM pg_temp.assert_true(v_err_caught, 'Blocked user cannot send invitation to blocker');

  RESET ROLE;

  -- ==========================================================================
  -- 8. Reporting & Moderator Scoping + Rate Limiting
  -- ==========================================================================
  PERFORM pg_temp.set_actor(u_bob, 'authenticated');
  SET LOCAL ROLE authenticated;

  v_res := public.submit_report('message', v_msg_alice, 'Harassment', 'Test report details');
  v_report_id := (v_res ->> 'id')::uuid;
  PERFORM pg_temp.assert_true(v_report_id IS NOT NULL AND (v_res ->> 'status') = 'open',
    'Bob submitted report via submit_report RPC');

  -- Bob sees own report
  SELECT count(*) INTO v_cnt FROM public.reports WHERE id = v_report_id;
  PERFORM pg_temp.assert_true(v_cnt = 1, 'Reporter can read own report');

  RESET ROLE;

  -- Alice (unrelated user) cannot read Bob's report
  PERFORM pg_temp.set_actor(u_alice, 'authenticated');
  SET LOCAL ROLE authenticated;

  SELECT count(*) INTO v_cnt FROM public.reports WHERE id = v_report_id;
  PERFORM pg_temp.assert_true(v_cnt = 0, 'Other regular user cannot read another user report');

  RESET ROLE;

  -- Platform moderator CAN read all reports
  PERFORM pg_temp.set_actor(u_mod, 'authenticated');
  SET LOCAL ROLE authenticated;

  SELECT count(*) INTO v_cnt FROM public.reports WHERE id = v_report_id;
  PERFORM pg_temp.assert_true(v_cnt = 1, 'Platform moderator can read submitted reports');

  RESET ROLE;

  -- Test submit_report rate limit (Bob already submitted 1; submit 9 more -> 10th succeeds, 11th rejected)
  PERFORM pg_temp.set_actor(u_bob, 'authenticated');
  SET LOCAL ROLE authenticated;

  FOR i IN 2..10 LOOP
    PERFORM public.submit_report('community', v_pub_comm, 'Spam test', 'rate limit test ' || i);
  END LOOP;

  v_err_caught := false;
  BEGIN
    PERFORM public.submit_report('community', v_pub_comm, 'Spam 11', 'should fail');
  EXCEPTION WHEN raise_exception THEN
    v_err_caught := true;
  END;
  PERFORM pg_temp.assert_true(v_err_caught, 'submit_report enforces 10/hour rate limit');

  RESET ROLE;

  -- Test check_rate_limit window semantics as service_role
  SET LOCAL ROLE service_role;
  v_rl1 := public.check_rate_limit('test:window', 2, 1);
  v_rl2 := public.check_rate_limit('test:window', 2, 1);
  v_rl3 := public.check_rate_limit('test:window', 2, 1);
  PERFORM pg_temp.assert_true(
    (v_rl1 ->> 'allowed')::boolean = true AND (v_rl1 ->> 'remaining')::integer = 1
    AND (v_rl2 ->> 'allowed')::boolean = true AND (v_rl2 ->> 'remaining')::integer = 0
    AND (v_rl3 ->> 'allowed')::boolean = false AND (v_rl3 ->> 'remaining')::integer = 0,
    'check_rate_limit enforces max_hits and decrements remaining accurately'
  );
  PERFORM pg_sleep(1.1);
  v_rl_reset := public.check_rate_limit('test:window', 2, 1);
  PERFORM pg_temp.assert_true(
    (v_rl_reset ->> 'allowed')::boolean = true AND (v_rl_reset ->> 'count')::integer = 1,
    'check_rate_limit resets bucket after window expires'
  );
  RESET ROLE;

  -- ==========================================================================
  -- 9. Immutable moderation_actions Audit Log
  -- ==========================================================================
  INSERT INTO public.moderation_actions (actor_id, action_type, target_community_id, report_id, reason)
  VALUES (u_mod, 'assign_report', v_pub_comm, v_report_id, 'Taking ownership of report triage')
  RETURNING id INTO v_mod_action_id;

  -- UPDATE must fail even for postgres/owner
  v_err_caught := false;
  BEGIN
    UPDATE public.moderation_actions SET reason = 'Tampered reason' WHERE id = v_mod_action_id;
  EXCEPTION WHEN insufficient_privilege THEN
    v_err_caught := true;
  END;
  PERFORM pg_temp.assert_true(v_err_caught, 'moderation_actions rejects UPDATE (immutable)');

  -- DELETE must fail even for postgres/owner
  v_err_caught := false;
  BEGIN
    DELETE FROM public.moderation_actions WHERE id = v_mod_action_id;
  EXCEPTION WHEN insufficient_privilege THEN
    v_err_caught := true;
  END;
  PERFORM pg_temp.assert_true(v_err_caught, 'moderation_actions rejects DELETE (immutable)');

  -- Regular user cannot insert or read unrelated moderation_actions
  PERFORM pg_temp.set_actor(u_carol, 'authenticated');
  SET LOCAL ROLE authenticated;

  SELECT count(*) INTO v_cnt FROM public.moderation_actions WHERE id = v_mod_action_id;
  PERFORM pg_temp.assert_true(v_cnt = 0, 'Non-moderator cannot read moderation_actions');

  v_err_caught := false;
  BEGIN
    INSERT INTO public.moderation_actions (actor_id, action_type, reason)
    VALUES (u_carol, 'dismiss_report', 'Unauthorized action');
  EXCEPTION WHEN insufficient_privilege THEN
    v_err_caught := true;
  END;
  PERFORM pg_temp.assert_true(v_err_caught, 'Client cannot directly insert moderation_actions');

  RESET ROLE;

  -- Community owner (Alice) CAN read moderation_actions scoped to her community
  PERFORM pg_temp.set_actor(u_alice, 'authenticated');
  SET LOCAL ROLE authenticated;

  SELECT count(*) INTO v_cnt FROM public.moderation_actions WHERE id = v_mod_action_id;
  PERFORM pg_temp.assert_true(v_cnt = 1, 'Community owner can read community-scoped moderation_actions');

  RESET ROLE;

  -- ==========================================================================
  -- 10. export_my_data() Returns Only Caller's Data
  -- ==========================================================================
  PERFORM pg_temp.set_actor(u_alice, 'authenticated');
  SET LOCAL ROLE authenticated;

  v_export := public.export_my_data();
  PERFORM pg_temp.assert_true(
    (v_export -> 'user' ->> 'id')::uuid = u_alice
    AND (v_export -> 'profile' ->> 'display_name') = 'Alice'
    AND jsonb_array_length(v_export -> 'memberships') = 3
    AND jsonb_array_length(v_export -> 'blocks') = 1
    AND NOT (v_export::text LIKE '%bob@hearth.test%')
    AND NOT (v_export::text LIKE '%Spam test%'),
    'export_my_data() returns only caller-scoped snapshot'
  );

  RESET ROLE;

  -- ==========================================================================
  -- 11. Safe Interest-Matched Live Lounge (find_matching_rooms)
  -- ==========================================================================
  -- Ensure public room is live and private room is live
  UPDATE public.rooms SET status = 'live', is_locked = false, started_at = now()
  WHERE id IN (v_room_pub, v_room_priv);

  -- Carol (not in private community) queries matching rooms with v_topic_film
  PERFORM pg_temp.set_actor(u_carol, 'authenticated');
  SET LOCAL ROLE authenticated;

  SELECT count(*) INTO v_cnt
  FROM public.find_matching_rooms(ARRAY[v_topic_film], 'en', NULL, 10)
  WHERE room_id = v_room_priv;
  PERFORM pg_temp.assert_true(v_cnt = 0, 'find_matching_rooms excludes private rooms from non-members');

  -- Exclude parameter powers one-tap "Next Room" rotation
  SELECT count(*) INTO v_cnt
  FROM public.find_matching_rooms(ARRAY[v_topic_film], 'en', v_room_pub, 10)
  WHERE room_id = v_room_pub;
  PERFORM pg_temp.assert_true(v_cnt = 0, 'find_matching_rooms respects p_exclude_room_id rotation');

  RESET ROLE;

  -- Bob is blocked by Alice (host of v_room_pub) -> must NOT see Alice's hosted room in lounge
  PERFORM pg_temp.set_actor(u_bob, 'authenticated');
  SET LOCAL ROLE authenticated;

  SELECT count(*) INTO v_cnt
  FROM public.find_matching_rooms(ARRAY[v_topic_film], 'en', NULL, 10)
  WHERE room_id = v_room_pub;
  PERFORM pg_temp.assert_true(v_cnt = 0, 'find_matching_rooms excludes rooms hosted by blocked users');

  RESET ROLE;

  -- Alice (host, active member) DOES see v_room_pub with positive match_score
  PERFORM pg_temp.set_actor(u_alice, 'authenticated');
  SET LOCAL ROLE authenticated;

  SELECT count(*) INTO v_cnt
  FROM public.find_matching_rooms(ARRAY[v_topic_film], 'en', NULL, 10)
  WHERE room_id = v_room_pub AND match_score >= 3;
  PERFORM pg_temp.assert_true(v_cnt = 1, 'find_matching_rooms returns live matching rooms ranked by interest/language');

  RESET ROLE;

  -- ==========================================================================
  -- 12. respond_invitation() Enforces Current Guidelines Acceptance
  -- ==========================================================================
  INSERT INTO public.invitations (inviter_id, invitee_id, type, community_id, status)
  VALUES (u_alice, u_carol, 'community', v_priv_comm, 'pending')
  RETURNING id INTO v_inv_rev;

  -- Temporarily clear Carol's accepted guidelines version
  UPDATE public.profiles
  SET guidelines_accepted_version = NULL, guidelines_accepted_at = NULL
  WHERE user_id = u_carol;

  PERFORM pg_temp.set_actor(u_carol, 'authenticated');
  SET LOCAL ROLE authenticated;

  v_err_caught := false;
  BEGIN
    PERFORM public.respond_invitation(v_inv_rev, 'accept');
  EXCEPTION WHEN insufficient_privilege THEN
    v_err_caught := true;
  END;
  PERFORM pg_temp.assert_true(v_err_caught, 'respond_invitation blocks community invite accept without guidelines');

  RESET ROLE;

  RAISE NOTICE '--- ALL HEARTH DB ASSERTIONS PASSED ---';
END;
$$;
