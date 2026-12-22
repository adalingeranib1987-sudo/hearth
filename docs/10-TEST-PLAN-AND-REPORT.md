# Hearth — Security Audit, Cross-Layer Contract Audit & Test Report

**Audit Date:** 2026-12-22  
**Repository:** `/home/antigravity/hearth`  
**Role:** Independent Security Engineer, Moderation/Privacy Reviewer & QA Automation Auditor  
**Environment:** Linux devbox, Node.js `v22.23.5`, PostgreSQL 16 (`postgres:16-alpine` ephemeral container), Flutter/Dart SDK (Linux host — no macOS/Xcode toolchain), no live Supabase / LiveKit Cloud / FCM credentials.

---

## 1. Automated Verification Matrix

| Layer | Command | Status | Exact Result |
| --- | --- | --- | --- |
| Database / Migrations / Seed / RLS | `bash /home/antigravity/hearth/scripts/verify-db.sh` | **PASS** | `63/63` `PASS:` assertions; 20/20 `public` tables with RLS enabled; all `SECURITY DEFINER` functions set `search_path = public, pg_temp`; `seed.sql` idempotent across 2 passes |
| Edge Functions (Syntax / Transpile) | TypeScript `transpileModule` across `supabase/functions/**/*.ts` (`web/node_modules/typescript`) | **PASS** | `13/13` `.ts` files OK, `0` syntax/transpile diagnostics *(Deno runtime not installed in this VM)* |
| Web Typecheck | `cd web && npx tsc --noEmit` | **PASS** | `0` errors |
| Web Unit & API Contract Tests | `cd web && npm test` (Vitest `v3.2.7`) | **PASS** | `5/5` test files passed, `25/25` tests passed (`1.64s`) |
| Web Lint | `cd web && npm run lint` (`next lint`) | **PASS** | `No ESLint warnings or errors` *(advisory: `next lint` deprecation notice for Next.js 16)* |
| Web Production Build | `cd web && npm run build` (Next.js `15.5.31`) | **PASS** | Compiled in `9.1s`; `11/11` static pages generated; all 18 app/API routes + Middleware (`96 kB`) built cleanly |
| Mobile Static Analysis | `cd mobile && flutter analyze` | **PASS** | `No issues found!` (`27.6s`) |
| Mobile Unit & Widget Tests | `cd mobile && flutter test` | **PASS** | `25/25` tests passed (`4s`) |
| Mobile Android APK | Pre-existing artifact check (`ls -lh mobile/build/app/outputs/flutter-apk/`) | **NOT REBUILT POST-FIX** | `app-debug.apk` (`213M`, timestamp `Dec 22 11:03`) exists from pre-audit build; was **not** rebuilt after Dart audit fixes below |

### Breakdown of Automated Test Suites

**PostgreSQL 16 (`supabase/tests/rls_and_schema_tests.sql`) — 63 assertions passed**
- Schema hygiene: 20 `public` tables, 100% RLS enabled, `SECURITY DEFINER` `search_path` pinned, 16 active curated topics, single current guidelines `v1.0.0`.
- Auth trigger: `on_auth_user_created` populates `public.users`, `public.profiles`, `public.user_privacy_settings` with fallback email-prefix `display_name`.
- Privilege & RBAC protection: users cannot escalate `platform_role`, modify `account_status`, forge `guidelines_accepted_version`, call `check_rate_limit()` directly, read `rate_limit_buckets`, or insert/update/delete `moderation_actions`.
- Guidelines & community gates: cannot create community before accepting guidelines; `accept_guidelines` rejects mismatched version; creator becomes active `owner`; `discover_communities` filters query/language/topic and excludes `invite_only` and `banned` communities; self-join blocked on `invite_only` and banned communities.
- Cross-community & privacy isolation: non-members cannot read private communities, rooms, participants, or messages; cross-community `room_id` message injection blocked; `community_members_only` profile visibility enforced.
- Invitations & connections: respects `invitation_policy`, prevents duplicate pending invites and self-accept, allows inviter revoke, hides private invites from third parties, canonicalizes connection pair (`user_a < user_b`).
- Bidirectional blocks: block trigger deletes existing connection; blocker and blocked cannot view each other's messages or profiles or send invitations; blocked user cannot read blocker's `blocks` row.
- Reports & audit logs: `submit_report` enforces 10/hour rate limit; reporter sees own report only; platform moderators read submitted reports; community owner sees community-scoped `moderation_actions`.
- GDPR snapshot: `export_my_data()` returns only caller-scoped data.

