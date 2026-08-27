-- ============================================================
-- ROW LEVEL SECURITY (RLS)
-- Plataforma de Mensajería Segura
-- Requisito: rol de aplicación sin BYPASSRLS,
-- actor fijado por transacción con app.current_user_id.
-- ============================================================


-- ============================================================
-- 1. CREAR ROL DE APLICACIÓN
-- Este rol es el único que usa el backend para conectarse a PostgreSQL.
-- NO tiene BYPASSRLS — está sujeto a todas las políticas RLS.
-- NO tiene CREATEDB ni CREATEROLE — principio de mínimo privilegio.
-- ============================================================
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'rw_app_role') THEN
        CREATE ROLE rw_app_role
            LOGIN
            PASSWORD 'rw_test_pass'
            NOSUPERUSER
            NOCREATEDB
            NOCREATEROLE
            NOINHERIT
            -- SIN BYPASSRLS: el rol está sujeto a las políticas RLS
            NOREPLICATION;

        RAISE NOTICE 'Rol rw_app_role creado correctamente.';
    ELSE
        RAISE NOTICE 'Rol rw_app_role ya existe, se omite la creación.';
    END IF;
END;
$$;

-- ============================================================
-- 2. OTORGAR PERMISOS AL ROL DE APLICACIÓN
-- Solo los permisos mínimos necesarios para operar.
-- ============================================================

-- Conexión a la base de datos (ejecutar desde el rol superuser)
-- GRANT CONNECT ON DATABASE bd_valentina_bolivar_thompson TO rw_app_role;

-- Permiso de uso del esquema público
GRANT USAGE ON SCHEMA public TO rw_app_role;

-- Permisos por tabla (nunca DELETE físico en rw_messages)
GRANT SELECT, INSERT, UPDATE        ON rw_users              TO rw_app_role;
GRANT SELECT, INSERT, UPDATE        ON rw_channels            TO rw_app_role;
GRANT SELECT, INSERT, UPDATE, DELETE ON rw_channel_members   TO rw_app_role;
GRANT SELECT, INSERT, UPDATE        ON rw_messages            TO rw_app_role;
-- Nota: NO se otorga DELETE en rw_messages — la eliminación es lógica.
GRANT SELECT, INSERT, UPDATE, DELETE ON rw_message_embeddings TO rw_app_role;
GRANT SELECT, INSERT, UPDATE, DELETE ON rw_refresh_tokens     TO rw_app_role;
GRANT SELECT, INSERT                 ON rw_copilot_usage      TO rw_app_role;

-- Permiso para ejecutar las funciones y procedimientos
GRANT EXECUTE ON ALL FUNCTIONS  IN SCHEMA public TO rw_app_role;
GRANT EXECUTE ON ALL PROCEDURES IN SCHEMA public TO rw_app_role;


-- ============================================================
-- 3. ACTIVAR ROW LEVEL SECURITY EN LAS TABLAS CRÍTICAS
-- ============================================================

ALTER TABLE rw_channels        ENABLE ROW LEVEL SECURITY;
ALTER TABLE rw_channel_members ENABLE ROW LEVEL SECURITY;
ALTER TABLE rw_messages        ENABLE ROW LEVEL SECURITY;

-- FORCE: aplica RLS incluso al dueño de la tabla.
-- Esto garantiza que ni el propio owner puede bypasear las políticas.
ALTER TABLE rw_channels        FORCE ROW LEVEL SECURITY;
ALTER TABLE rw_channel_members FORCE ROW LEVEL SECURITY;
ALTER TABLE rw_messages        FORCE ROW LEVEL SECURITY;


-- ============================================================
-- 4. POLÍTICAS RLS — rw_channel_members
-- Un usuario solo puede ver sus propias membresías.
-- ============================================================

-- Eliminar políticas anteriores si existen (para re-ejecutabilidad)
DROP POLICY IF EXISTS rls_channel_members_select ON rw_channel_members;
DROP POLICY IF EXISTS rls_channel_members_insert ON rw_channel_members;
DROP POLICY IF EXISTS rls_channel_members_update ON rw_channel_members;
DROP POLICY IF EXISTS rls_channel_members_delete ON rw_channel_members;

-- SELECT: un usuario solo ve sus propias membresías
CREATE POLICY rls_channel_members_select
    ON rw_channel_members
    FOR SELECT
    USING (
        rw_user_id = current_setting('app.current_user_id', true)::UUID
    );

-- INSERT: un admin puede agregar miembros; un member no puede
CREATE POLICY rls_channel_members_insert
    ON rw_channel_members
    FOR INSERT
    WITH CHECK (
        EXISTS (
            SELECT 1 FROM rw_users
            WHERE rw_id   = current_setting('app.current_user_id', true)::UUID
              AND rw_role  = 'admin'
              AND rw_is_active = true
        )
    );

