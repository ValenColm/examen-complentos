#!/usr/bin/env bash
# ============================================================
# scripts/run_tests.sh
# Ejecuta la suite de pruebas de seguridad y lógica de negocio.
# Ideal para usar durante la sustentación.
# ============================================================

set -e

GREEN='\033[0;32m'
BLUE='\033[0;34m'
NC='\033[0m'

echo -e "${BLUE}============================================================${NC}"
echo -e "${BLUE}  Ejecutando Suite de Pruebas de Seguridad y Lógica (QA)  ${NC}"
echo -e "${BLUE}============================================================${NC}"
echo ""
echo "Conectando a PostgreSQL (Puerto 5433) como rw_app_role..."
echo "Validando políticas RLS y funciones transaccionales..."
echo ""

# Exportar variables para pytest
export PGHOST="127.0.0.1"
export PGPORT="5433"
export PGDATABASE="bd_valentina_bolivar_thompson"
export PGUSER="rw_app_role"
export PGPASSWORD="rw_test_pass"

# Ejecutar pytest activando el entorno virtual
source .venv/bin/activate
pytest tests/ -v --tb=short

echo ""
echo -e "${GREEN}✅ ¡Todas las pruebas han finalizado!${NC}"
