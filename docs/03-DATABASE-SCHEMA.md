# Hearth — Database Schema Specification

**Database:** PostgreSQL 16 (Supabase)  
**Primary Keys:** UUIDv4 (`gen_random_uuid()`) on all domain entities  
**Timestamps:** `timestamptz` (UTC) with automatic `updated_at` trigger  
**Security:** Row Level Security (`ENABLE ROW LEVEL SECURITY`) on **100%** of tables in `public`

---

## 1. Entity-Relationship Diagram

```mermaid
erDiagram
    users ||--|| profiles : "1:1"
    users ||--o| user_privacy_settings : "1:1"
    users ||--o{ user_interests : has
    topics ||--o{ user_interests : categorizes
    users ||--o{ communities : creates
    communities ||--o{ community_memberships : has
    users ||--o{ community_memberships : joins
    communities ||--o{ community_topics : tagged
    topics ||--o{ community_topics : tags
    communities ||--o{ rooms : hosts
    rooms ||--o{ room_participants : tracks
    users ||--o{ room_participants : joins
    communities ||--o{ messages : contains
    rooms ||--o{ messages : "optional chat"
    users ||--o{ messages : authors
    users ||--o{ invitations : sends
    users ||--o{ invitations : receives
    users ||--o{ connections : connects
    users ||--o{ reports : files
    users ||--o{ blocks : blocks
    users ||--o{ moderation_actions : executes
    users ||--o{ notifications : receives
    users ||--o{ push_tokens : registers
```

---

## 2. Tables Overview

| Table | Purpose | RLS Model |
| :--- | :--- | :--- |
| `users` | Application user mirror of `auth.users` with `platform_role` (`user`, `platform_moderator`, `platform_admin`), `account_status` (`active`, `suspended`, `deleted`), `suspended_until`. | Own row read; platform mods read minimal; updates via server/RPC only (prevents self-promotion). |
| `profiles` | Public-facing profile: `display_name`, `username`, `bio`, `avatar_url`, `languages[]`, `timezone`, `theme_preference`, `onboarding_completed`, `guidelines_accepted_version`, `guidelines_accepted_at`. | Filtered by `account_status`, `blocks`, and `user_privacy_settings.discoverability`; owner updates own row. |
| `user_privacy_settings` | Granular privacy preferences (`discoverability`, `invitation_policy`, `show_online_status`, `default_mic_on`, `default_camera_on`, notification flags). | Strictly owner read/write (plus platform admin). |
| `topics` | Curated interest taxonomy (`slug`, `name`, `category`, `description`, `icon`, `is_active`). | Public read for authenticated users; admin write. |
| `user_interests` | Join table `(user_id, topic_id)`. | Owner manage; readable for matching/discovery where allowed. |
| `communities` | Interest-based communities (`slug`, `name`, `description`, `cover_url`, `primary_language`, `visibility`, `guidelines_text`, `guidelines_version`, `max_room_size`, `created_by`, `is_archived`). | Active non-banned members & discoverable public/request communities; creators/mods update. |
| `community_topics` | Join table `(community_id, topic_id)`. | Follows community visibility; community owner/mod manage. |
| `community_memberships` | Membership state `(community_id, user_id, role, status, guidelines_accepted_version, joined_at)`. | Members see active members of same community (excluding blocked pairs); owner/mod manage requests/bans/roles. |
| `rooms` | Moderated group video rooms (`community_id`, `host_id`, `title`, `description`, `livekit_room_name`, `status` (`scheduled`/`live`/`ended`/`locked`), `is_locked`, `max_participants`, `scheduled_for`, `started_at`, `ended_at`). | Visible to active members of parent community; host/mod/admin create/update. |
| `room_participants` | Session & role tracking `(room_id, user_id, role, status, is_muted_by_mod, joined_at, left_at)`. | Visible to active community members in that room; mutations controlled by server Edge Functions & mods. |
| `messages` | Community & room text discussions (`community_id`, `room_id`, `author_id`, `reply_to_id`, `body`, `deleted_at`, `deleted_by`). | Active community members read (excluding messages from blocked users); insert by active non-suspended members; soft-delete by author or mod. |
| `invitations` | Explicit consent-based invites (`inviter_id`, `invitee_id`, `type` (`connection`/`community`/`room`), `community_id`, `room_id`, `message`, `status` (`pending`/`accepted`/`declined`/`revoked`/`expired`), `expires_at`). | Visible only to `inviter_id` and `invitee_id`; creation blocked if blocked or disallowed by `invitation_policy`. |
| `connections` | Accepted symmetric connection pairs (canonical `user_a < user_b`). Created only by `accept_invitation` RPC. | Only participants read or remove. |
| `reports` | Abuse/safety reports (`reporter_id`, `target_type` (`user`/`community`/`room`/`message`), `target_id`, `reason`, `details`, `status` (`open`/`under_review`/`resolved`/`dismissed`), `assigned_moderator_id`, `resolution_note`). | Reporter sees own reports; platform mods/admins see & triage all. |
| `blocks` | Directional user blocks (`blocker_id`, `blocked_id`, `reason`). | Strictly `blocker_id` read/insert/delete; server enforces bidirectional suppression via helper function `is_blocked(a, b)`. |
| `moderation_actions` | Immutable audit log of actions (`actor_id`, `action_type`, `target_user_id`, `target_community_id`, `target_room_id`, `report_id`, `reason`, `metadata`, `expires_at`). | Readable only by `platform_moderator` / `platform_admin` (and community mods for their own community scope). Insert-only via SECURITY DEFINER RPC/service role. |
| `notifications` | Persistent in-app notifications (`user_id`, `type`, `title`, `body`, `data`, `read_at`). | Strictly recipient read/mark-read. |
| `push_tokens` | FCM device registration tokens (`user_id`, `token`, `platform`, `device_label`, `last_seen_at`). | Strictly owner manage; server reads via service role to send push. |
| `guidelines_documents` | Versioned platform guidelines (`version`, `title`, `body_markdown`, `published_at`, `is_current`). | Read by all authenticated users; write by `platform_admin`. |
| `rate_limit_buckets` | Atomic sliding-window counters for API & Edge Function throttling. | No direct client access (RLS denies all; service role / SECURITY DEFINER RPC only). |

