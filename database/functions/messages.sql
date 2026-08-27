-- ============================================================
-- FUNCIONES TRANSACCIONALES — Mensajes
-- Plataforma de Mensajería Segura
-- Todas las operaciones validan permisos en PostgreSQL.
-- El actor se lee de app.current_user_id fijado por la transacción.
-- ============================================================


-- ============================================================
-- HELPER: obtener el UUID del actor actual desde la configuración
-- de sesión. Lanza excepción si no está definido.
-- ============================================================
CREATE OR REPLACE FUNCTION rw_get_current_user_id()
RETURNS UUID
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_user_id UUID;
BEGIN
    v_user_id := current_setting('app.current_user_id', true)::UUID;
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'app.current_user_id no está definido en la sesión'
            USING ERRCODE = 'P0001';
    END IF;
    RETURN v_user_id;
EXCEPTION
    WHEN invalid_text_representation THEN
        RAISE EXCEPTION 'app.current_user_id contiene un UUID inválido'
            USING ERRCODE = 'P0001';
END;
$$;


-- ============================================================
-- HELPER: verificar que el actor es miembro del canal.
-- Lanza excepción si no lo es.
-- ============================================================
CREATE OR REPLACE FUNCTION rw_assert_channel_member(p_channel_id UUID)
RETURNS VOID
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_actor UUID := rw_get_current_user_id();
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM rw_channel_members
        WHERE rw_user_id    = v_actor
          AND rw_channel_id = p_channel_id
    ) THEN
        RAISE EXCEPTION 'Acceso denegado: el usuario no es miembro del canal %', p_channel_id
            USING ERRCODE = 'P0002';
    END IF;
END;
$$;


-- ============================================================
-- HELPER: verificar que el actor es el autor del mensaje
-- o es admin del canal. Lanza excepción si no tiene permiso.
-- ============================================================
CREATE OR REPLACE FUNCTION rw_assert_message_owner_or_admin(p_message_id UUID)
RETURNS UUID   -- devuelve rw_channel_id del mensaje
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_actor      UUID := rw_get_current_user_id();
    v_sender_id  UUID;
    v_channel_id UUID;
    v_is_admin   BOOLEAN;
BEGIN
    SELECT rw_sender_id, rw_channel_id
    INTO   v_sender_id, v_channel_id
    FROM   rw_messages
    WHERE  rw_id = p_message_id
      AND  rw_is_deleted = false;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Mensaje % no encontrado o ya eliminado', p_message_id
            USING ERRCODE = 'P0003';
    END IF;

    -- Verificar membresía primero
    PERFORM rw_assert_channel_member(v_channel_id);

    -- El actor debe ser autor o admin del canal
    SELECT EXISTS (
        SELECT 1
        FROM rw_channel_members
        WHERE rw_user_id    = v_actor
          AND rw_channel_id = v_channel_id
          AND rw_role       = 'admin'
    ) INTO v_is_admin;

    IF v_actor <> v_sender_id AND NOT v_is_admin THEN
        RAISE EXCEPTION 'Sin permiso para modificar el mensaje %', p_message_id
            USING ERRCODE = 'P0002';
    END IF;

    RETURN v_channel_id;
END;
$$;


-- ============================================================
-- FUNCIÓN 1: Crear mensaje
-- Valida membresía, inserta el mensaje como 'pending' y lo
-- transiciona a 'sent' de forma atómica.
-- ============================================================
CREATE OR REPLACE FUNCTION rw_create_message(
    p_channel_id UUID,
    p_content    TEXT
)
RETURNS rw_messages
LANGUAGE plpgsql
AS $$
DECLARE
    v_actor UUID := rw_get_current_user_id();
    v_msg   rw_messages;
BEGIN
    -- 1. Validar membresía
    PERFORM rw_assert_channel_member(p_channel_id);

    -- 2. Insertar como pending
    INSERT INTO rw_messages (
        rw_channel_id,
        rw_sender_id,
        rw_content,
        rw_status
    ) VALUES (
        p_channel_id,
        v_actor,
        p_content,
        'pending'
    )
    RETURNING * INTO v_msg;

    -- 3. Transicionar a sent (atómico dentro de la misma transacción)
    UPDATE rw_messages
    SET    rw_status     = 'sent',
           rw_updated_at = now()
    WHERE  rw_id = v_msg.rw_id
    RETURNING * INTO v_msg;

    RETURN v_msg;

EXCEPTION
    WHEN OTHERS THEN
        -- Marcar como failed si algo falla
        IF v_msg.rw_id IS NOT NULL THEN
            UPDATE rw_messages
            SET    rw_status     = 'failed',
                   rw_updated_at = now()
            WHERE  rw_id = v_msg.rw_id;
        END IF;
        RAISE;
END;
$$;


