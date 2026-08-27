"""
tests/test_rls_security.py
============================================================
Tests OBLIGATORIOS de seguridad contra PostgreSQL REAL.
NO usa mocks — el assessment lo exige explícitamente.

Test 1: Usuario no-miembro es rechazado al acceder a un canal.
Test 2: No se retornan mensajes de canales privados ajenos.
Test 3 (recomendado): Copiloto RAG respeta permisos.

Datos del seed:
  - Laura  → miembro de: general, recursos-humanos
             NO miembro de: desarrollo  ← clave para los tests
  - Carlos → miembro de: general, desarrollo
             NO miembro de: recursos-humanos
  - Andrés → miembro de: general, desarrollo
             NO miembro de: recursos-humanos
============================================================
"""
import pytest
import psycopg2
from conftest import Users, Channels, set_actor


# ============================================================
# TEST 1 (OBLIGATORIO)
# Un usuario NO miembro de un canal no puede ver sus mensajes.
# Actor: Laura — Canal: desarrollo (privado, Laura NO es miembro)
# Resultado esperado: 0 filas
# ============================================================
class TestRLSNonMemberRejected:

    def test_laura_cannot_see_desarrollo_messages(self, db):
        """
        Laura NO es miembro del canal 'desarrollo'.
        Con RLS activo, SELECT sobre rw_messages del canal desarrollo
        debe retornar 0 filas para Laura.
        """
        set_actor(db, Users.LAURA)

        db.execute(
            """
            SELECT rw_id, rw_content
            FROM   rw_messages
            WHERE  rw_channel_id = %s
              AND  rw_is_deleted = false
            """,
            (Channels.DESARROLLO,)
        )
        rows = db.fetchall()

        assert len(rows) == 0, (
            f"FALLO DE SEGURIDAD: Laura obtuvo {len(rows)} mensaje(s) del canal "
            f"'desarrollo' al que NO pertenece. RLS no está funcionando."
        )

    def test_carlos_cannot_see_rrhh_messages(self, db):
        """
        Carlos NO es miembro del canal 'recursos-humanos'.
        Con RLS activo, SELECT sobre rw_messages del canal rrhh
        debe retornar 0 filas para Carlos.
        """
        set_actor(db, Users.CARLOS)

        db.execute(
            """
            SELECT rw_id, rw_content
            FROM   rw_messages
            WHERE  rw_channel_id = %s
              AND  rw_is_deleted = false
            """,
            (Channels.RRHH,)
        )
        rows = db.fetchall()

        assert len(rows) == 0, (
            f"FALLO DE SEGURIDAD: Carlos obtuvo {len(rows)} mensaje(s) del canal "
            f"'recursos-humanos' al que NO pertenece. RLS no está funcionando."
        )

    def test_andres_cannot_see_rrhh_messages(self, db):
        """
        Andrés NO es miembro del canal 'recursos-humanos'.
        """
        set_actor(db, Users.ANDRES)

        db.execute(
            "SELECT COUNT(*) AS cnt FROM rw_messages WHERE rw_channel_id = %s",
            (Channels.RRHH,)
        )
        result = db.fetchone()
        assert result["cnt"] == 0, (
            f"FALLO DE SEGURIDAD: Andrés ve {result['cnt']} mensaje(s) de rrhh."
        )

    def test_member_can_see_own_channel_messages(self, db):
        """
        Verificación positiva: Laura SÍ puede ver mensajes
        del canal 'general' donde ES miembro.
        """
        set_actor(db, Users.LAURA)

        db.execute(
            """
            SELECT COUNT(*) AS cnt
            FROM   rw_messages
            WHERE  rw_channel_id = %s
              AND  rw_is_deleted = false
            """,
            (Channels.GENERAL,)
        )
        result = db.fetchone()
        assert result["cnt"] > 0, (
            "Laura debería ver mensajes del canal 'general' donde SÍ es miembro."
        )


