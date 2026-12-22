# Hearth — Security & Privacy Specification

**Version:** 1.0.0  
**Scope:** Supabase PostgreSQL + RLS, Deno Edge Functions, LiveKit WebRTC, FCM Push, Web (`/admin`) & Flutter clients  
**Status:** Baseline Security Controls Implemented

---

## 1. Security Posture & Design Principles

Hearth is built as a **zero-trust, community-gated social video platform**. Security controls are enforced server-side and at the database layer — never solely in client UI code.

- **No anonymous stranger roulette:** Every LiveKit video room token requires an active, verified account, current platform guidelines acceptance, active community membership (or platform moderator status), and zero active host blocks.
- **Zero secrets in clients:** `SUPABASE_SERVICE_ROLE_KEY`, `LIVEKIT_API_SECRET`, `FCM_PRIVATE_KEY`, and `FCM_CLIENT_EMAIL` exist strictly in server-side environment variables and never enter Next.js client bundles or Flutter binaries.
- **Fail closed, fail honestly:** Missing LiveKit or FCM credentials never produce simulated/fake tokens or fake delivery confirmations. LiveKit returns `503 LIVEKIT_UNCONFIGURED`; FCM persists in-app notifications honestly and returns `pushStatus: "FCM_UNCONFIGURED"`; rate-limit RPC failures return `503 RATE_LIMIT_UNAVAILABLE`.
- **Defense in depth:** Every privileged action passes CORS allowlist → HTTP method check → Supabase JWT verification → DB-backed `users` status check → DB-backed rate limit → strict input validation → RBAC/hierarchy/block check → audit logging.

---

## 2. Threat Model (STRIDE Summary)

| Threat | Attack Vector | Control |
| :--- | :--- | :--- |
| **Spoofing** | Forged or expired JWTs; spoofed `userId` in request bodies | `requireAuth()` validates every Bearer token via Supabase `auth.getUser()` against `SUPABASE_URL` + `SUPABASE_ANON_KEY`. Caller identity always comes from verified JWT, never request JSON. |
| **Tampering** | Self-promotion to `platform_admin`; tampering with `room_participants` or `moderation_actions` | `public.users` role/status updates blocked from client RLS; `moderation_actions` is insert-only via service role / `SECURITY DEFINER` RPC; LiveKit grants are signed server-side via HS256 Web Crypto. |
| **Repudiation** | Moderators or hosts abusing kick/mute/suspend without accountability | Every `room-control` mute/remove/lock/unlock/end and every `moderation-action` writes an immutable record to `public.moderation_actions` with `actor_id`, `action_type`, target IDs, `reason`, `requestId`, and timestamp. |
| **Information Disclosure** | Cross-community room eavesdropping; reading blocked users' profiles; secret/PII leakage in logs | RLS enabled on 100% of `public` tables; `livekit-token` enforces membership & block checks; `_shared/logger.ts` automatically redacts sensitive keys and scrubs JWT/Bearer/PEM/email patterns from strings. |
| **Denial of Service** | Token mint flooding, notification spam, oversized payloads, room over-capacity | DB-backed atomic sliding-window RPC (`check_rate_limit`) on every Edge Function (fails closed with 503); strict `parseJsonBody()` byte limits; `rooms.max_participants` enforcement; 10s outbound HTTP timeouts. |
| **Elevation of Privilege** | Moderator suspending another moderator/admin; non-mod sending `moderation_notice`; cross-origin CSRF | Explicit role hierarchy guards (`ROLE_HIERARCHY_DENIED`); only `platform_admin` can suspend mods/admins, issue indefinite suspensions, or archive communities; strict `ALLOWED_ORIGINS` CORS allowlist (never wildcard `*` with credentials). |
| **Abuse & Harassment** | Re-joining after kick; bypassing user blocks; spam peer notifications | `remove_participant` ejects from LiveKit and updates `room_participants`; `mute_participant` persists `is_muted_by_mod` so rejoin tokens withhold `canPublish`; bidirectional block checks on rooms & notifications; peer notifications require shared community, accepted connection, or pending invitation. |

