#!/usr/bin/env bash
set -euo pipefail

# ============================================================================
# Hearth Database Verification Harness
# Spins up an ephemeral PostgreSQL 16 (postgres:16-alpine) container, creates
# a minimal Supabase-compatible mock `auth` schema + roles ONLY inside the test
# container, applies all migrations, verifies seed.sql idempotency (2x run),
# runs rls_and_schema_tests.sql, and always cleans up the container on EXIT.
# ============================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
SUPABASE_DIR="${PROJECT_DIR}/supabase"

IMAGE="postgres:16-alpine"
CONTAINER_NAME="hearth-db-verify-$$"
DB_NAME="hearth_test"
DB_USER="postgres"
DB_PASS="postgres"

cleanup() {
  local exit_code=$?
  docker rm -f "${CONTAINER_NAME}" >/dev/null 2>&1 || true
  if [ "${exit_code}" -eq 0 ]; then
    echo ""
    echo "============================================================"
    echo "RESULT: PASS — All migrations, seeds, and tests succeeded."
    echo "============================================================"
  else
    echo ""
    echo "============================================================"
    echo "RESULT: FAIL — Database verification exited with code ${exit_code}."
    echo "============================================================"
  fi
  exit "${exit_code}"
}
trap cleanup EXIT

run_psql_file() {
  local file_path="$1"
  local label="$2"
  echo "--> Applying ${label}..."
  docker exec -i "${CONTAINER_NAME}" \
    psql -v ON_ERROR_STOP=1 -U "${DB_USER}" -d "${DB_NAME}" \
    < "${file_path}"
}

echo "Starting ephemeral PostgreSQL 16 container (${CONTAINER_NAME})..."
docker run -d \
  --name "${CONTAINER_NAME}" \
  -e "POSTGRES_USER=${DB_USER}" \
  -e "POSTGRES_PASSWORD=${DB_PASS}" \
  -e "POSTGRES_DB=${DB_NAME}" \
  "${IMAGE}" >/dev/null

echo "Waiting for PostgreSQL 16 to become ready..."
ready=0
for _ in $(seq 1 60); do
  if docker exec "${CONTAINER_NAME}" pg_isready -h 127.0.0.1 -U "${DB_USER}" -d "${DB_NAME}" >/dev/null 2>&1 \
     && docker exec "${CONTAINER_NAME}" psql -h 127.0.0.1 -U "${DB_USER}" -d "${DB_NAME}" -tAc "SELECT 1" >/dev/null 2>&1; then
    ready=1
    break
  fi
  sleep 0.5
done

if [ "${ready}" -ne 1 ]; then
  echo "ERROR: PostgreSQL container did not become ready in time." >&2
  exit 1
fi

echo "--> Installing mock Supabase auth schema & roles (test harness fixture ONLY)..."
docker exec -i "${CONTAINER_NAME}" \
  psql -v ON_ERROR_STOP=1 -U "${DB_USER}" -d "${DB_NAME}" <<'SQL'
-- Supabase-compatible roles for standalone Postgres 16 testing
DO $$ BEGIN CREATE ROLE anon NOLOGIN NOINHERIT; EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$ BEGIN CREATE ROLE authenticated NOLOGIN NOINHERIT; EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$ BEGIN CREATE ROLE service_role NOLOGIN NOINHERIT BYPASSRLS; EXCEPTION WHEN duplicate_object THEN NULL; END $$;

-- Minimal mock auth schema
CREATE SCHEMA IF NOT EXISTS auth;
GRANT USAGE ON SCHEMA auth TO anon, authenticated, service_role;

CREATE TABLE IF NOT EXISTS auth.users (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  email text,
  raw_user_meta_data jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE OR REPLACE FUNCTION auth.uid()
RETURNS uuid
LANGUAGE sql
STABLE
AS $$
  SELECT NULLIF(
    COALESCE(
      current_setting('request.jwt.claim.sub', true),
      (NULLIF(current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub')
    ),
    ''
  )::uuid;
$$;

CREATE OR REPLACE FUNCTION auth.role()
RETURNS text
LANGUAGE sql
STABLE
AS $$
  SELECT COALESCE(
    NULLIF(current_setting('request.jwt.claim.role', true), ''),
    (NULLIF(current_setting('request.jwt.claims', true), '')::jsonb ->> 'role'),
    'anon'
  );
$$;

GRANT EXECUTE ON FUNCTION auth.uid() TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION auth.role() TO anon, authenticated, service_role;
SQL

# Run all migrations in strict lexical order
for migration in "${SUPABASE_DIR}"/migrations/*.sql; do
  run_psql_file "${migration}" "migration $(basename "${migration}")"
done

# Run seed.sql twice to verify idempotency
run_psql_file "${SUPABASE_DIR}/seed/seed.sql" "seed/seed.sql (pass 1)"
run_psql_file "${SUPABASE_DIR}/seed/seed.sql" "seed/seed.sql (pass 2 - idempotency)"

# Run automated schema/RLS/RPC tests
run_psql_file "${SUPABASE_DIR}/tests/rls_and_schema_tests.sql" "tests/rls_and_schema_tests.sql"