-- UPDATE / DELETE: solo admins
CREATE POLICY rls_channel_members_update
    ON rw_channel_members
    FOR UPDATE
    USING (
        EXISTS (
            SELECT 1 FROM rw_users
            WHERE rw_id   = current_setting('app.current_user_id', true)::UUID
              AND rw_role  = 'admin'
              AND rw_is_active = true
        )
    );

CREATE POLICY rls_channel_members_delete
    ON rw_channel_members
    FOR DELETE
    USING (
        EXISTS (
            SELECT 1 FROM rw_users
            WHERE rw_id   = current_setting('app.current_user_id', true)::UUID
              AND rw_role  = 'admin'
              AND rw_is_active = true
        )
    );


-- ============================================================
-- 5. POLÍTICAS RLS — rw_channels
-- Un usuario solo puede ver canales donde tiene membresía.
-- ============================================================

DROP POLICY IF EXISTS rls_channels_select ON rw_channels;
DROP POLICY IF EXISTS rls_channels_insert ON rw_channels;
DROP POLICY IF EXISTS rls_channels_update ON rw_channels;

-- SELECT: solo canales donde el actor tiene membresía
CREATE POLICY rls_channels_select
    ON rw_channels
    FOR SELECT
    USING (
        EXISTS (
            SELECT 1 FROM rw_channel_members
            WHERE rw_channel_id = rw_channels.rw_id
              AND rw_user_id    = current_setting('app.current_user_id', true)::UUID
        )
    );

-- INSERT: cualquier usuario autenticado puede crear canales
CREATE POLICY rls_channels_insert
    ON rw_channels
    FOR INSERT
    WITH CHECK (
        current_setting('app.current_user_id', true)::UUID IS NOT NULL
    );

-- UPDATE: solo el creador del canal o un admin
CREATE POLICY rls_channels_update
    ON rw_channels
    FOR UPDATE
    USING (
        rw_created_by = current_setting('app.current_user_id', true)::UUID
        OR EXISTS (
            SELECT 1 FROM rw_users
            WHERE rw_id   = current_setting('app.current_user_id', true)::UUID
              AND rw_role  = 'admin'
              AND rw_is_active = true
        )
    );


-- ============================================================
-- 6. POLÍTICAS RLS — rw_messages
-- Un usuario solo puede ver mensajes de canales donde es miembro.
-- ============================================================

DROP POLICY IF EXISTS rls_messages_select ON rw_messages;
DROP POLICY IF EXISTS rls_messages_insert ON rw_messages;
DROP POLICY IF EXISTS rls_messages_update ON rw_messages;

-- SELECT: solo mensajes de canales donde el actor es miembro
CREATE POLICY rls_messages_select
    ON rw_messages
    FOR SELECT
    USING (
        EXISTS (
            SELECT 1 FROM rw_channel_members
            WHERE rw_channel_id = rw_messages.rw_channel_id
              AND rw_user_id    = current_setting('app.current_user_id', true)::UUID
        )
    );

-- INSERT: solo si el actor es miembro del canal de destino
CREATE POLICY rls_messages_insert
    ON rw_messages
    FOR INSERT
    WITH CHECK (
        EXISTS (
            SELECT 1 FROM rw_channel_members
            WHERE rw_channel_id = rw_messages.rw_channel_id
              AND rw_user_id    = current_setting('app.current_user_id', true)::UUID
        )
    );

-- UPDATE: solo el autor del mensaje o un admin del canal
-- (la lógica detallada vive en rw_edit_message / rw_delete_message)
CREATE POLICY rls_messages_update
    ON rw_messages
    FOR UPDATE
    USING (
        -- Es el autor
        rw_sender_id = current_setting('app.current_user_id', true)::UUID
        -- O es admin del canal
        OR EXISTS (
            SELECT 1 FROM rw_channel_members
            WHERE rw_channel_id = rw_messages.rw_channel_id
              AND rw_user_id    = current_setting('app.current_user_id', true)::UUID
              AND rw_role       = 'admin'
        )
    );


-- ============================================================
-- 7. FUNCIÓN DE APOYO PARA EL BACKEND
-- El backend debe llamar esto al inicio de cada transacción
-- para fijar el actor correctamente.
-- ============================================================
CREATE OR REPLACE FUNCTION rw_set_actor(p_user_id UUID)
RETURNS VOID
LANGUAGE plpgsql
AS $$
BEGIN
    -- SET LOCAL aplica solo a la transacción actual
    PERFORM set_config('app.current_user_id', p_user_id::TEXT, true);
END;
$$;

COMMENT ON FUNCTION rw_set_actor IS
'Debe llamarse al inicio de cada transacción desde el backend,
después de extraer el user_id del JWT.
Ejemplo de uso desde Python/asyncpg:
    await conn.execute("SELECT rw_set_actor($1)", user_id)';


-- ============================================================
-- 8. VERIFICAR QUE EL ROL NO TIENE BYPASSRLS
-- Ejecutar esta consulta para confirmar la configuración:
-- ============================================================
-- SELECT rolname, rolbypassrls FROM pg_roles WHERE rolname = 'rw_app_role';
-- Resultado esperado: rolbypassrls = false
