-- ============================================================
-- PROCEDIMIENTOS ALMACENADOS — Gestión de Usuarios
-- Requerimiento: mínimo dos procedimientos almacenados.
-- 1. Consulta de usuarios (con filtros)
-- 2. Edición y eliminación de usuarios
-- ============================================================


-- ============================================================
-- PROCEDIMIENTO 1: Consultar usuarios
-- Los admins ven todos los usuarios activos e inactivos.
-- Los members solo ven usuarios activos.
-- ============================================================
CREATE OR REPLACE PROCEDURE rw_get_users(
    p_filter_username  VARCHAR DEFAULT NULL,
    p_filter_role      VARCHAR DEFAULT NULL,
    p_filter_is_active BOOLEAN DEFAULT NULL
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_actor UUID;
    v_role  TEXT;
BEGIN
    v_actor := current_setting('app.current_user_id', true)::UUID;
    IF v_actor IS NULL THEN
        RAISE EXCEPTION 'Actor no autenticado' USING ERRCODE = 'P0001';
    END IF;

    SELECT rw_role INTO v_role FROM rw_users WHERE rw_id = v_actor;

    -- Nota: los procedimientos en PostgreSQL no retornan conjuntos de filas
    -- directamente. El resultado se obtiene con una vista temporal o el
    -- backend ejecuta SELECT directamente usando los mismos filtros.
    -- Aquí el procedimiento valida permisos y deja el contexto listo.

    IF v_role <> 'admin' AND p_filter_is_active = false THEN
        RAISE EXCEPTION 'Sin permiso para ver usuarios inactivos'
            USING ERRCODE = 'P0002';
    END IF;

    -- El backend usa rw_list_users() después de llamar este procedimiento
    -- para validar el contexto.
    RAISE NOTICE 'Consulta de usuarios autorizada para actor %', v_actor;
END;
$$;


-- ============================================================
-- FUNCIÓN auxiliar: listar usuarios (usada tras el procedimiento)
-- ============================================================
CREATE OR REPLACE FUNCTION rw_list_users(
    p_filter_username  VARCHAR DEFAULT NULL,
    p_filter_role      VARCHAR DEFAULT NULL,
    p_filter_is_active BOOLEAN DEFAULT NULL
)
RETURNS TABLE (
    rw_id         UUID,
    rw_email      TEXT,
    rw_username   TEXT,
    rw_full_name  TEXT,
    rw_role       TEXT,
    rw_is_active  BOOLEAN,
    rw_created_at TIMESTAMPTZ,
    rw_updated_at TIMESTAMPTZ
)
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_actor UUID;
    v_role  TEXT;
BEGIN
    v_actor := current_setting('app.current_user_id', true)::UUID;

    SELECT rw_users.rw_role INTO v_role
    FROM   rw_users
    WHERE  rw_users.rw_id = v_actor;

    RETURN QUERY
    SELECT u.rw_id,
           u.rw_email::TEXT,
           u.rw_username::TEXT,
           u.rw_full_name::TEXT,
           u.rw_role::TEXT,
           u.rw_is_active,
           u.rw_created_at,
           u.rw_updated_at
    FROM   rw_users u
    WHERE  -- Filtro de rol: admins ven inactivos, members solo activos
           (v_role = 'admin' OR u.rw_is_active = true)
      AND  -- Filtros opcionales
           (p_filter_username IS NULL OR u.rw_username ILIKE '%' || p_filter_username || '%')
      AND  (p_filter_role IS NULL OR u.rw_role = p_filter_role)
      AND  (p_filter_is_active IS NULL OR u.rw_is_active = p_filter_is_active)
    ORDER BY u.rw_created_at DESC;
END;
$$;


-- ============================================================
-- PROCEDIMIENTO 2: Editar usuario
-- Un admin puede editar cualquier usuario.
-- Un member solo puede editar su propio perfil.
-- Nunca permite cambiar la contraseña directamente desde aquí.
-- ============================================================
CREATE OR REPLACE PROCEDURE rw_edit_user(
    p_target_user_id UUID,
    p_full_name      VARCHAR DEFAULT NULL,
    p_username       VARCHAR DEFAULT NULL,
    p_role           VARCHAR DEFAULT NULL,
    p_is_active      BOOLEAN DEFAULT NULL
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_actor UUID;
    v_role  TEXT;
BEGIN
    v_actor := current_setting('app.current_user_id', true)::UUID;
    IF v_actor IS NULL THEN
        RAISE EXCEPTION 'Actor no autenticado' USING ERRCODE = 'P0001';
    END IF;

    SELECT rw_role INTO v_role FROM rw_users WHERE rw_id = v_actor;

    -- Regla: solo admin puede modificar otros usuarios o cambiar roles
    IF v_actor <> p_target_user_id AND v_role <> 'admin' THEN
        RAISE EXCEPTION 'Sin permiso para editar al usuario %', p_target_user_id
            USING ERRCODE = 'P0002';
    END IF;

    -- Regla: solo admin puede cambiar roles o activar/desactivar
    IF (p_role IS NOT NULL OR p_is_active IS NOT NULL) AND v_role <> 'admin' THEN
        RAISE EXCEPTION 'Sin permiso para cambiar rol o estado de activación'
            USING ERRCODE = 'P0002';
    END IF;

    -- Validar rol permitido
    IF p_role IS NOT NULL AND p_role NOT IN ('admin', 'member') THEN
        RAISE EXCEPTION 'Rol inválido: %. Permitidos: admin, member', p_role
            USING ERRCODE = 'P0004';
    END IF;

    -- Validar que el usuario objetivo existe
    IF NOT EXISTS (SELECT 1 FROM rw_users WHERE rw_id = p_target_user_id) THEN
        RAISE EXCEPTION 'Usuario % no encontrado', p_target_user_id
            USING ERRCODE = 'P0003';
    END IF;

    -- Aplicar actualizaciones solo de los campos no nulos
    UPDATE rw_users
    SET
        rw_full_name  = COALESCE(p_full_name,  rw_full_name),
        rw_username   = COALESCE(p_username,   rw_username),
        rw_role       = COALESCE(p_role,       rw_role),
        rw_is_active  = COALESCE(p_is_active,  rw_is_active),
        rw_updated_at = now()
    WHERE rw_id = p_target_user_id;

    RAISE NOTICE 'Usuario % actualizado por actor %', p_target_user_id, v_actor;
END;
$$;


-- ============================================================
-- PROCEDIMIENTO 3: Eliminar usuario (desactivación lógica)
-- No se borra físicamente. Se marca rw_is_active = false.
-- Solo admins pueden desactivar otros usuarios.
-- Un usuario no puede desactivarse a sí mismo.
-- ============================================================
CREATE OR REPLACE PROCEDURE rw_deactivate_user(p_target_user_id UUID)
LANGUAGE plpgsql
AS $$
DECLARE
    v_actor UUID;
    v_role  TEXT;
BEGIN
    v_actor := current_setting('app.current_user_id', true)::UUID;
    IF v_actor IS NULL THEN
        RAISE EXCEPTION 'Actor no autenticado' USING ERRCODE = 'P0001';
    END IF;

    SELECT rw_role INTO v_role FROM rw_users WHERE rw_id = v_actor;

    -- Regla: solo admins pueden desactivar usuarios
    IF v_role <> 'admin' THEN
        RAISE EXCEPTION 'Solo los administradores pueden desactivar usuarios'
            USING ERRCODE = 'P0002';
    END IF;

    -- Regla: un admin no puede desactivarse a sí mismo
    IF v_actor = p_target_user_id THEN
        RAISE EXCEPTION 'Un administrador no puede desactivar su propia cuenta'
            USING ERRCODE = 'P0005';
    END IF;

    -- Verificar que el usuario objetivo existe y está activo
    IF NOT EXISTS (
        SELECT 1 FROM rw_users
        WHERE rw_id = p_target_user_id AND rw_is_active = true
    ) THEN
        RAISE EXCEPTION 'Usuario % no encontrado o ya está desactivado', p_target_user_id
            USING ERRCODE = 'P0003';
    END IF;

    -- Desactivación lógica
    UPDATE rw_users
    SET    rw_is_active  = false,
           rw_updated_at = now()
    WHERE  rw_id = p_target_user_id;

    -- Revocar todos sus refresh tokens activos
    UPDATE rw_refresh_tokens
    SET    rw_is_revoked = true
    WHERE  rw_user_id   = p_target_user_id
      AND  rw_is_revoked = false;

    RAISE NOTICE 'Usuario % desactivado por admin %', p_target_user_id, v_actor;
END;
$$;
