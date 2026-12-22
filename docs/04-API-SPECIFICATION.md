# Hearth — API Specification

**Version:** 1.0.0  
**Base URLs:**
- Supabase REST (PostgREST): `https://<project-ref>.supabase.co/rest/v1`
- Supabase Edge Functions: `https://<project-ref>.supabase.co/functions/v1`
- Next.js Server API (BFF / Health): `https://<web-origin>/api`

**Authentication:** All authenticated endpoints require `Authorization: Bearer <supabase-access-token>`.  
**Error Envelope (Edge Functions & Next.js API):**
```json
{
  "error": {
    "code": "FORBIDDEN_NOT_MEMBER",
    "message": "Active community membership is required to join this room.",
    "requestId": "req_01J..."
  }
}
```

---

## 1. Edge Functions (Privileged Server Endpoints)

### 1.1 `POST /functions/v1/livekit-token`
Authorizes room entry and mints a short-lived LiveKit JWT (15 min TTL).

- **Auth:** Required (active, non-suspended user)
- **Rate Limit:** 20 req / 60s per user
- **Request:**
  ```json
  { "roomId": "uuid" }
  ```
- **Server Checks:**
  1. Valid UUID & existing room
  2. Account `active` and not currently suspended
  3. Room status is `live` (or `scheduled` if user is host/mod, auto-transitions to `live`) and NOT `ended`
  4. If `is_locked`, user must be community mod/host or platform mod
  5. Active membership in parent community (not `banned`/`pending`/`left`)
  6. Guidelines accepted version matches current platform version
  7. Room not at `max_participants` capacity (mods exempt)
  8. No active block with host that forbids entry (returns warning metadata for non-host co-members)
- **Response `200`:**
  ```json
  {
    "url": "wss://your-project.livekit.cloud",
    "token": "<jwt>",
    "roomName": "hearth-<room-uuid>",
    "participantIdentity": "<user-uuid>",
    "role": "speaker",
    "canPublish": true,
    "expiresAt": "2026-12-22T11:00:00.000Z",
    "blockedParticipantWarnings": []
  }
  ```
- **Errors:** `400 INVALID_INPUT`, `401 UNAUTHORIZED`, `403 ACCOUNT_SUSPENDED`, `403 GUIDELINES_REQUIRED`, `403 NOT_COMMUNITY_MEMBER`, `403 ROOM_LOCKED`, `409 ROOM_ENDED`, `409 ROOM_FULL`, `429 RATE_LIMITED`, `503 LIVEKIT_UNCONFIGURED`.

---

### 1.2 `POST /functions/v1/room-control`
Host, community moderator, or platform moderator controls over a live room.

- **Auth:** Required
- **Rate Limit:** 30 req / 60s per user
- **Request:**
  ```json
  {
    "roomId": "uuid",
    "action": "mute_participant" | "remove_participant" | "lock_room" | "unlock_room" | "end_room" | "start_room",
    "targetUserId": "uuid (required for mute/remove)",
    "reason": "optional string (max 500)"
  }
  ```
- **Server Effects:**
  - Calls LiveKit `RoomServiceClient` (`mutePublishedTrack`, `removeParticipant`, `deleteRoom`).
  - Updates `rooms.status` / `rooms.is_locked` / `room_participants`.
  - Records immutable row in `moderation_actions` for muting/removing/ending.
- **Response `200`:** `{ "ok": true, "action": "...", "roomId": "..." }`

---

### 1.3 `POST /functions/v1/moderation-action`
Platform moderator / admin action endpoint (used by `/admin` dashboard).

- **Auth:** Required (`platform_moderator` or `platform_admin`)
- **Rate Limit:** 60 req / 60s per moderator
- **Request:**
  ```json
  {
    "action": "resolve_report" | "dismiss_report" | "assign_report" | "suspend_user" | "unsuspend_user" | "ban_from_community" | "unban_from_community" | "delete_message" | "archive_community",
    "reportId": "uuid?",
    "targetUserId": "uuid?",
    "targetCommunityId": "uuid?",
    "targetMessageId": "uuid?",
    "durationHours": 24,
    "reason": "required string (5..1000 chars)"
  }
  ```