---

## 3. Critical Security Helpers (`SECURITY DEFINER`, `search_path = public`)

- `public.current_platform_role()` — returns caller's `platform_role`.
- `public.is_platform_moderator()` — returns `true` for `platform_moderator` or `platform_admin` while `account_status = 'active'`.
- `public.is_platform_admin()` — returns `true` for `platform_admin` while `account_status = 'active'`.
- `public.is_account_active(uid)` — checks `account_status = 'active'` and `(suspended_until is null or suspended_until <= now())`.
- `public.is_blocked(a, b)` — checks `blocks` in both directions `(a->b OR b->a)`.
- `public.is_community_member(cid, uid)` — checks active membership and non-banned status.
- `public.is_community_moderator(cid, uid)` — checks `role IN ('owner', 'moderator')` AND active status.
- `public.check_rate_limit(p_key, p_max_hits, p_window_seconds)` — atomically increments and reports `{allowed, remaining, reset_at}`.

---

## 4. Source of Truth

Executable migrations live in:
- [`0001_extensions_and_enums.sql`](file:///home/antigravity/hearth/supabase/migrations/0001_extensions_and_enums.sql)
- [`0002_core_schema.sql`](file:///home/antigravity/hearth/supabase/migrations/0002_core_schema.sql)
- [`0003_indexes_and_triggers.sql`](file:///home/antigravity/hearth/supabase/migrations/0003_indexes_and_triggers.sql)
- [`0004_rls_policies.sql`](file:///home/antigravity/hearth/supabase/migrations/0004_rls_policies.sql)
- [`0005_rpc_functions.sql`](file:///home/antigravity/hearth/supabase/migrations/0005_rpc_functions.sql)