-- ============================================================
-- FUNCIÓN 2: Editar mensaje
-- Solo el autor o admin del canal puede editar.
-- Preserva rw_edited_at para auditoría.
-- ============================================================
CREATE OR REPLACE FUNCTION rw_edit_message(
    p_message_id UUID,
    p_new_content TEXT
)
RETURNS rw_messages
LANGUAGE plpgsql
AS $$
DECLARE
    v_channel_id UUID;
    v_msg        rw_messages;
BEGIN
    -- 1. Validar permisos (lanza excepción si no tiene acceso)
    v_channel_id := rw_assert_message_owner_or_admin(p_message_id);

    -- 2. Actualizar contenido y marcar como editado
    UPDATE rw_messages
    SET    rw_content    = p_new_content,
           rw_edited_at  = now(),
           rw_updated_at = now()
    WHERE  rw_id       = p_message_id
      AND  rw_is_deleted = false
    RETURNING * INTO v_msg;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'No se pudo editar el mensaje %', p_message_id
            USING ERRCODE = 'P0003';
    END IF;

    -- 3. Marcar el embedding como stale para regeneración
    UPDATE rw_message_embeddings
    SET    rw_is_stale   = true,
           rw_updated_at = now()
    WHERE  rw_message_id = p_message_id;

    RETURN v_msg;
END;
$$;


-- ============================================================
-- FUNCIÓN 3: Eliminar mensaje (lógicamente)
-- Prohíbe DELETE físico. Cambia rw_is_deleted = true.
-- ============================================================
CREATE OR REPLACE FUNCTION rw_delete_message(p_message_id UUID)
RETURNS rw_messages
LANGUAGE plpgsql
AS $$
DECLARE
    v_msg rw_messages;
BEGIN
    -- 1. Validar permisos
    PERFORM rw_assert_message_owner_or_admin(p_message_id);

    -- 2. Eliminación lógica
    UPDATE rw_messages
    SET    rw_is_deleted = true,
           rw_updated_at = now()
    WHERE  rw_id         = p_message_id
      AND  rw_is_deleted = false
    RETURNING * INTO v_msg;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Mensaje % no encontrado o ya eliminado', p_message_id
            USING ERRCODE = 'P0003';
    END IF;

    RETURN v_msg;
END;
$$;


-- ============================================================
-- FUNCIÓN 4 (Consulta 1): Historial de mensajes con keyset pagination
-- Sin OFFSET. Cursor compuesto (rw_created_at, rw_id).
-- ============================================================
DROP FUNCTION IF EXISTS rw_get_channel_messages(UUID, INT, TIMESTAMPTZ, UUID);

