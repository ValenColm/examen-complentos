"""
tests/test_functions.py
============================================================
Tests de las funciones transaccionales de mensajes.
Verifican el ciclo completo: crear → editar → eliminar lógico.
============================================================
"""
import pytest
import psycopg2
from conftest import Users, Channels, set_actor


class TestCreateMessage:

    def test_member_can_create_message(self, db):
        """Un miembro del canal puede crear un mensaje."""
        set_actor(db, Users.ANDRES)  # Andrés es miembro de 'general'

        db.execute(
            "SELECT * FROM rw_create_message(%s, %s)",
            (Channels.GENERAL, "Hola desde el test de Andrés")
        )
        msg = db.fetchone()

        assert msg is not None
        assert msg["rw_status"] == "sent"
        assert msg["rw_is_deleted"] is False
        assert msg["rw_sender_id"] == Users.ANDRES

    def test_non_member_cannot_create_message(self, db):
        """Un usuario no-miembro no puede crear mensajes en un canal ajeno."""
        set_actor(db, Users.LAURA)  # Laura NO es miembro de 'desarrollo'

        with pytest.raises(psycopg2.errors.NoDataFound) as exc_info:
            db.execute(
                "SELECT * FROM rw_create_message(%s, %s)",
                (Channels.DESARROLLO, "Intento de infiltración")
            )

        assert "Acceso denegado" in str(exc_info.value) or \
               "no es miembro" in str(exc_info.value)


class TestEditMessage:

    def test_author_can_edit_own_message(self, db):
        """El autor puede editar su propio mensaje."""
        # Primero crear un mensaje como Laura en 'general'
        set_actor(db, Users.LAURA)
        db.execute(
            "SELECT * FROM rw_create_message(%s, %s)",
            (Channels.GENERAL, "Mensaje original de Laura")
        )
        msg = db.fetchone()
        msg_id = msg["rw_id"]

        # Editar el mensaje
        db.execute(
            "SELECT * FROM rw_edit_message(%s, %s)",
            (msg_id, "Mensaje editado por Laura")
        )
        edited = db.fetchone()

        assert edited["rw_content"] == "Mensaje editado por Laura"
        assert edited["rw_edited_at"] is not None

    def test_other_user_cannot_edit_message(self, db):
        """Un usuario que no es el autor ni admin no puede editar el mensaje."""
        # Carlos crea un mensaje en 'general'
        set_actor(db, Users.CARLOS)
        db.execute(
            "SELECT * FROM rw_create_message(%s, %s)",
            (Channels.GENERAL, "Mensaje de Carlos en general")
        )
        msg = db.fetchone()
        msg_id = msg["rw_id"]

        # Andrés intenta editar el mensaje de Carlos (no es admin del canal)
        set_actor(db, Users.ANDRES)
        with pytest.raises(psycopg2.errors.NoDataFound) as exc_info:
            db.execute(
                "SELECT * FROM rw_edit_message(%s, %s)",
                (msg_id, "Edición no autorizada por Andrés")
            )

        assert "Sin permiso" in str(exc_info.value) or \
               "permiso" in str(exc_info.value).lower()