---

## 3. Authentication & JWT Lifecycle

### 3.1 Supabase Auth JWT
- Clients authenticate over HTTPS with Supabase Auth and send `Authorization: Bearer <access-token>`.
- Edge Functions verify every request via `requireAuth()` (`supabase/functions/_shared/auth.ts`):
  1. Strict `Bearer <non-empty-token>` header extraction.
  2. Remote verification via `anonClient.auth.getUser(accessToken)`.
  3. Service-role lookup of `public.users (id, platform_role, account_status, suspended_until)`.
  4. Immediate rejection of `deleted` (`403 ACCOUNT_DELETED`) and actively `suspended` (`403 ACCOUNT_SUSPENDED`) accounts. Expired temporary suspensions (`suspended_until <= now()`) evaluate as active, matching `public.is_account_active(uid)`.
- Internal service-to-service calls (supported only by `send-notification`) authenticate against `SUPABASE_SERVICE_ROLE_KEY` using **SHA-256 digest + constant-time byte comparison** to prevent timing side channels.

### 3.2 LiveKit WebRTC JWT
- Minted exclusively server-side in `supabase/functions/_shared/livekit.ts` using pure Web Crypto **HMAC-SHA256**.
- **TTL:** 15 minutes (`900` seconds; bounded `60..3600`).
- **Identity:** `sub` is strictly the verified `user.id` UUID.
- **Scoped Grants:** `roomJoin: true`, `room: <roomName>`, `canSubscribe: true`, `canPublishData: true`, `canPublish: <false if muted by mod>`, `roomAdmin: <true only for host/community mod/platform mod>`.
- **Server Twirp API tokens:** Short-lived (`120s`) server tokens minted per Twirp request (`ListParticipants`, `MutePublishedTrack`, `RemoveParticipant`, `DeleteRoom`).

### 3.3 FCM OAuth2 JWT
- Service-account RS256 JWT assertion signed via Web Crypto (`RSASSA-PKCS1-v1_5` / SHA-256) and exchanged with `https://oauth2.googleapis.com/token`.
- Access token cached only in Edge Function isolate memory with a 60-second safety refresh buffer before expiry.

---

## 4. Row Level Security (RLS) Matrix

RLS is enabled on **100%** of tables in `public` (see `docs/03-DATABASE-SCHEMA.md`).

| Table | Member (`user`) | Community Host / Mod | Platform Mod / Admin | Direct Client Writes |
| :--- | :--- | :--- | :--- | :--- |
| `users` | Read own row | Read own row | Read minimal metadata | **Denied** (RPC/Edge only) |
| `profiles` | Read discoverable, non-blocked; update own | Same | Read for moderation | Owner update own row only |
| `user_privacy_settings` | Read/write own only | Own only | Admin read | Owner only |
| `topics` | Read active | Read active | Admin write | Admin only |
| `user_interests` | Manage own | Manage own | Read if needed | Owner only |
| `communities` | Read public/request or member non-banned | Update own community | Mod read; Admin archive/takedown | Scoped create/update |
| `community_memberships` | Read active peers (non-blocked) | Manage requests/bans/roles in community | Mod/Admin manage | Controlled via RPC/mod |
| `rooms` | Read active parent community rooms | Create/update community rooms | Read/control all | Host/mod/admin |
| `room_participants` | Read co-participants | Read/mod in room | Read/mod all | Edge Functions only |
| `messages` | Read non-blocked community chat; insert own | Soft-delete community msgs | Read/soft-delete for triage | Insert own / soft-delete |
| `invitations` | Read where inviter or invitee | Same | Read if reported | Via `send_invitation` / `respond_invitation` RPC |
| `connections` | Read/remove own pairs | Same | — | Insert via `respond_invitation` RPC only |
| `reports` | Read own submitted reports | Scoped review if enabled | Read & triage all | Insert via `submit_report` RPC |
| `blocks` | Strictly `blocker_id` CRUD | Same | Bidirectional enforcement via `is_blocked()` | Owner only |
| `moderation_actions` | **Denied** | Read community-scoped | Read all | **Insert-only** via Edge/RPC |
| `notifications` | Read/mark-read own | Own | Own | Edge/service role insert |
| `push_tokens` | Manage own | Own | Own | Owner manage; Edge deletes stale |
| `guidelines_documents` | Read | Read | Admin write | Admin only |
| `rate_limit_buckets` | **Denied (all)** | **Denied (all)** | **Denied (all)** | `check_rate_limit` RPC only |