CREATE OR REPLACE FUNCTION rw_get_channel_messages(
    p_channel_id       UUID,
    p_limit            INT          DEFAULT 50,
    p_cursor_created_at TIMESTAMPTZ DEFAULT NULL,
    p_cursor_id         UUID        DEFAULT NULL
)
RETURNS TABLE (
    rw_id          UUID,
    rw_channel_id  UUID,
    rw_sender_id   UUID,
    rw_content     TEXT,
    rw_status      VARCHAR,
    rw_is_deleted  BOOLEAN,
    rw_edited_at   TIMESTAMPTZ,
    rw_created_at  TIMESTAMPTZ,
    rw_updated_at  TIMESTAMPTZ,
    rw_sender_name TEXT
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
AS $$
BEGIN
    -- Validar membresía antes de retornar datos
    PERFORM rw_assert_channel_member(p_channel_id);

    RETURN QUERY
    SELECT m.rw_id,
           m.rw_channel_id,
           m.rw_sender_id,
           m.rw_content,
           m.rw_status,
           m.rw_is_deleted,
           m.rw_edited_at,
           m.rw_created_at,
           m.rw_updated_at,
           COALESCE(u.rw_full_name, u.rw_username, 'Usuario')::TEXT AS rw_sender_name
    FROM   rw_messages m
    LEFT JOIN rw_users u ON u.rw_id = m.rw_sender_id
    WHERE  m.rw_channel_id = p_channel_id
      AND  m.rw_is_deleted = false
      -- Keyset pagination: avanzar más allá del cursor
      AND  (
               p_cursor_created_at IS NULL
               OR (m.rw_created_at, m.rw_id) < (p_cursor_created_at, p_cursor_id)
           )
    ORDER BY m.rw_created_at DESC, m.rw_id DESC
    LIMIT  p_limit;
END;
$$;


-- ============================================================
-- FUNCIÓN 5 (Consulta 2): Búsqueda de mensajes con resaltado
-- Usa ts_headline para resaltar el término encontrado.
-- Respeta membresía del actor (RLS + filtro explícito).
-- ============================================================
CREATE OR REPLACE FUNCTION rw_search_messages(
    p_query TEXT,
    p_limit INT DEFAULT 20
)
RETURNS TABLE (
    rw_id         UUID,
    rw_channel_id UUID,
    rw_sender_id  UUID,
    rw_content    TEXT,
    rw_highlight  TEXT,
    rw_created_at TIMESTAMPTZ
)
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_actor UUID := rw_get_current_user_id();
BEGIN
    RETURN QUERY
    SELECT m.rw_id,
           m.rw_channel_id,
           m.rw_sender_id,
           m.rw_content,
           ts_headline(
               'spanish',
               m.rw_content,
               plainto_tsquery('spanish', p_query),
               'StartSel=<mark>, StopSel=</mark>, MaxWords=35, MinWords=15'
           ) AS rw_highlight,
           m.rw_created_at
    FROM   rw_messages m
    -- Solo canales donde el actor es miembro (doble capa: función + RLS)
    JOIN   rw_channel_members cm
           ON cm.rw_channel_id = m.rw_channel_id
          AND cm.rw_user_id    = v_actor
    WHERE  m.rw_is_deleted = false
      AND  to_tsvector('spanish', m.rw_content) @@ plainto_tsquery('spanish', p_query)
    ORDER BY ts_rank(to_tsvector('spanish', m.rw_content),
                     plainto_tsquery('spanish', p_query)) DESC
    LIMIT  p_limit;
END;
$$;


-- ============================================================
-- FUNCIÓN 6 (Consulta 3): Contexto del copiloto
-- Solo mensajes de canales donde el actor es miembro.
-- Nunca retorna mensajes de canales ajenos.
-- ============================================================
CREATE OR REPLACE FUNCTION rw_get_copilot_context(
    p_query     TEXT,
    p_limit     INT DEFAULT 10
)
RETURNS TABLE (
    rw_message_id  UUID,
    rw_channel_id  UUID,
    rw_content     TEXT,
    rw_sender_name TEXT,
    rw_created_at  TIMESTAMPTZ,
    rw_similarity  FLOAT
)
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_actor UUID := rw_get_current_user_id();
BEGIN
    -- Nota: la búsqueda vectorial real se ejecuta desde el backend
    -- pasando el embedding generado. Esta función hace la búsqueda
    -- full-text segura como fallback o complemento.
    RETURN QUERY
    SELECT m.rw_id                        AS rw_message_id,
           m.rw_channel_id,
           m.rw_content,
           u.rw_full_name::TEXT           AS rw_sender_name,
           m.rw_created_at,
           ts_rank(
               to_tsvector('spanish', m.rw_content),
               plainto_tsquery('spanish', p_query)
           )::FLOAT                       AS rw_similarity
    FROM   rw_messages m
    JOIN   rw_users u
           ON u.rw_id = m.rw_sender_id
    -- Filtro de seguridad: solo canales del actor
    JOIN   rw_channel_members cm
           ON cm.rw_channel_id = m.rw_channel_id
          AND cm.rw_user_id    = v_actor
    WHERE  m.rw_is_deleted = false
      AND  to_tsvector('spanish', m.rw_content) @@ plainto_tsquery('spanish', p_query)
    ORDER BY rw_similarity DESC
    LIMIT  p_limit;
END;
$$;


-- ============================================================
-- FUNCIÓN 7 (Consulta 4): Consumo acumulado del copiloto
-- por usuario. Solo admins o el propio usuario pueden verlo.
-- ============================================================
CREATE OR REPLACE FUNCTION rw_get_copilot_usage_summary()
RETURNS TABLE (
    rw_user_id    UUID,
    rw_username   TEXT,
    rw_full_name  TEXT,
    total_queries BIGINT,
    total_tokens  BIGINT
)
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_actor UUID := rw_get_current_user_id();
    v_role  TEXT;
BEGIN
    SELECT rw_role INTO v_role FROM rw_users WHERE rw_id = v_actor;

    IF v_role = 'admin' THEN
        -- Los admins ven el consumo de todos los usuarios
        RETURN QUERY
        SELECT u.rw_id,
               u.rw_username::TEXT,
               u.rw_full_name::TEXT,
               COUNT(cu.rw_id)::BIGINT         AS total_queries,
               COALESCE(SUM(cu.rw_tokens_used), 0)::BIGINT AS total_tokens
        FROM   rw_users u
        LEFT JOIN rw_copilot_usage cu ON cu.rw_user_id = u.rw_id
        GROUP BY u.rw_id, u.rw_username, u.rw_full_name
        ORDER BY total_tokens DESC;
    ELSE
        -- Los miembros solo ven su propio consumo
        RETURN QUERY
        SELECT u.rw_id,
               u.rw_username::TEXT,
               u.rw_full_name::TEXT,
               COUNT(cu.rw_id)::BIGINT         AS total_queries,
               COALESCE(SUM(cu.rw_tokens_used), 0)::BIGINT AS total_tokens
        FROM   rw_users u
        LEFT JOIN rw_copilot_usage cu ON cu.rw_user_id = u.rw_id
        WHERE  u.rw_id = v_actor
        GROUP BY u.rw_id, u.rw_username, u.rw_full_name;
    END IF;
END;
$$;
