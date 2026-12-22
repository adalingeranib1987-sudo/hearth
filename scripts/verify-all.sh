#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

echo "============================================"
echo "Hearth — Full Automated Verification Suite"
echo "============================================"

echo ""
echo "[1/3] PostgreSQL Schema, Seed & RLS Tests..."
bash "$ROOT_DIR/scripts/verify-db.sh"

echo ""
echo "[2/3] Next.js Typecheck, Tests & Production Build..."
(
  cd "$ROOT_DIR/web"
  npx tsc --noEmit
  npm test
  npm run build
)

echo ""
echo "[3/3] Flutter Analyze & Tests..."
(
  cd "$ROOT_DIR/mobile"
  flutter analyze
  flutter test
)

echo ""
echo "============================================"
echo "All verification checks completed!"
echo "============================================"