**Web Vitest (`web/tests/`) — 25/25 passed**
- `tests/validation.test.ts` (7 tests)
- `tests/errors-and-logger.test.ts` (6 tests)
- `tests/security-and-guards.test.ts` (5 tests)
- `tests/livekit-token.test.ts` (2 tests)
- `tests/api-routes.test.ts` (5 tests — verifies `/api/health` non-leakage, `400 INVALID_INPUT` checks, and honest `503 SUPABASE_UNCONFIGURED` behavior)

**Mobile Flutter (`mobile/test/`) — 25/25 passed**
- `widget_test.dart` (welcome unconfigured banner, guidelines rendering, pre-join lobby mic/camera default OFF, account deletion exact confirmation phrase)
- `api_client_test.dart` (503 unconfigured, 401 unauthorized, Bearer + `apikey` header injection, 403/503 error envelope parsing)
- `theme_test.dart` (light/dark token hex values, WCAG AA contrast, `SharedPreferences` theme persistence)
- `models_test.dart` (domain model JSON parsing & defaults)
- `app_config_test.dart` (environment configuration guards)

---

## 2. Secret Isolation, Fake-Data & Security Audit

### Secret & Key Isolation — **PASS**
Scanned `web/src`, `mobile/lib`, `supabase`, and `.github` for hardcoded JWTs (`eyJ...`), PEM private keys, wildcard CORS (`*`), `dangerouslySetInnerHTML`, `innerHTML`, `outerHTML`, `document.write`, `eval(`, `new Function(`, and client exposure of server secrets.
- **No hardcoded secrets, tokens, or private keys** found in any source file.
- `SUPABASE_SERVICE_ROLE_KEY`, `LIVEKIT_API_SECRET`, and `FCM_PRIVATE_KEY` appear **only** in server-only modules (`web/src/lib/env.ts`, `supabase/functions/_shared/auth.ts`, `livekit.ts`, `fcm.ts`) and non-secret setup/error messages (`auth-guards.ts`, `livekit-server.ts`, `ConfigBanner.tsx`, `rooms/[roomId]/page.tsx`).
- Mobile `AppConfig` accepts only public `--dart-define` values (`SUPABASE_URL`, `SUPABASE_ANON_KEY`, `LIVEKIT_URL`, `API_BASE_URL`, `FIREBASE_ENABLED`).
- `supabase/functions/_shared/cors.ts` explicitly rejects wildcard `*` and enforces strict `ALLOWED_ORIGINS` allowlist on credentialed requests.
- `web/src/lib/security.ts` enforces CSRF `Origin` verification for cookie-authenticated mutations (exempting Bearer JWT calls) and open-redirect sanitization (`sanitizeRedirectPath`).
- `web/next.config.ts` sets `X-Content-Type-Options: nosniff`, `X-Frame-Options: DENY`, `Referrer-Policy: strict-origin-when-cross-origin`, `Permissions-Policy`, and `poweredByHeader: false`.
- `supabase/config.toml` sets `verify_jwt = true` on all 5 Edge Functions, `enable_anonymous_sign_ins = false`, `minimum_password_length = 8`, `enable_confirmations = true`, and `enable_refresh_token_rotation = true`.

### XSS & Unsafe Sinks — **PASS**
- Single `dangerouslySetInnerHTML` occurrence: `web/src/app/layout.tsx:63` (`themeInitScript`), a static hardcoded inline script reading only `localStorage.getItem('hearth-theme')` and comparing against `'light' | 'dark'`. No user input is interpolated.
- Zero occurrences of `innerHTML`, `outerHTML`, `document.write`, `eval(`, or `new Function(`.

