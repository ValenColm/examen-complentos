-- =========================================================================
-- CONSULTAS Y FUNCIONES SQL REQUERIDAS (SECCIÓN 11 DEL ASSESSMENT)
-- Plataforma de Mensajería Segura - Riwi
-- =========================================================================

-- ─────────────────────────────────────────────────────────────────────────
-- CONSULTA 1: Historial de mensajes de un canal con paginación por keyset.
-- Evita OFFSET. Utiliza un cursor compuesto (created_at, id) para paginar de forma segura.
-- ─────────────────────────────────────────────────────────────────────────
-- Función en BD: rw_get_channel_messages(p_channel_id, p_limit, p_cursor_created_at, p_cursor_id)

-- Ejemplo de uso (Primera página):
SELECT * FROM rw_get_channel_messages(
    '00000000-0000-0000-0000-000000000001'::uuid, -- ID del canal
    30,                                           -- Límite
    NULL,                                         -- Cursor de fecha (Vacío al inicio)
    NULL                                          -- Cursor de ID (Vacío al inicio)
);

-- Ejemplo de uso (Siguiente página - se pasan los valores del último mensaje obtenido):
SELECT * FROM rw_get_channel_messages(
    '00000000-0000-0000-0000-000000000001'::uuid,
    30,
    '2026-08-27 10:00:00+00'::timestamptz,       -- created_at del último mensaje
    '99999999-9999-9999-9999-999999999999'::uuid -- ID del último mensaje
);


-- ─────────────────────────────────────────────────────────────────────────
-- CONSULTA 2: Búsqueda de mensajes con resaltado del término encontrado.
-- Utiliza 'ts_headline' nativo de PostgreSQL para envolver coincidencias en etiquetas <mark>.
-- ─────────────────────────────────────────────────────────────────────────
-- Función en BD: rw_search_messages(p_query, p_limit)

-- Ejemplo de uso (El actor actual debe estar inyectado vía set_config por políticas RLS):
-- SELECT set_config('app.current_user_id', 'usuario-id-uuid', true);
SELECT * FROM rw_search_messages('base de datos', 10);


-- ─────────────────────────────────────────────────────────────────────────
-- CONSULTA 3: Recuperación de contexto para el copiloto con permisos en SQL.
-- Búsqueda híbrida (FTS + RLS) que asegura que jamás se exponga contexto a usuarios no miembros.
-- ─────────────────────────────────────────────────────────────────────────
-- Función en BD: rw_get_copilot_context(p_query, p_limit)

-- Ejemplo de uso:
-- SELECT set_config('app.current_user_id', 'usuario-id-uuid', true);
SELECT * FROM rw_get_copilot_context('seguridad', 5);

-- O su variante por embeddings vectoriales (pgvector) usada en la aplicación:
-- SELECT m.rw_id, m.rw_content, u.rw_username
-- FROM rw_messages m
-- JOIN rw_message_embeddings e ON m.rw_id = e.rw_message_id
-- JOIN rw_users u ON m.rw_sender_id = u.rw_id
-- JOIN rw_channel_members cm ON cm.rw_channel_id = m.rw_channel_id AND cm.rw_user_id = 'usuario-id-uuid'::uuid
-- WHERE m.rw_is_deleted = false AND e.rw_is_stale = false
-- ORDER BY e.rw_embedding <=> $1::vector
-- LIMIT 5;


-- ─────────────────────────────────────────────────────────────────────────
-- CONSULTA 4: Consumo acumulado del copiloto por usuario.
-- Los administradores ven a todos los usuarios; los miembros comunes solo ven su propio consumo.
-- ─────────────────────────────────────────────────────────────────────────
-- Función en BD: rw_get_copilot_usage_summary()

-- Ejemplo de uso (Visto por el administrador):
-- SELECT set_config('app.current_user_id', 'admin-id-uuid', true);
SELECT * FROM rw_get_copilot_usage_summary();
