"""
tests/conftest.py
Configuración de pytest: conexión real a PostgreSQL.
NO usa mocks. El assessment exige tests contra PostgreSQL real.
"""
import os
import pytest
import psycopg2
import psycopg2.extras


# ----------------------------------------------------------------
# IDs del seed.json — usados en los tests
# ----------------------------------------------------------------
class Users:
    CARLOS  = "a1b2c3d4-e5f6-7890-abcd-ef1234567890"   # admin, general + desarrollo
    LAURA   = "b2c3d4e5-f6a7-8901-bcde-f12345678901"   # member, general + rr.hh.
    ANDRES  = "c3d4e5f6-a7b8-9012-cdef-123456789012"   # member, general + desarrollo
    MARIA   = "d4e5f6a7-b8c9-0123-defa-234567890123"   # member inactivo, rr.hh.


class Channels:
    GENERAL    = "11111111-1111-1111-1111-111111111111"
    DESARROLLO = "22222222-2222-2222-2222-222222222222"   # privado
    RRHH       = "33333333-3333-3333-3333-333333333333"   # privado


# ----------------------------------------------------------------
# Conexión superuser (para poder hacer SET LOCAL sin rol restringido)
# ----------------------------------------------------------------
@pytest.fixture(scope="session")
def db_superuser():
    """
    Conexión como rw_app_role (SIN BYPASSRLS) a PostgreSQL real.
    Este rol es el que usa la aplicación — RLS SE APLICA.
    Variables de entorno:
      PGHOST, PGPORT, PGDATABASE
    """
    conn = psycopg2.connect(
        host    = os.getenv("PGHOST",     "localhost"),
        port    = int(os.getenv("PGPORT", "5433")),
        dbname  = os.getenv("PGDATABASE", "bd_valentina_bolivar_thompson"),
        user    = "rw_app_role",        # SIN BYPASSRLS — RLS se aplica
        password= "rw_test_pass",
    )
    conn.autocommit = False
    yield conn
    conn.close()


@pytest.fixture
def db(db_superuser):
    """
    Fixture por test: abre una transacción, la expone al test
    y hace ROLLBACK al final para no contaminar otros tests.
    """
    with db_superuser.cursor(cursor_factory=psycopg2.extras.RealDictCursor) as cur:
        yield cur
    db_superuser.rollback()


def set_actor(cur, user_id: str):
    """Helper: fija el actor en la transacción (simula lo que hace el backend)."""
    cur.execute("SELECT set_config('app.current_user_id', %s, true)", (user_id,))