### Fake / Placeholder Data & Auth/Video Stubs — **PASS**
- Zero mock users, fake communities, fake chat messages, fake auth bypasses, or simulated LiveKit streams exist in `web/src/`, `mobile/lib/`, or `supabase/functions/`.
- Unconfigured environments fail honestly with `503` (`SUPABASE_UNCONFIGURED`, `LIVEKIT_UNCONFIGURED`, `BACKEND_UNCONFIGURED`) or `pushStatus: "FCM_UNCONFIGURED"`.

### Logging & Privacy — **PASS**
- Both `supabase/functions/_shared/logger.ts` and `web/src/lib/logger.ts` redact sensitive keys (tokens, secrets, passwords, emails, message bodies, reasons, bios, IPs, confirmation phrases) and scrub JWT/Bearer/email/PEM patterns.
- `mobile/lib/core/services/notification_service.dart` never logs FCM registration tokens or push bodies.

---

## 3. Cross-Layer Contract Audit Findings & Remediations Applied

Every mismatch found by comparing `supabase/migrations/0001..0005` against `web/src/`, `mobile/lib/`, and `supabase/functions/` is listed below. All high/medium mismatches were fixed directly and re-verified.

### Fixed in Web (`web/src/`)

| Severity | Location | Mismatch Found | Fix Applied |
| --- | --- | --- | --- |
| **Critical** | `web/src/lib/auth-guards.ts:78` | Queried `profiles` with `.eq("id", authUser.id)`, but `public.profiles` PK is `user_id` — caused `profile` to always resolve `null` and broke `guidelinesAcceptedVersion` enforcement on `/api/livekit/token` | Changed to `.eq("user_id", authUser.id)` |
| **High** | `web/src/app/api/account/delete/route.ts:88,93` | Updated `profiles` with `bio: null` (violates `NOT NULL`) and `.eq("id", userId)` (wrong PK column) | Changed to `bio: ""` and `.eq("user_id", userId)` |
| **High** | `web/src/app/api/rooms/[roomId]/control/route.ts:92-148` | Inserted `moderation_actions.metadata: null` (violates `jsonb NOT NULL DEFAULT '{}'`); allowed `lock_room`/`unlock_room`/`mute_participant`/`remove_participant` on ended rooms; `end_room` set `is_locked: true`; did not audit `lock_room`/`unlock_room` | Changed `metadata` fallback to `{}`; guarded ended rooms (`409 ROOM_ENDED`); synced `status: "locked" | "live"` and `end_room` `is_locked: false`; added audit entries for `lock_room` and `unlock_room` |
| **High** | `web/src/app/api/livekit/token/route.ts:121-225` | Did not check parent `communities.is_archived` or `room.status === "locked"`; allowed moderator-removed users (`status = 'removed'`) to rejoin; always minted `canPublish: true` even when `is_muted_by_mod = true` | Added archived community check, `status === "locked"` check, `status === "removed"` rejoin block, and preserved `is_muted_by_mod` (`canPublish: !isMutedByMod`) |
| **High** | `web/src/app/api/moderation/action/route.ts:219-239`, `web/src/lib/validation.ts:171`, `web/src/app/admin/page.tsx:74,601` | `restore_community` is not a valid `public.moderation_action_type` enum value (audit insert would fail); `archive_community` did not require `platform_admin` (diverged from Edge Function & PRD §2) and did not end active rooms | Enforced `platform_admin` for `archive_community`, ended active rooms on archive, and removed unsupported `restore_community` from API, Zod schema, and Admin UI |
| **High** | `web/src/app/settings/page.tsx`, `web/src/lib/types.ts`, `web/src/lib/validation.ts` | Used wrong `profiles` PK (`id`), nullable `bio`, wrong `user_privacy_settings` column (`notify_messages` instead of `notify_new_messages`), missing `notify_join_approved`, and invalid `blocks_blocked_id_fkey` embed to `profiles` | Aligned `UserProfile` (`user_id`, non-null `bio`), `UserPrivacySettings` (`notify_new_messages`, `notify_join_approved`), `privacySettingsSchema`, `profileUpdateSchema` (max 500, default `""`), Settings queries/toggles, and plain `blocks` select |
| **High** | `web/src/app/auth/page.tsx:116`, `web/src/app/onboarding/page.tsx:62,155` | Queried/updated `public.profiles` using `.eq("id", ...)` instead of `user_id` | Changed all three to `.eq("user_id", ...)` |
| **High** | `web/src/app/communities/[slug]/page.tsx:135,142,181,250,327` | Invalid PostgREST FK hints (`messages_author_id_fkey`, `community_memberships_user_id_fkey` -> `profiles`); `rooms.description: null` (violates `NOT NULL`); `send_invitation` passed `p_community_id` on `type: 'connection'` (violates `invitations_target_consistency_check`) | Replaced FK hints with batch `profiles` lookups by `user_id`; changed room `description` fallback to `""`; passed `p_community_id: null` for `connection` invites |
| **High** | `web/src/app/inbox/page.tsx:47,76-79`, `web/src/app/admin/page.tsx:125,140` | Invalid PostgREST FK hints (`invitations_inviter_id_fkey`, `invitations_invitee_id_fkey`, `reports_reporter_id_fkey`, `moderation_actions_actor_id_fkey` -> `profiles`) and `profiles.in("id", ...)` | Replaced with batch `profiles` lookups using `user_id` |
| **Medium** | `web/src/app/discover/page.tsx:144-149`, `web/src/components/ReportModal.tsx:90` | Expected string return values from `join_community` (`{ status, ... }` JSONB) and `submit_report` (`{ id, ... }` JSONB), causing `ReportModal` to render `[object ` as reference ID | Extracted `data.status` and `data.id` cleanly from JSONB objects |

