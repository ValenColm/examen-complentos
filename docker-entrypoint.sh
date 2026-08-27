#!/usr/bin/env bash
# =============================================================
#  docker-entrypoint.sh
#  Runs inside the backend container on startup:
#    1. Waits for PostgreSQL to accept connections
#    2. Runs DDL + RLS + seed (idempotent — safe to re-run)
#    3. Starts the FastAPI server
# =============================================================
set -euo pipefail

PGHOST_INTERNAL="${PGHOST:-db}"
PGPORT_INTERNAL="${PGPORT:-5432}"
PGDATABASE="${PGDATABASE:-bd_valentina_bolivar_thompson}"

echo ""
echo "======================================================"
echo "  Riwi Messaging Platform — Starting up"
echo "======================================================"

# ── Wait for DB ───────────────────────────────────────────────
echo "[INFO] Waiting for PostgreSQL at ${PGHOST_INTERNAL}:${PGPORT_INTERNAL}..."
RETRIES=30
until PGPASSWORD=postgres psql \
        -h "$PGHOST_INTERNAL" \
        -p "$PGPORT_INTERNAL" \
        -U postgres \
        -d "$PGDATABASE" \
        -c "SELECT 1;" > /dev/null 2>&1; do
  RETRIES=$((RETRIES - 1))
  if [ $RETRIES -eq 0 ]; then
    echo "[ERROR] PostgreSQL did not become ready. Aborting."
    exit 1
  fi
  sleep 1
done
echo "[OK] PostgreSQL is ready"

# ── Run migrations + seed ────────────────────────────────────
echo "[INFO] Running database setup (DDL, RLS, seed)..."
PGHOST="$PGHOST_INTERNAL" PGPORT="$PGPORT_INTERNAL" \
  bash /app/scripts/setup_db.sh
echo "[OK] Database ready"

# ── Start FastAPI ─────────────────────────────────────────────
echo "[INFO] Starting FastAPI server on port 8080..."
echo "======================================================"
exec uvicorn src.main:app \
  --app-dir /app/backend \
  --host 0.0.0.0 \
  --port 8080
