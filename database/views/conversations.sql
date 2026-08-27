-- ============================================================
-- VISTA: rw_user_conversations
-- ============================================================
-- Esta vista muestra los canales del usuario y el último mensaje
-- de cada canal. 
-- El parámetro "security_invoker = true" (disponible desde PG 15)
-- fuerza a que la vista respete las políticas RLS del usuario que la consulta,
-- garantizando que nadie vea canales a los que no pertenece.

CREATE OR REPLACE VIEW rw_user_conversations
WITH (security_invoker = true)
AS
SELECT 
    c.rw_id AS channel_id,
    c.rw_name AS channel_name,
    c.rw_is_private,
    c.rw_created_at AS channel_created_at,
    (
        SELECT m.rw_content 
        FROM rw_messages m 
        WHERE m.rw_channel_id = c.rw_id 
          AND m.rw_is_deleted = false
        ORDER BY m.rw_created_at DESC 
        LIMIT 1
    ) AS last_message,
    (
        SELECT m.rw_created_at 
        FROM rw_messages m 
        WHERE m.rw_channel_id = c.rw_id 
          AND m.rw_is_deleted = false
        ORDER BY m.rw_created_at DESC 
        LIMIT 1
    ) AS last_message_at
FROM rw_channels c;