# ============================================================
# TEST 2 (OBLIGATORIO)
# Mensajes de canales privados ajenos no aparecen en SELECT global.
# Actor: Laura — hace SELECT * FROM rw_messages sin filtro de canal.
# Resultado esperado: solo mensajes de sus canales (general + rrhh).
# ============================================================
class TestRLSPrivateChannelMessages:

    def test_laura_global_select_excludes_desarrollo(self, db):
        """
        Laura hace un SELECT global de mensajes.
        NO debe ver ningún mensaje del canal 'desarrollo' (canal privado ajeno).
        """
        set_actor(db, Users.LAURA)

        db.execute(
            """
            SELECT rw_id, rw_channel_id, rw_content
            FROM   rw_messages
            WHERE  rw_is_deleted = false
            """
        )
        rows = db.fetchall()

        # Verificar que ningún mensaje viene del canal 'desarrollo'
        desarrollo_messages = [
            r for r in rows if r["rw_channel_id"] == Channels.DESARROLLO
        ]

        assert len(desarrollo_messages) == 0, (
            f"FALLO DE SEGURIDAD: Laura ve {len(desarrollo_messages)} mensaje(s) del "
            f"canal privado 'desarrollo' en un SELECT global. "
            f"Mensajes filtrados correctamente del canal general: {len(rows)}"
        )

    def test_carlos_global_select_excludes_rrhh(self, db):
        """
        Carlos hace un SELECT global de mensajes.
        NO debe ver ningún mensaje del canal 'recursos-humanos'.
        """
        set_actor(db, Users.CARLOS)

        db.execute(
            "SELECT rw_id, rw_channel_id FROM rw_messages WHERE rw_is_deleted = false"
        )
        rows = db.fetchall()

        rrhh_messages = [r for r in rows if r["rw_channel_id"] == Channels.RRHH]

        assert len(rrhh_messages) == 0, (
            f"FALLO DE SEGURIDAD: Carlos ve {len(rrhh_messages)} mensaje(s) de "
            f"'recursos-humanos' en un SELECT global."
        )

    def test_channels_visible_only_own(self, db):
        """
        Laura solo debe ver los canales donde es miembro:
        general y recursos-humanos. NO debe ver 'desarrollo'.
        """
        set_actor(db, Users.LAURA)

        db.execute("SELECT rw_id, rw_name FROM rw_channels ORDER BY rw_name")
        rows = db.fetchall()

        channel_ids = {str(r["rw_id"]) for r in rows}

        assert Channels.DESARROLLO not in channel_ids, (
            f"FALLO DE SEGURIDAD: Laura ve el canal 'desarrollo' en rw_channels. "
            f"Canales visibles: {[r['rw_name'] for r in rows]}"
        )

        assert Channels.GENERAL in channel_ids, (
            "Laura debería ver el canal 'general'."
        )

        assert Channels.RRHH in channel_ids, (
            "Laura debería ver el canal 'recursos-humanos'."
        )


# ============================================================
# TEST 3 (RECOMENDADO — assessment lo sugiere)
# El copiloto RAG respeta permisos: no retorna contexto
# de canales donde el actor NO es miembro.
# ============================================================
class TestCopilotRespectesPermissions:

    def test_laura_copilot_cannot_retrieve_desarrollo_context(self, db):
        """
        Laura pregunta sobre 'deploy a producción'.
        La función rw_get_copilot_context solo debe buscar en canales
        donde Laura ES miembro. No debe encontrar nada de 'desarrollo'.
        """
        set_actor(db, Users.LAURA)

        db.execute(
            "SELECT * FROM rw_get_copilot_context(%s, %s)",
            ("deploy producción viernes", 10)
        )
        rows = db.fetchall()

        # Ningún resultado debe venir del canal 'desarrollo'
        desarrollo_results = [
            r for r in rows if r["rw_channel_id"] == Channels.DESARROLLO
        ]

        assert len(desarrollo_results) == 0, (
            f"FALLO DE SEGURIDAD RAG: El copiloto retornó {len(desarrollo_results)} "
            f"resultado(s) del canal 'desarrollo' para Laura, que NO es miembro."
        )

    def test_carlos_copilot_can_retrieve_desarrollo_context(self, db):
        """
        Verificación positiva: Carlos SÍ puede obtener contexto
        del canal 'desarrollo' donde ES miembro.
        """
        set_actor(db, Users.CARLOS)

        db.execute(
            "SELECT * FROM rw_get_copilot_context(%s, %s)",
            ("deploy producción viernes", 10)
        )
        rows = db.fetchall()

        # Carlos debería encontrar el mensaje del deploy en 'desarrollo'
        desarrollo_results = [
            r for r in rows if r["rw_channel_id"] == Channels.DESARROLLO
        ]

        assert len(desarrollo_results) > 0, (
            "Carlos debería poder recuperar contexto del canal 'desarrollo' "
            "donde SÍ es miembro. Verificar que el seed tiene el mensaje correcto."
        )