### Fixed in Mobile (`mobile/lib/`)

| Severity | Location | Mismatch Found | Fix Applied |
| --- | --- | --- | --- |
| **High** | `mobile/lib/core/services/hearth_repository.dart:54,94,568-571` | Queried/updated `profiles` using `id` instead of `user_id` | Changed to `user_id` |
| **High** | `mobile/lib/core/services/hearth_repository.dart:322,413,453,502,636` | Invalid direct PostgREST `profiles(...)` / `profiles!..._fkey(...)` joins (FKs reference `public.users(id)`, not `public.profiles(user_id)`) | Replaced with batch `profiles` lookups by `user_id` for members, messages, and invitations; plain `blocks` query (RLS hides blocked profiles by design) |
| **High** | `mobile/lib/core/models/domain_models.dart:108,190-191,205-206` | `UserProfile.toJson()` wrote `'id'`; `PrivacySettings` used `'notify_invitations'` and `'notify_messages'` instead of DB columns `'notify_invites'` and `'notify_new_messages'`, and omitted `'notify_join_approved'` | Aligned serialization keys to `user_id`, `notify_invites`, `notify_join_approved`, and `notify_new_messages` (retaining read fallback for legacy keys) |
| **Medium** | `mobile/lib/core/services/notification_service.dart:104` | Fallback platform `'other'` violated `push_tokens` CHECK constraint (`'ios'`, `'android'`, `'web'`) | Return early on unsupported platforms; emit `'web'` only when `kIsWeb` |
| **Medium** | `mobile/lib/core/services/hearth_repository.dart:627` | `submitReport()` returned `result?.toString()` on JSONB `{ id, status, created_at }` | Extracted `result['id']?.toString()` when `result is Map` |
| **Low** | `mobile/lib/core/models/domain_models.dart:518` | `LiveKitTokenGrant.fromJson` stringified Map entries in `blockedParticipantWarnings` | Extracted `e['message']` with safe human-readable fallback |

### Fixed in Edge Functions (`supabase/functions/`)

| Severity | Location | Mismatch Found | Fix Applied |
| --- | --- | --- | --- |
| **High** | `supabase/functions/livekit-token/index.ts:245-265` | Queried only `.is("left_at", null)`, allowing a moderator-removed user (`status = 'removed'`, `left_at != null`) to rejoin and overwrite their removed status | Added `priorSelf` lookup by `(room_id, user_id)` and rejected `status === "removed"` for non-privileged callers; preserved `is_muted_by_mod` |
| **Low** | `supabase/functions/send-notification/index.ts:307` | Checked nonexistent `user_privacy_settings` columns `push_enabled` and `push_notifications` | Removed dead checks so only schema columns (`notify_room_live`, `notify_invites`, `notify_join_approved`, `notify_new_messages`) are evaluated |

