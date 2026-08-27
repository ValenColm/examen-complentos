#!/usr/bin/env bash
# ============================================================
# scripts/setup_db.sh
# Aplica todos los scripts SQL en el orden correcto.
# Debe ejecutarse con el usuario superuser (postgres) para
# crear el rol y activar extensiones.
#
# Uso:
#   ./scripts/setup_db.sh
#   o con variables personalizadas:
#   PGPASSWORD=postgres ./scripts/setup_db.sh
# ============================================================

set -euo pipefail

# Directorio raíz del proyecto (relativo al script)
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(dirname "$SCRIPT_DIR")"
DB_DIR="$ROOT_DIR/database"

# Cargar variables de .env si existe
if [ -f "$ROOT_DIR/.env" ]; then
    export $(grep -v '^#' "$ROOT_DIR/.env" | xargs 2>/dev/null) || true
fi

# --- Variables de conexión (superuser para setup) ---
PGHOST="${PGHOST:-localhost}"
PGPORT="${PGPORT:-5433}"
PGDATABASE="${PGDATABASE:-bd_valentina_bolivar_thompson}"
PGUSER="postgres"
PGPASSWORD="${POSTGRES_PASSWORD:-postgres}"
export PGPASSWORD

# Colores para el output
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

log_ok()   { echo -e "${GREEN}[OK]${NC} $1"; }
log_info() { echo -e "${YELLOW}[INFO]${NC} $1"; }
log_err()  { echo -e "${RED}[ERROR]${NC} $1"; exit 1; }

psql_exec() {
    psql -h "$PGHOST" -p "$PGPORT" -U "$PGUSER" -d "$PGDATABASE" \
         -v ON_ERROR_STOP=1 -f "$1"
}

echo ""
echo "=============================================="
echo "  Setup BD: bd_valentina_bolivar_thompson"
echo "=============================================="
echo ""

# 1. Verificar conexión
log_info "Verificando conexión a PostgreSQL..."
psql -h "$PGHOST" -p "$PGPORT" -U "$PGUSER" -d "$PGDATABASE" \
     -c "SELECT version();" > /dev/null 2>&1 \
     || log_err "No se puede conectar a PostgreSQL en $PGHOST:$PGPORT"
log_ok "Conexión exitosa"

# 2. Recrear esquema limpio para idempotencia
log_info "Limpiando esquema 'public'..."
psql -h "$PGHOST" -p "$PGPORT" -U "$PGUSER" -d "$PGDATABASE" \
     -c "DROP SCHEMA IF EXISTS public CASCADE; CREATE SCHEMA public;" > /dev/null
log_ok "Esquema limpio preparado"

# 3. DDL — Tablas, constraints, índices
log_info "Aplicando DDL (tablas, constraints, índices)..."
psql_exec "$DB_DIR/ddl.sql"
log_ok "DDL aplicado"

# 3. Funciones transaccionales
log_info "Aplicando funciones transaccionales..."
psql_exec "$DB_DIR/functions/messages.sql"
log_ok "Funciones aplicadas"

# 4. Procedimientos almacenados
log_info "Aplicando procedimientos almacenados..."
psql_exec "$DB_DIR/procedures/users.sql"
log_ok "Procedimientos aplicados"

# 5. Vistas
log_info "Aplicando vistas..."
psql_exec "$DB_DIR/views/conversations.sql"
log_ok "Vistas aplicadas"

# 6. Triggers
log_info "Aplicando triggers..."
psql_exec "$DB_DIR/triggers/embeddings.sql"
log_ok "Triggers aplicados"

# 7. RLS (Row Level Security)
log_info "Aplicando RLS y políticas de seguridad..."
psql_exec "$DB_DIR/rls.sql"
log_ok "RLS aplicado"

# 8. Seed de datos de prueba
log_info "Cargando seed de datos de prueba..."
# Prefer the Python that has psycopg2 installed
if command -v python3 > /dev/null && python3 -c "import psycopg2" 2>/dev/null; then
    PYTHON_BIN="python3"
elif [ -f "$ROOT_DIR/.venv/bin/python3" ]; then
    PYTHON_BIN="$ROOT_DIR/.venv/bin/python3"
else
    PYTHON_BIN="python3"
fi

"$PYTHON_BIN" "$SCRIPT_DIR/load_seed.py" \
    --host "$PGHOST" \
    --port "$PGPORT" \
    --dbname "$PGDATABASE" \
    --user "$PGUSER" \
    --password "$PGPASSWORD" \
    --seed "$DB_DIR/seed.json"
log_ok "Seed cargado"

echo ""
echo "=============================================="
log_ok "Base de datos configurada correctamente"
echo "=============================================="
echo ""
echo "  Siguiente paso: ejecutar los tests"
echo "  pytest tests/ -v"
echo ""
