#!/usr/bin/env bash
# =============================================================
#  start.sh — One-command launcher for Riwi Messaging Platform
#  Usage: ./start.sh
# =============================================================
set -euo pipefail

BLUE='\033[0;34m'; GREEN='\033[0;32m'; RED='\033[0;31m'; YELLOW='\033[1;33m'; NC='\033[0m'
log_info()  { echo -e "${BLUE}[INFO]${NC} $*"; }
log_ok()    { echo -e "${GREEN}[OK]${NC}   $*"; }
log_warn()  { echo -e "${YELLOW}[WARN]${NC} $*"; }
log_err()   { echo -e "${RED}[ERROR]${NC} $*"; }

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo ""
echo "============================================================"
echo "  🚀  Riwi Messaging Platform — Full Stack Launcher"
echo "============================================================"
echo ""

# ── 1. Check .env ─────────────────────────────────────────────
if [ ! -f "$ROOT_DIR/.env" ]; then
  log_err ".env file not found. Copy .env.example → .env and fill in your values."
  exit 1
fi
log_ok ".env found"

# ── 2. Start / restart Docker services ────────────────────────
log_info "Starting Docker services (db + backend)..."
docker compose -f "$ROOT_DIR/docker-compose.yml" up -d --build
log_ok "Docker services running"

# ── 3. Wait for PostgreSQL to be healthy ──────────────────────
log_info "Waiting for PostgreSQL to be ready..."
RETRIES=20
while [ $RETRIES -gt 0 ]; do
  if docker compose -f "$ROOT_DIR/docker-compose.yml" exec -T db \
      pg_isready -U postgres -q 2>/dev/null; then
    break
  fi
  RETRIES=$((RETRIES - 1))
  sleep 1
done

if [ $RETRIES -eq 0 ]; then
  log_err "PostgreSQL did not become ready in time."
  docker compose -f "$ROOT_DIR/docker-compose.yml" logs db | tail -20
  exit 1
fi
log_ok "PostgreSQL is ready"

# ── 4. Run DB setup (DDL + RLS + seed) ────────────────────────
log_info "Running database setup (DDL, RLS, seed data)..."
"$ROOT_DIR/scripts/setup_db.sh"
log_ok "Database fully configured"

# ── 5. Run test suite ─────────────────────────────────────────
log_info "Running integration test suite..."
PYTHON_BIN="python3"
[ -f "$ROOT_DIR/.venv/bin/python3" ] && PYTHON_BIN="$ROOT_DIR/.venv/bin/python3"

"$ROOT_DIR/.venv/bin/pytest" "$ROOT_DIR/tests/" -v --tb=short 2>&1 | tail -25
log_ok "Tests passed"

# ── 6. Print access info ──────────────────────────────────────
echo ""
echo "============================================================"
log_ok "Everything is up and running!"
echo ""
echo "  🌐  App:     http://localhost:8080"
echo "  📋  API docs: http://localhost:8080/docs"
echo ""
echo "  Test users:"
echo "    carlos.mendez@riwi.co  (admin)"
echo "    laura.garcia@riwi.co   (member)"
echo "    andres.lopez@riwi.co   (member)"
echo "  Password for all: riwi2026"
echo ""
echo "  To stop: docker compose down"
echo "============================================================"
echo ""