---

## 5. Key & Secret Isolation

| Variable | Classification | Allowed Location | Exposure Rule |
| :--- | :--- | :--- | :--- |
| `SUPABASE_URL` | Public config | Web, Flutter, Edge | Safe in clients |
| `SUPABASE_ANON_KEY` | Public key (RLS-bounded) | Web, Flutter, Edge | Safe in clients |
| `SUPABASE_SERVICE_ROLE_KEY` | **Critical Secret** | Edge Functions / Server BFF only | NEVER in client bundles, logs, or git |
| `LIVEKIT_URL` | Public WSS URL | Edge Functions (returned with token) | Safe to return on authorized join |
| `LIVEKIT_API_KEY` | **Secret** | Edge Functions / Server BFF only | Used only to sign JWT `iss` |
| `LIVEKIT_API_SECRET` | **Critical Secret** | Edge Functions / Server BFF only | NEVER leave server |
| `FCM_PROJECT_ID` | Non-secret ID | Edge Functions | Server config |
| `FCM_CLIENT_EMAIL` | **Sensitive Config** | Edge Functions | Redacted in logs |
| `FCM_PRIVATE_KEY` | **Critical Secret** | Edge Functions | PEM key; redacted in logs; never committed |
| `ALLOWED_ORIGINS` | Security Config | Edge Functions | Comma-separated exact origins; `*` ignored |

### CORS Policy
- Implemented in `supabase/functions/_shared/cors.ts`.
- Wildcard `*` is explicitly stripped during parsing.
- Browser requests with an `Origin` header not in `ALLOWED_ORIGINS` are rejected with `403 CORS_ORIGIN_DENIED` and no `Access-Control-Allow-Origin` header.
- Non-browser native clients (Flutter iOS/Android, server-to-server) without an `Origin` header are allowed through JWT verification.

---

## 6. Rate Limit Schedule

All Edge Functions call `check_rate_limit(p_key, p_max_hits, p_window_seconds)` atomically on the service-role client. Errors fail **closed** with `503 RATE_LIMIT_UNAVAILABLE`.

| Endpoint | Key Pattern | Limit | Window | Notes |
| :--- | :--- | :--- | :--- | :--- |
| `livekit-token` | `livekit_token:<userId>` | 20 req | 60 s | Returns `X-RateLimit-*` and `Retry-After` headers |
| `room-control` | `room_control:<userId>` | 30 req | 60 s | Host / mod / platform mod only |
| `moderation-action` | `mod_action:<userId>` | 60 req | 60 s | Platform mod / admin only |
| `send-notification` (user) | `send_notif:<userId>` | 20 req | 60 s | Prevents notification flooding |
| `send-notification` (service) | `send_notif_svc:<recipientUserId>` | 120 req | 60 s | Protects recipient even on internal retries |
| `account-delete` | `account_delete:<userId>` | 3 req | 3600 s | Prevents repeated deletion abuse |

---

## 7. Privacy Minimization & Data Retention Schedule

### 7.1 Log Redaction Policy (`_shared/logger.ts`)
- Structured JSON emitted with `timestamp`, `level`, `fn`, `requestId`, `event`, and redacted `meta`.
- **Automatically redacted keys:** `authorization`, `cookie`, `token`, `secret`, `password`, `email`, `private_key`, `service_role`, `body`, `message`, `details`, `reason`, `resolution_note`, `bio`, `confirmation`, `phone`, `ip`, `ip_address`, and substrings matching `token`, `secret`, `password`, `private_key`, `authorization`, `cookie`, `email`, `credential`, `service_role`.
- **Pattern scrubbing inside strings:** PEM private keys, `Bearer <token>`, JWT-shaped strings (`eyJ...`), and email addresses.

