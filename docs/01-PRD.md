# Hearth — Product Requirements Document (PRD)

**Version:** 1.0.0  
**Status:** Baseline Architecture Approved  
**Target Scale:** 100–500 initial users (designed for horizontal evolution to 50k+ users)  
**Platforms:** Android, iOS (shared Flutter codebase), Web (Next.js + TypeScript)

---

## 1. Product Vision & Principles

**Hearth** is an interest-based social discovery platform where people join curated, moderated communities, take part in scheduled or live group video discussions, converse in community text channels, and build **consent-based** connections.

### Non-Negotiable Safety Principles
1. **No anonymous stranger roulette:** Users never land in unrestricted random 1:1 matching or get automatically exposed to unknown participants.
2. **Community-first gating:** Every video room belongs to a community (or explicit accepted connection) and enforces server-side membership, ban, suspension, block, and role checks before issuing a LiveKit room token.
3. **Consent-based connections:** Direct connections require an explicit invitation and acceptance; blocked users cannot see, invite, message, or share rooms with the blocker.
4. **Privacy by minimization:** Retain only essential data, provide transparent privacy settings, support self-service account deletion, and emit privacy-aware structured logs (no PII, tokens, or message bodies in logs).
5. **Real moderation, not cosmetic flags:** Moderators have an audited, RBAC-protected dashboard to review reports, inspect minimal necessary account metadata, suspend/restore accounts, manage community access, and eject disruptive participants from live rooms.

---

## 2. Target Personas & Roles

| Role | Scope | Core Capabilities |
| :--- | :--- | :--- |
| **Member** (`user`) | Platform | Discover communities by language/interest, join/request communities, chat, join permitted video rooms, invite/accept connections, report/block, manage privacy & account. |
| **Community Host / Mod** (`owner` / `moderator` in `community_memberships`) | Per-community | Create/schedule/start/end rooms, mute/kick participants, approve join requests, remove disruptive messages, review community-scoped reports. |
| **Platform Moderator** (`platform_moderator`) | Platform | Access `/admin` moderation queue, inspect report evidence & account standing, resolve reports, issue temporary suspensions, remove room participants, read audit history. |
| **Platform Admin** (`platform_admin`) | Platform | All moderator rights + manage roles, manage curated topics/guidelines, review full moderation history, manage community visibility/takedowns. |

---

## 3. Functional Modules (All 14 Required Modules)

1. **Secure Registration & Login**
   - Email + password signup/login via Supabase Auth, magic-link / OTP ready, email verification enforcement configurable, session refresh & logout, password reset flow, and suspended-account sign-in gate.
2. **User Profiles & Preferences**
   - Display name, handle (`username`), bio, avatar URL (Storage bucket), spoken languages, timezone, notification preferences, light/dark/system theme preference.
3. **Language & Interest Selection**
   - Guided onboarding selecting 1+ spoken languages (ISO 639-1 codes) and 3+ curated topics/interests (`topics` taxonomy) powering discovery ranking.
4. **Community Discovery**
   - Browse & filter communities by topic, language, visibility (`public`, `request_to_join`), and live room activity. Keyword search with PostgreSQL `pg_trgm`/FTS indexes. Excludes communities the user is banned from or blocked by owner policy.
5. **Community Creation & Membership**
   - Members can create communities with name, slug, description, primary language, topics, guidelines, visibility (`public`, `request_to_join`, `invite_only`), and max room size. Membership roles: `owner`, `moderator`, `member`. Statuses: `active`, `pending`, `banned`, `left`.
6. **Moderated Group Video Rooms**
   - Official LiveKit WebRTC SDKs. Server-authorized room creation, token issuance, camera/mic permissions, mute/unmute, camera on/off, participant roster, host/mod controls (mute participant, remove/kick, lock room, end room), live connection state, automatic reconnection with backoff, and graceful disconnect.
7. **Text-Based Community Discussions**
   - Channel/community text messages with pagination, reply threading (`reply_to_id`), message deletion (author or moderator), real-time updates via Supabase Realtime, block filtering, rate limiting, and XSS-safe rendering.
8. **Invitations & Consent-Based Connections**
   - Invite specific users to connect (`connection`) or to join a community (`community`) or room (`room`). Explicit `accept` / `decline` / `revoke` transitions with expiry. Only accepted connections unlock direct connection status.
9. **Notifications**
   - In-app notifications inbox + Firebase Cloud Messaging (FCM) push delivery for room starts, community invitations, connection requests/acceptances, join approvals, and moderation notices. Per-user opt-out toggles & token hygiene.
10. **Community Guidelines**
    - Platform-wide and per-community versioned guidelines document (`guidelines_version`). Users must acknowledge guidelines on onboarding and when joining communities with updated guidelines. Always accessible in navigation and pre-room lobby.
11. **Reporting & Blocking**
    - Report users, communities, rooms, or messages with reason category, optional context note, and automatic link to moderation queue. Bidirectional visibility suppression on block: blocks prevent invites, direct messages, and co-room entry warnings/enforcement.
12. **Admin & Moderation Dashboard**
    - Dedicated responsive web console (`/admin`) restricted to `platform_moderator` / `platform_admin`: report queue with filters, minimal account inspector, suspend/unsuspend, resolve/dismiss reports, community access management, live participant kick, and immutable `moderation_actions` audit log.
13. **User Account Management**
    - Change display name/bio/email/password, view active sessions / sign out everywhere, export own profile summary (GDPR-style self-service JSON), and **permanent account deletion** via server-side Edge Function (cascades/anonymizes personal data while keeping minimal integrity-safe moderation hashes).
14. **Privacy Settings**
    - Profile discoverability (`community_members_only`, `members`, `hidden`), who can send invitations (`anyone_in_shared_community`, `mutual_connections`, `nobody`), show online status toggle, push notification categories, camera/mic default-off lobby preference.

---

## 4. Non-Functional Requirements

| Area | Requirement |
| :--- | :--- |
| **Security** | Zero service-role keys or LiveKit secrets in client bundles. RLS enabled on 100% of public tables. Server-side Zod validation, rate limiting, RBAC. |
| **Privacy** | Minimize retained PII; never store raw IP addresses long-term; redact secrets/JWTs/message contents in logs; camera & mic default OFF on room preview before user joins. |
| **Performance** | Discovery p95 < 250ms, token issuance p95 < 400ms for 100–500 users; cursor pagination on messages & feeds; indexed foreign keys. |
| **Reliability** | LiveKit reconnection handling, graceful audio-only fallback when bandwidth drops, idempotent RPCs and migrations. |
| **Accessibility** | WCAG AA contrast in light & dark themes, semantic HTML/ARIA, keyboard navigation, reduced-motion respect, screen-reader labels on Flutter & Web media controls. |
| **Localization Ready** | ISO 639-1 language metadata stored natively; UTF-8 safe UI across Latin, Devanagari, and other scripts. |

---

## 5. Out of Scope for v1.0

- Random anonymous 1:1 video matching (explicitly forbidden).
- End-to-end encrypted recording/cloud DVR (avoid storing video recordings by default for privacy).
- Monetization / paid subscriptions / ads.
- Algorithmic addictive infinite feeds.

---

## 6. Success Metrics (Initial 100–500 User Cohort)

- Account signup → onboarding completion (language + interests + guidelines): > 75%.
- Successful LiveKit room join rate (with valid permissions): > 97%.
- Report triage median time by moderators: < 4 hours.
- Zero unauthorized cross-community room token issuances (verified by automated tests).
- Zero P0/P1 RLS policy bypasses.
