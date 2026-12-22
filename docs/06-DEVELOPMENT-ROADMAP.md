# Hearth — Development Roadmap

**Approach:** Small, reviewable, end-to-end verified phases. Zero fake buttons or simulated backend responses in release builds.

---

## Phase 0 — Environment Inspection & Planning (Current)
- [x] Inspect VM toolchain (Flutter 3.50, Dart 3.14, Android SDK 34–36, Node 22, Docker 29, Chrome 158, GitHub CLI).
- [x] Document platform limitation: Linux host cannot run native Xcode/iOS builds (iOS configuration generated and documented for macOS build step).
- [x] Author PRD, Architecture, Database Schema, API Spec, UI Design System, and Roadmap.

## Phase 1 — Database, Security Policies & Seed
- [ ] PostgreSQL migrations (`0001`–`0005`): UUIDs, FKs, indexes, triggers, `SECURITY DEFINER` helpers, RLS on 100% of tables, RPCs.
- [ ] Curated seed data (`topics`, `guidelines_documents`).
- [ ] Automated SQL verification harness running against **real PostgreSQL 16 in Docker** verifying RLS isolation, block enforcement, role escalation prevention, invitations, reports, and rate limits.

## Phase 2 — Privileged Backend (Supabase Edge Functions)
- [ ] Shared utilities: JWT auth verification, strict CORS, Zod input validation, rate limiting, privacy-aware structured logging, LiveKit JWT minting & RoomService control, FCM HTTP v1 sender.
- [ ] Functions: `livekit-token`, `room-control`, `moderation-action`, `send-notification`, `account-delete`.
- [ ] Security & Privacy doc + Moderation Playbook.

## Phase 3 — Next.js Web Application & Moderation Console
- [ ] Vanilla CSS design system (`globals.css` light/dark themes, responsive layout tokens, generated community artwork).
- [ ] Real Supabase SSR auth, middleware route protection, suspended-account gate, onboarding (languages, interests, guidelines).
- [ ] Discovery, community creation/management, membership, community guidelines, text discussions (real-time), invitations & consent-based connections, notifications inbox, reporting & blocking, privacy settings, account management & deletion.
- [ ] LiveKit WebRTC group video rooms: pre-join lobby (mic/cam OFF by default), camera/mic permissions, mute/camera toggle, participants drawer, host/mod controls, connection status, reconnect, graceful disconnect.
- [ ] `/admin` Moderation Dashboard: report queue, minimal account inspector, suspend/restore, community access, participant removal, immutable audit log.
- [ ] Server-side Next.js API routes mirroring Edge Functions + health endpoint.
- [ ] Unit tests (Vitest), typecheck (`tsc --noEmit`), lint, production build (`next build`).

## Phase 4 — Flutter Mobile Application (Android & iOS)
- [ ] Clean modular Flutter architecture (`core/`, `features/`), Material 3 light/dark theme matching web tokens.
- [ ] Real `supabase_flutter` auth & data repositories, `livekit_client` video room integration, `firebase_messaging` push setup + permission handling.
- [ ] All user modules matching web (auth, onboarding, discovery, communities, chat, video room with lobby/permissions/controls/reconnect, invitations, notifications, guidelines, report/block, privacy, account management/deletion).
- [ ] Android (`AndroidManifest.xml` permissions, Gradle config) and iOS (`Info.plist` camera/mic/background-audio/notification descriptions) production configs.
- [ ] `flutter analyze` and `flutter test` unit/widget suite + Android APK debug/release compile check (where Gradle/network allow).

## Phase 5 — Verification, Security Audit & Launch Readiness
- [ ] Run automated DB RLS tests, Edge Function contract tests, Web unit/build tests, Flutter analyze/tests.
- [ ] Independent Security & Privacy audit pass.
- [ ] Publish complete Setup & Env Guide (`docs/09-SETUP-AND-ENV.md`) and honest Test Plan & Report (`docs/10-TEST-PLAN-AND-REPORT.md`).

## Phase 6 — Live Cloud Provisioning (Requires User Credentials)
- [ ] Connect live Supabase project, apply migrations & deploy Edge Functions.
- [ ] Connect LiveKit Cloud (or self-hosted SFU) credentials & test two-device real WebRTC call.
- [ ] Connect Firebase project (`google-services.json`, `GoogleService-Info.plist`, FCM service account) & test push delivery on Android & iOS.
- [ ] Create/push GitHub repository & run CI across all workflows.
- [ ] Run native iOS build & TestFlight validation on macOS/Xcode.
