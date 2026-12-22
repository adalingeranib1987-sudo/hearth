# Hearth — System Architecture Document

**Version:** 1.0.0  
**Target Cohort:** 100–500 initial users → clear horizontal scaling path

---

## 1. High-Level Architecture

```mermaid
flowchart TB
    subgraph Clients["Client Applications"]
        Flutter["Flutter App (Android & iOS)\nDart + LiveKit Client + Supabase + FCM"]
        Web["Next.js Web App & /admin Console\nTypeScript + Vanilla CSS + LiveKit React + Supabase SSR"]
    end

    subgraph Supabase["Supabase Platform (Backend & Data)"]
        Auth["Supabase Auth (JWT, Sessions, MFA-ready)"]
        PostgREST["PostgREST API (RLS-enforced)"]
        Realtime["Supabase Realtime (Text Chat & Notifications)"]
        Storage["Supabase Storage (Avatars, Community Covers)"]
        PG[("PostgreSQL 16\nUUIDs, FKs, Indexes, RLS, Triggers")]
        Edge["Supabase Edge Functions (Deno/TS)\n- livekit-token\n- room-control\n- moderation-action\n- send-notification\n- account-delete"]
    end

    subgraph External["Managed Real-Time & Push"]
        LiveKit["LiveKit Cloud / Self-Hosted SFU\n(WebRTC Media Plane)"]
        FCM["Firebase Cloud Messaging\n(Android, iOS APNs Bridge, Web Push)"]
    end

    Flutter -->|HTTPS + JWT| Auth
    Flutter -->|HTTPS + JWT| PostgREST
    Flutter -->|WSS + JWT| Realtime
    Flutter -->|HTTPS + JWT| Edge
    Web -->|HTTPS + Cookie/JWT| Auth
    Web -->|HTTPS + JWT| PostgREST
    Web -->|WSS + JWT| Realtime
    Web -->|HTTPS + JWT| Edge

    Edge -->|Verify JWT, Check RLS/Roles| PG
    Edge -->|Server SDK + API Secret| LiveKit
    Edge -->|HTTP v1 Service Account| FCM
    PostgREST --> PG
    Realtime --> PG
    Auth --> PG
    Storage --> PG

    Flutter <-->|WebRTC SRTP/DTLS + Short-Lived Token| LiveKit
    Web <-->|WebRTC SRTP/DTLS + Short-Lived Token| LiveKit
    FCM -->|Push| Flutter
    FCM -->|Push| Web
```

---

## 2. Repository Structure (Monorepo)

```text
hearth/
├── docs/                           # Architecture, PRD, Schema, API, Design, Security, Moderation, Setup, Test Report
├── supabase/
│   ├── config.toml                 # Supabase local/CLI configuration
│   ├── migrations/                 # Ordered SQL migrations (0001..0005)
│   ├── seed/seed.sql               # Curated topics, guidelines, optional dev-only fixture notes
│   ├── functions/
│   │   ├── _shared/                # auth, cors, livekit, rateLimit, validation, fcm, logger
│   │   ├── livekit-token/          # Server-authorized LiveKit JWT minting
│   │   ├── room-control/           # Host/mod kick, mute, lock, end room
│   │   ├── moderation-action/      # Platform mod/admin actions & audit trail
│   │   ├── send-notification/      # Notification persistence + FCM HTTP v1 push
│   │   └── account-delete/         # Permanent self-service deletion & cleanup
│   └── tests/                      # Automated PostgreSQL + RLS + authorization SQL tests
├── web/                            # Next.js 15 App Router + TypeScript + Vanilla CSS
├── mobile/                         # Flutter 3.50 + Dart (Android + iOS shared codebase)
├── scripts/                        # Docker PostgreSQL test runner & CI helpers
├── .github/workflows/ci.yml        # Automated CI for DB, Web, and Flutter
├── .env.example                    # Complete documented environment variable template
└── README.md                       # Quickstart and developer guide
```

---

## 3. Core Architectural Decisions

| Decision | Choice | Rationale |
| :--- | :--- | :--- |
| **Multi-client backend** | Supabase (PostgreSQL + Auth + Realtime + Storage + Edge Functions) | Eliminates boilerplate for 100–500 users, enforces security at the DB layer with RLS, and cleanly handles growth via read replicas / dedicated compute later. |
| **Video media plane** | LiveKit (SFU WebRTC) via official `livekit-client` (Flutter) & `livekit-client` + `@livekit/components-react` (Web) | Adaptive simulcast, reconnection, server-side RoomService API for host/mod kick/mute, short-lived JWT grants. |
| **Web framework** | Next.js (App Router, TypeScript) + Vanilla CSS design tokens | SSR/middleware auth safety, built-in responsive routing, `/admin` moderation console separated by RBAC, zero CSS framework lock-in. |
| **Mobile framework** | Flutter + Dart (single codebase for Android & iOS) | Unified UI fidelity across mobile OSes, official `livekit_client`, `supabase_flutter`, `firebase_messaging` packages, strong typed architecture. |
| **Security boundary** | Zero secrets in clients; all privileged actions in Edge Functions + Next.js server routes using `SUPABASE_SERVICE_ROLE_KEY` and `LIVEKIT_API_SECRET` strictly server-side | Even a compromised client cannot mint room tokens, bypass bans, inspect other users' reports, or alter roles. |
| **Rate limiting** | DB-backed atomic sliding-window RPC (`check_rate_limit`) invoked by Edge Functions & triggers | Works across stateless Edge Function isolates with zero Redis operational overhead at 100–500 users; cleanly swappable to Upstash/Redis at 10k+ users. |

---

## 4. Video Authorization Flow (Zero-Trust)

```mermaid
sequenceDiagram
    actor User
    participant Client as Web / Flutter Client
    participant Edge as Edge Function: livekit-token
    participant DB as PostgreSQL (RLS / Service)
    participant LK as LiveKit Server

    User->>Client: Click "Join Room" (after lobby preview, mic/cam default off)
    Client->>Edge: POST /functions/v1/livekit-token { room_id } (Bearer Supabase JWT)
    Edge->>Edge: Validate input (Zod) & verify Supabase JWT
    Edge->>DB: Check rate limit (e.g. 20 token req/min/user)
    Edge->>DB: Load user profile, suspension status, guidelines ack, room, community membership, blocks
    alt Account suspended OR not active member OR banned OR room ended/locked
        Edge-->>Client: 403 Forbidden { error: { code, message } }
    else Authorized
        Edge->>DB: Upsert room_participants (role, joined_at, left_at = null)
        Edge->>Edge: Mint LiveKit JWT (TTL 15m, roomJoin=true, identity=user.id, canPublish/canSubscribe)
        Edge-->>Client: 200 OK { url, token, roomName, role, expiresAt }
        Client->>LK: room.connect(url, token) with auto-reconnect
    end
```

---

## 5. Scalability Path (500 → 50,000+ Users)

1. **500–2,500 users:** Default Supabase Pro + LiveKit Cloud Ship plan; DB-backed rate limits; single region close to primary cohort (e.g., `ap-south-1` Mumbai for India).
2. **2,500–15,000 users:** Add Upstash Redis for rate limiting and presence caching; enable connection pooling (PgBouncer transaction mode); add materialized view or search index tuning for discovery; add LiveKit webhook consumer to reconcile disconnected participants automatically.
3. **15,000–50,000+ users:** Multi-region LiveKit SFU nodes, read replicas for discovery/analytics, dedicated notification worker queue (SQS/BullMQ/pgmq) for FCM fan-out, automated CSAM/abuse safety scanning hooks at upload boundaries.