### 7.2 Data Retention Schedule

| Data Category | Storage Location | Retention | Deletion / Anonymization |
| :--- | :--- | :--- | :--- |
| Video & audio streams | LiveKit SFU (in-transit) | **0 days (not recorded)** | Ephemeral WebRTC media plane; no cloud DVR in v1.0 |
| Active sessions / Auth credentials | `auth.users` | While account active | Immediately deleted by `auth.admin.deleteUser()` on account deletion |
| Profile metadata | `public.profiles` | While account active | Anonymized (`Deleted User`, clears `username`, `bio`, `avatar_url`, `languages`) |
| Avatar images | Storage bucket `avatars` | While account active | Deleted under `<userId>/` prefix on account deletion |
| Push device tokens | `public.push_tokens` | While valid & active | Auto-pruned on FCM `UNREGISTERED`/`NOT_FOUND`; deleted on account deletion |
| Privacy settings, interests, connections, pending invites, notifications | Respective `public.*` tables | While account active | Hard-deleted on account deletion |
| Room participant records | `public.room_participants` | Session integrity | Marked `left` on deletion; no raw IP stored |
| Community messages | `public.messages` | Community lifetime | Soft-deleted (`deleted_at`, `deleted_by`); author displayed as `Deleted User` after deletion |
| Moderation audit trail | `public.moderation_actions` | Minimum 24 months (integrity/legal safety) | Immutable; retains UUID references and action metadata only (no deleted user's email/bio) |
| Rate-limit buckets | `public.rate_limit_buckets` | Window duration (< 24h) | Pruned periodically by DB maintenance |
| Edge Function structured logs | Platform log drain | 30 days recommended | Pre-redacted before stdout |

### 7.3 Self-Service Privacy Rights
- **Data export:** `export_my_data()` RPC returns a minimal JSON snapshot of the caller's own profile, preferences, interests, memberships, connections, and notifications.
- **Permanent account deletion:** `POST /functions/v1/account-delete` with explicit confirmation phrase `"DELETE MY ACCOUNT"`.
- **Consent-first media:** Camera and microphone default **OFF** in the pre-join lobby before users enter any live room.

---

## 8. Security Incident Response Checklist

1. **Detect & Triage (0–15 min)**
   - Capture `requestId` values and review redacted structured JSON logs across Edge Functions.
   - Determine severity: **P0** (active secret leak, RLS bypass, cross-community unauthorized access, CSAM/severe safety incident), **P1** (unauthorized moderation action, widespread abuse/DoS), **P2** (isolated bug, degraded third-party integration).
2. **Contain (15–60 min)**
   - If a key may be exposed: rotate immediately (`LIVEKIT_API_SECRET`, `SUPABASE_SERVICE_ROLE_KEY`, or FCM service account key) and redeploy Edge Functions.
   - If a room is experiencing active disruption: invoke `room-control` (`lock_room` or `end_room`) and eject disruptive accounts via `moderation-action` (`suspend_user`).
   - If an Edge Function has a critical flaw: tighten/pause traffic at API gateway or revoke compromised user sessions via Supabase Auth Admin.
3. **Investigate & Preserve Evidence**
   - Export relevant `moderation_actions` and `reports` rows (restrict access to incident responders only).
   - Verify no raw PII or secrets leaked into logs, issues, or chat transcripts.
4. **Recover & Verify**
   - Patch root cause with a regression test (SQL RLS test or Edge Function contract test).
   - Verify LiveKit, FCM, and Supabase auth health checks after credential rotation.
5. **Post-Incident Review & Notification (within 72 hours)**
   - Record timeline, root cause, affected scope, and preventive actions.
   - Notify affected users and comply with applicable breach notification requirements if personal data was exposed.
