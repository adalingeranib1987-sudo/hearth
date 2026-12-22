# Hearth

**Interest-based, moderated video communities for Android, iOS, and the web.**

Hearth helps small-to-growing communities (100–500 initial users, built to scale) discover shared interests, talk in moderated group video rooms, hold text discussions, and build **consent-based connections** — without anonymous stranger matching or privacy-invasive defaults.

- **Live Showcase & Docs:** https://adalingeranib1987-sudo.github.io/hearth/
- **Repository:** https://github.com/adalingeranib1987-sudo/hearth
- **License:** [MIT](LICENSE)
- **One-Command Self-Host (Open-Source LiveKit SFU + Next.js):** `cp .env.example .env && docker compose up --build`

---

## Architecture Overview

| Layer | Technology | Directory |
| :--- | :--- | :--- |
| **Mobile (Android & iOS)** | Flutter 3.50, Dart 3.14, Riverpod, GoRouter, LiveKit Client, Supabase Flutter, FCM | [`mobile/`](mobile/) |
| **Web & Moderation Console** | Next.js App Router, TypeScript, Vanilla CSS design system, LiveKit React, Supabase SSR | [`web/`](web/) |
| **Backend & Privileged APIs** | Supabase Edge Functions (Deno/TS), LiveKit Server SDK / Twirp, FCM HTTP v1 | [`supabase/functions/`](supabase/functions/) |
| **Database** | PostgreSQL 16 (UUIDs, FKs, indexes, RLS on 100% of tables, SECURITY DEFINER RPCs) | [`supabase/migrations/`](supabase/migrations/) |
| **CI & Tests** | Docker Postgres RLS harness, Vitest, Flutter test, GitHub Actions | [`scripts/`](scripts/), [`.github/workflows/`](.github/workflows/) |

---

## Key Safety & Privacy Guarantees

- **Google Sign-In & Email Auth** — Supabase Auth supporting both email/password and Google OAuth (Web callback + Android/iOS deep link `app.hearth://login-callback`) with suspended-account gates and onboarding redirects.
- **Safe Interest-Matched Live Lounge (`/lounge`)** — fast tag-based live room matching, split video + real-time room chat, and one-tap **Next Room** rotation (inspired by classic instant video chat UX, re-engineered on LiveKit SFU with zero anonymous stranger exposure).
- **No anonymous stranger matching** — every video room belongs to a community and enforces active membership, ban, suspension, block, and capacity checks server-side before minting a short-lived (15-min) LiveKit JWT.
- **Camera & mic default OFF** in the pre-join lobby with explicit permission handling.
- **Consent-based connections** — invitations require explicit acceptance; blocking is enforced bidirectionally in RLS and server APIs.
- **Immutable moderation audit trail** — `moderation_actions` rejects UPDATE/DELETE at the database trigger level.
- **Zero client secrets** — `SUPABASE_SERVICE_ROLE_KEY`, `LIVEKIT_API_SECRET`, and `FCM_PRIVATE_KEY` live exclusively server-side.
- **Self-service account deletion** — permanently revokes sessions, removes personal settings/tokens, and anonymizes profile identifiers.

---

## Documentation

1. [Product Requirements Document](docs/01-PRD.md)
2. [Architecture Document](docs/02-ARCHITECTURE.md)
3. [Database Schema Specification](docs/03-DATABASE-SCHEMA.md)
4. [API Specification](docs/04-API-SPECIFICATION.md)
5. [UI Design System](docs/05-UI-DESIGN-SYSTEM.md)
6. [Development Roadmap](docs/06-DEVELOPMENT-ROADMAP.md)
7. [Security & Privacy](docs/07-SECURITY-PRIVACY.md)
8. [Moderation Playbook](docs/08-MODERATION-PLAYBOOK.md)
9. [Setup & Environment Guide](docs/09-SETUP-AND-ENV.md)
10. [Test Plan & Verification Report](docs/10-TEST-PLAN-AND-REPORT.md)
11. [How Omegle Was Made vs. Hearth's Final Design](docs/11-OMEGLE-VS-HEARTH-DESIGN.md)

---

## Quick Verification

```bash
# Database migrations, seed idempotency & RLS tests (real PostgreSQL 16 in Docker)
bash scripts/verify-db.sh

# Full suite (DB + Web + Flutter)
bash scripts/verify-all.sh
```

See [docs/09-SETUP-AND-ENV.md](docs/09-SETUP-AND-ENV.md) to connect live Supabase, LiveKit, and Firebase Cloud Messaging credentials.
