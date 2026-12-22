#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# Hearth — Automated Supabase Setup & Edge Function Deployment Script
#
# Required env vars:
#   SUPABASE_ACCESS_TOKEN  (personal access token from Supabase dashboard)
#   SUPABASE_PROJECT_REF   (project ref subdomain, e.g. abcdefghijklmnopqrst)
#
# Optional env vars (pushed as Edge Function secrets when present):
#   LIVEKIT_URL, LIVEKIT_API_KEY, LIVEKIT_API_SECRET
#   FCM_PROJECT_ID, FCM_CLIENT_EMAIL, FCM_PRIVATE_KEY
#   ALLOWED_ORIGINS
# ==============================================================================

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

if [[ -z "${SUPABASE_ACCESS_TOKEN:-}" ]]; then
  echo "ERROR: SUPABASE_ACCESS_TOKEN is not set." >&2
  exit 1
fi

if [[ -z "${SUPABASE_PROJECT_REF:-}" ]]; then
  echo "ERROR: SUPABASE_PROJECT_REF is not set." >&2
  exit 1
fi

SUPABASE_BIN=(npx -y supabase@latest)

echo "--> Linking Supabase project: ${SUPABASE_PROJECT_REF}..."
"${SUPABASE_BIN[@]}" link --project-ref "$SUPABASE_PROJECT_REF"

echo "--> Pushing database migrations (0001-0006)..."
"${SUPABASE_BIN[@]}" db push

echo "--> Applying idempotent seed data + Storage buckets & RLS..."
if [[ -n "${DATABASE_URL:-}" ]] && command -v psql >/dev/null 2>&1; then
  psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/seed/seed.sql
  psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/storage_setup.sql
else
  echo "    NOTE: DATABASE_URL/psql not provided — run supabase/seed/seed.sql and"
  echo "    supabase/storage_setup.sql once in Supabase SQL Editor (or paste supabase/full_setup.sql)."
fi

# Push Edge Function secrets that are present in environment
SECRET_ARGS=()
for key in LIVEKIT_URL LIVEKIT_API_KEY LIVEKIT_API_SECRET FCM_PROJECT_ID FCM_CLIENT_EMAIL FCM_PRIVATE_KEY ALLOWED_ORIGINS; do
  if [[ -n "${!key:-}" ]]; then
    SECRET_ARGS+=("${key}=${!key}")
  fi
done

if [[ "${#SECRET_ARGS[@]}" -gt 0 ]]; then
  echo "--> Setting ${#SECRET_ARGS[@]} Edge Function secrets..."
  "${SUPABASE_BIN[@]}" secrets set --project-ref "$SUPABASE_PROJECT_REF" "${SECRET_ARGS[@]}"
else
  echo "--> Skipping secrets set (no optional LIVEKIT_*/FCM_*/ALLOWED_ORIGINS vars provided)."
fi

echo "--> Deploying all 5 Edge Functions..."
"${SUPABASE_BIN[@]}" functions deploy livekit-token --project-ref "$SUPABASE_PROJECT_REF"
"${SUPABASE_BIN[@]}" functions deploy room-control --project-ref "$SUPABASE_PROJECT_REF"
"${SUPABASE_BIN[@]}" functions deploy moderation-action --project-ref "$SUPABASE_PROJECT_REF"
"${SUPABASE_BIN[@]}" functions deploy send-notification --project-ref "$SUPABASE_PROJECT_REF"
"${SUPABASE_BIN[@]}" functions deploy account-delete --project-ref "$SUPABASE_PROJECT_REF"

echo ""
echo "============================================================"
echo "Hearth Supabase deployment complete for: ${SUPABASE_PROJECT_REF}"
echo "Next: Enable Google OAuth in Supabase Auth -> Providers -> Google"
echo "with redirect URLs:"
echo "  - https://<your-web-domain>/auth/callback"
echo "  - app.hearth://login-callback"
echo "============================================================"