- **Server Effects:** Enforces role hierarchy (only `platform_admin` can suspend another moderator), updates target record, logs `moderation_actions`, optionally notifies affected user, removes suspended user from active LiveKit rooms.
- **Response `200`:** `{ "ok": true, "actionId": "uuid" }`

---

### 1.4 `POST /functions/v1/send-notification`
Persists notification row and sends FCM HTTP v1 push to user's registered devices.

- **Auth:** Required (user sending valid invite/room alert, OR internal service call, OR mod/admin)
- **Rate Limit:** 20 req / 60s per user
- **Request:**
  ```json
  {
    "recipientUserId": "uuid",
    "type": "room_live" | "invite_received" | "invite_accepted" | "join_approved" | "moderation_notice" | "new_message",
    "title": "string (max 120)",
    "body": "string (max 300)",
    "data": { "route": "/communities/..." }
  }
  ```
- **Server Effects:** Respects recipient `user_privacy_settings` notification toggles & `blocks`. Automatically cleans up invalid/unregistered FCM tokens (`UNREGISTERED`).
- **Response `200`:** `{ "ok": true, "notificationId": "uuid", "pushSent": 1, "pushSkipped": false }`

---

### 1.5 `POST /functions/v1/account-delete`
Permanent self-service account deletion (GDPR/app-store compliant).

- **Auth:** Required (user deleting own account only)
- **Rate Limit:** 3 req / 3600s per user
- **Request:**
  ```json
  { "confirmation": "DELETE MY ACCOUNT" }
  ```
- **Server Effects:**
  1. Verifies explicit confirmation phrase.
  2. Deletes push tokens, privacy settings, interests, pending invitations, connections, avatar storage objects.
  3. Anonymizes `profiles` (`display_name = 'Deleted User'`, clears bio/avatar/languages/username).
  4. Soft-marks `users.account_status = 'deleted'`.
  5. Removes user from active LiveKit rooms.
  6. Calls `auth.admin.deleteUser(user.id)` to revoke sessions and remove credentials.
- **Response `200`:** `{ "ok": true, "deletedAt": "..." }`

---

## 2. Database RPC Functions (PostgREST `/rest/v1/rpc/*`)

| RPC | Purpose |
| :--- | :--- |
| `accept_guidelines(p_version)` | Records user's acceptance of the current platform guidelines. |
| `join_community(p_community_id)` | Joins `public` community or creates `pending` membership for `request_to_join`; rejects banned/invite-only. |
| `send_invitation(p_invitee_id, p_type, p_community_id, p_room_id, p_message)` | Validates block status, `invitation_policy`, membership, and rate limit before creating an invitation. |
| `respond_invitation(p_invitation_id, p_decision)` | Handles `accept`/`decline`/`revoke` atomically; creates symmetric `connections` pair or `community_memberships` row on accept. |
| `discover_communities(p_query, p_language, p_topic_id, p_limit, p_offset)` | Ranks active discoverable communities excluding banned ones, with live room & member counts. |
| `submit_report(p_target_type, p_target_id, p_reason, p_details)` | Rate-limited abuse report submission returning report ID without exposing moderator internals. |
| `export_my_data()` | Returns a minimal JSON snapshot of the caller's own profile, preferences, interests, memberships, connections, and notifications. |

---

## 3. Next.js Server API Routes (`/api/*`)

| Route | Method | Purpose |
| :--- | :--- | :--- |
| `/api/health` | `GET` | Liveness + readiness check (reports configured integration flags without exposing secrets). |
| `/api/livekit/token` | `POST` | Server-side Next.js BFF proxy / alternative signer (uses exact same authorization checks as Edge Function for self-hosted web deployments). |
| `/api/rooms/[roomId]/control` | `POST` | Server-side room control handler (auth + role verification + LiveKit RoomServiceClient). |
| `/api/account/delete` | `POST` | Server-side account deletion handler mirroring the Edge Function. |
| `/api/moderation/action` | `POST` | Server-side moderation action handler for `/admin` console. |

All mutating endpoints enforce strict `Content-Type: application/json`, Zod schema validation, origin/CSRF checks on cookie-auth requests, and structured privacy-aware logging.