---

## 4. Residual / Architectural Notes (Not Modified)

1. **`account-delete` cascade vs. comments (`supabase/functions/account-delete/index.ts:160,225` and `web/src/app/api/account/delete/route.ts:81,119`)**: Both call `auth.admin.deleteUser(uid)`. Because `public.users(id)` has `ON DELETE CASCADE` to `auth.users(id)`, and `profiles` / `community_memberships` / `blocks` cascade from `public.users(id)`, deleting the auth user removes those rows completely (strong GDPR erasure) rather than keeping an anonymized profile row or `'banned'` membership row. `moderation_actions`, `reports`, and `messages` retain integrity via `ON DELETE SET NULL`.
2. **`respond_invitation` guidelines check (`supabase/migrations/0005_rpc_functions.sql:624`)**: Accepting a `community` or `room` invitation does not check `has_accepted_current_guidelines(v_uid)` before inserting membership. However, both `messages` INSERT RLS and `livekit-token` strictly enforce `has_accepted_current_guidelines`.
3. **`blocked_profile` display on Settings Safety tab (`web/src/app/settings/page.tsx:642`)**: Because `can_view_profile()` intentionally returns `false` across any block relationship, blocked users' names/usernames are hidden by RLS and render cleanly as `"Blocked member"` with an Unblock button.
4. **PostgREST `users.profiles` embed in `/admin` (`web/src/app/admin/page.tsx:130`)**: `profiles.user_id` directly references `public.users(id)`, so the FK relationship is valid, though verifying whether PostgREST returns an object vs. 1-element array requires a live PostgREST instance.
5. **`room-control` role hierarchy parity**: Edge Function `supabase/functions/room-control/index.ts` enforces full target role hierarchy (platform admin vs. mod, community owner protection). The Next.js `/api/rooms/[roomId]/control/route.ts` verifies caller role (`host` / community mod / platform mod) and should gain the same target hierarchy check if used as the primary production endpoint instead of the Edge Function.
6. **Edge Function `delete_message` audit scoping (`supabase/functions/moderation-action/index.ts:475`)**: Sets `messageCommunityId` inside `metadata` rather than populating `target_community_id`, so community moderators cannot see platform-deleted message audit entries via community-scoped RLS.
7. **`web/src/app/api/health/route.ts` / `next lint`**: `next lint` reports deprecation in Next.js 16 (informational only; zero errors/warnings).

---

## 5. Untested / Externally Blocked Items

The following items **could not** be executed end-to-end in this Linux sandbox and require external credentials or hardware:

- **Live Supabase project (PostgREST, GoTrue Auth, Realtime, Storage, Edge Functions runtime)**: All SQL migrations/RLS/RPCs were verified against an ephemeral `postgres:16-alpine` container with a minimal mock `auth` schema (`scripts/verify-db.sh`), not live Supabase Cloud / CLI (`supabase start`) or Deno runtime execution.
- **LiveKit Cloud / self-hosted LiveKit SFU**: Token JWT signing was unit-tested locally, and unconfigured endpoints honestly return `503 LIVEKIT_UNCONFIGURED`, but live WebRTC media publishing, subscribing, mute track Twirp calls, and room deletion were not tested against a live SFU.
- **Firebase Cloud Messaging (FCM HTTP v1)**: Push delivery, OAuth2 RS256 token exchange, and `UNREGISTERED` token pruning were not tested without a Firebase service account (`FCM_PROJECT_ID`, `FCM_CLIENT_EMAIL`, `FCM_PRIVATE_KEY`) and physical/emulator devices.
- **Native iOS build & archive**: Host OS is Linux; macOS, Xcode, CocoaPods, and Apple signing certificates are unavailable.
- **Post-fix Android APK rebuild**: `mobile/build/app/outputs/flutter-apk/app-debug.apk` predates the Dart schema fixes in this audit and should be rebuilt (`flutter build apk --debug`) with target `--dart-define` values before device testing.