class TestDeleteMessage:

    def test_logical_delete_preserves_content(self, db):
        """
        La eliminación lógica cambia rw_is_deleted = true
        pero el contenido se preserva en la base de datos.
        """
        # Carlos crea un mensaje
        set_actor(db, Users.CARLOS)
        db.execute(
            "SELECT * FROM rw_create_message(%s, %s)",
            (Channels.GENERAL, "Mensaje que será eliminado lógicamente")
        )
        msg      = db.fetchone()
        msg_id   = msg["rw_id"]
        content  = msg["rw_content"]

        # Eliminar lógicamente
        db.execute("SELECT * FROM rw_delete_message(%s)", (msg_id,))
        deleted = db.fetchone()

        assert deleted["rw_is_deleted"] is True
        # El contenido se PRESERVA (no se borra físicamente)
        assert deleted["rw_content"] == content

    def test_deleted_message_not_in_history(self, db):
        """
        Un mensaje eliminado lógicamente no aparece
        en rw_get_channel_messages.
        """
        set_actor(db, Users.CARLOS)

        # Crear y eliminar un mensaje
        db.execute(
            "SELECT * FROM rw_create_message(%s, %s)",
            (Channels.GENERAL, "Este mensaje se elimina del historial")
        )
        msg    = db.fetchone()
        msg_id = msg["rw_id"]

        db.execute("SELECT * FROM rw_delete_message(%s)", (msg_id,))

        # Verificar que no aparece en el historial
        db.execute(
            "SELECT * FROM rw_get_channel_messages(%s, %s)",
            (Channels.GENERAL, 100)
        )
        history = db.fetchall()
        history_ids = [str(r["rw_id"]) for r in history]

        assert str(msg_id) not in history_ids, (
            "El mensaje eliminado lógicamente no debe aparecer en el historial."
        )

    def test_physical_delete_is_not_allowed(self, db):
        """
        Verificar que DELETE físico no está permitido
        para el rol de aplicación (rw_app_role).
        Nota: este test asume que se ejecuta con el rol rw_app_role,
        no con el superuser. Se documenta como test conceptual.
        """
        # Con el superuser podemos hacer DELETE, pero en producción
        # el rol rw_app_role no tiene permiso de DELETE en rw_messages.
        # Este test documenta la restricción.
        pytest.skip(
            "El DELETE físico está restringido a nivel de GRANT en producción. "
            "Verificar con: REVOKE DELETE ON rw_messages FROM rw_app_role"
        )


class TestKeysetPagination:

    def test_keyset_pagination_no_offset(self, db):
        """
        Verificar que rw_get_channel_messages usa keyset pagination
        (sin OFFSET) y no retorna duplicados entre páginas.
        """
        set_actor(db, Users.CARLOS)

        # Primera página (límite 2)
        db.execute(
            "SELECT * FROM rw_get_channel_messages(%s, %s, NULL, NULL)",
            (Channels.GENERAL, 2)
        )
        page1 = db.fetchall()
        assert len(page1) <= 2

        if len(page1) == 2:
            # Cursor del último elemento de la página 1
            last = page1[-1]
            cursor_created_at = last["rw_created_at"]
            cursor_id         = last["rw_id"]

            # Segunda página usando el cursor
            db.execute(
                "SELECT * FROM rw_get_channel_messages(%s, %s, %s, %s)",
                (Channels.GENERAL, 2, cursor_created_at, cursor_id)
            )
            page2 = db.fetchall()

            # Verificar que no hay duplicados entre páginas
            page1_ids = {str(r["rw_id"]) for r in page1}
            page2_ids = {str(r["rw_id"]) for r in page2}
            overlap = page1_ids & page2_ids

            assert len(overlap) == 0, (
                f"Keyset pagination retornó duplicados entre páginas: {overlap}"
            )


class TestSearchMessages:

    def test_search_returns_highlights(self, db):
        """La búsqueda retorna el término resaltado con <mark>."""
        set_actor(db, Users.CARLOS)

        db.execute(
            "SELECT * FROM rw_search_messages(%s, %s)",
            ("deploy", 10)
        )
        rows = db.fetchall()

        if rows:
            # Al menos un resultado debe tener el highlight
            highlighted = [r for r in rows if "<mark>" in (r["rw_highlight"] or "")]
            assert len(highlighted) > 0, (
                "La búsqueda debería resaltar el término con <mark>."
            )

    def test_search_respects_rls_laura(self, db):
        """
        Laura busca 'deploy' pero no debe encontrar resultados
        del canal 'desarrollo' donde no es miembro.
        """
        set_actor(db, Users.LAURA)

        db.execute(
            "SELECT * FROM rw_search_messages(%s, %s)",
            ("deploy viernes", 10)
        )
        rows = db.fetchall()

        desarrollo_results = [
            r for r in rows if r["rw_channel_id"] == Channels.DESARROLLO
        ]

        assert len(desarrollo_results) == 0, (
            f"FALLO DE SEGURIDAD: La búsqueda retornó {len(desarrollo_results)} "
            f"resultado(s) del canal 'desarrollo' para Laura."
        )
