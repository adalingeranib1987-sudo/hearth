# Hearth — Setup, Environment & Deployment Guide

This guide covers local verification (with zero cloud credentials required for schema/unit/build checks) and live deployment with Supabase, LiveKit, and Firebase Cloud Messaging.

---

## 1. Prerequisites

| Tool | Required For | Notes |
| :--- | :--- | :--- |
| **Docker** | Local PostgreSQL 16 verification | Used by `scripts/verify-db.sh` |
| **Node.js 22+** & `npm` | Next.js web app & tests | |
| **Flutter 3.50+** / **Dart 3.14+** | Android & iOS mobile app | |
| **Android Studio / SDK 34–36** | Android builds | |
| **macOS + Xcode 16+** | Native iOS builds & TestFlight | Cannot be built on Linux |
| **Supabase CLI** (optional) | Pushing migrations & deploying Edge Functions | `brew install supabase/tap/supabase` or `npx supabase` |

---

## 2. Environment Variables

Copy `.env.example` into:
- `web/.env.local` (Next.js web app & server API routes)
- `supabase/.env` (local Edge Function serving)

> **Security Rule:** Never place `SUPABASE_SERVICE_ROLE_KEY`, `LIVEKIT_API_SECRET`, or `FCM_PRIVATE_KEY` in `NEXT_PUBLIC_*` variables or Flutter `--dart-define` flags.

### Obtaining Credentials
1. **Supabase**
   - Create a project (choose a region close to your initial users, e.g. `ap-south-1` Mumbai).
   - Copy **Project URL**, **anon public key**, and **service_role secret key** from *Project Settings → API*.
   - Push migrations & seed:
     ```bash
     npx supabase link --project-ref YOUR_PROJECT_REF
     npx supabase db push
     psql "$DATABASE_URL" -f supabase/seed/seed.sql
     ```
   - Set Edge Function secrets:
     ```bash
     npx supabase secrets set \
       LIVEKIT_URL="wss://YOUR_PROJECT.livekit.cloud" \
       LIVEKIT_API_KEY="YOUR_API_KEY" \
       LIVEKIT_API_SECRET="YOUR_API_SECRET" \
       FCM_PROJECT_ID="YOUR_FIREBASE_PROJECT_ID" \
       FCM_CLIENT_EMAIL="firebase-adminsdk-...@...iam.gserviceaccount.com" \
       FCM_PRIVATE_KEY="-----BEGIN PRIVATE KEY-----\n...\n-----END PRIVATE KEY-----\n" \
       ALLOWED_ORIGINS="https://your-web-domain.com"
     ```
   - Deploy Edge Functions:
     ```bash
     npx supabase functions deploy livekit-token room-control moderation-action send-notification account-delete
     ```
   - Promote your first platform admin (run once in SQL Editor):
     ```sql
     UPDATE public.users SET platform_role = 'platform_admin' WHERE id = '<your-auth-user-uuid>';
     ```
   - **Enable Google Sign-In (OAuth):**
     1. In Google Cloud Console, create an **OAuth 2.0 Client ID (Web application)** and add Supabase's callback URL (`https://YOUR_PROJECT_REF.supabase.co/auth/v1/callback`) as an Authorized Redirect URI.
     2. In Supabase Dashboard → *Authentication → Providers → Google*, toggle **Enabled** and paste the Google Client ID and Client Secret.
     3. In Supabase Dashboard → *Authentication → URL Configuration*, add these Redirect URLs:
        - `http://localhost:3000/auth/callback` (local web)
        - `https://your-web-domain.com/auth/callback` (production web)
        - `app.hearth://login-callback` (Android & iOS mobile deep link)

2. **LiveKit (Managed Cloud or Self-Hosted)**
   - Create a LiveKit Cloud project (or deploy `livekit/livekit-server` via Docker/Kubernetes).
   - Copy WebSocket URL (`wss://...`), API Key, and API Secret.
   - Store API Key and Secret **only** in server-side env (`supabase secrets` and/or `web/.env.local`).
   - Optionally expose `NEXT_PUBLIC_LIVEKIT_URL` (URL only, never secret).

3. **Firebase Cloud Messaging (FCM)**
   - Create a Firebase project and register:
     - **Android** app (`app.hearth`) → download `google-services.json` to `mobile/android/app/google-services.json`.
     - **iOS** app (`app.hearth`) → upload APNs auth key in Firebase Console → download `GoogleService-Info.plist` to `mobile/ios/Runner/GoogleService-Info.plist`.
     - **Web** (optional) → copy public web config & VAPID key into `web/.env.local`.
   - Generate a service account JSON under *Project Settings → Service Accounts* and extract `project_id`, `client_email`, `private_key` for server-side `FCM_*` env vars.

---

## 3. Running Locally

### Database & RLS Verification (Real PostgreSQL 16 in Docker)
```bash
bash scripts/verify-db.sh
```
Spins up an ephemeral `postgres:16-alpine` container, installs Supabase-compatible mock `auth` roles/functions, applies migrations `0001`–`0005`, runs `seed.sql` twice (idempotency check), runs all RLS/security/RPC tests, and tears down cleanly.

### Web App (Next.js)
```bash
cd web
cp .env.example .env.local   # fill in Supabase & LiveKit keys when ready
npm install
npm run dev                  # http://localhost:3000
```
Verify:
```bash
npx tsc --noEmit
npm test
npm run build
```

### Mobile App (Flutter)
```bash
cd mobile
flutter pub get
flutter analyze
flutter test

# Run with live backend config:
flutter run \
  --dart-define=SUPABASE_URL=https://YOUR_PROJECT_REF.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=YOUR_SUPABASE_ANON_KEY \
  --dart-define=API_BASE_URL=https://YOUR_PROJECT_REF.supabase.co/functions/v1 \
  --dart-define=LIVEKIT_URL=wss://YOUR_PROJECT.livekit.cloud
```

### iOS Release Note (macOS Required)
Because native iOS builds require Xcode and Apple provisioning profiles, execute the following on macOS:
```bash
cd mobile/ios && pod install
cd .. && flutter build ipa --dart-define=...
```
Camera, microphone, Bluetooth, and background audio usage strings are already configured in `mobile/ios/Runner/Info.plist`.

---

## 4. Storage Bucket Setup (Supabase)
Create two buckets in Supabase Storage:
- `avatars` (public read, authenticated user writes only under `<user_id>/*`, max 2MB, MIME `image/jpeg,image/png,image/webp`).
- `community-covers` (public read, community owners/mods write, max 4MB, MIME `image/jpeg,image/png,image/webp`).

---

## 5. Run Full Automated Verification
```bash
bash scripts/verify-all.sh
```
