-- ============================================================
-- TRIGGER: Mantener consistencia del vector de búsqueda
-- Requerimiento 4: "Incorporar al menos un trigger para
-- mantener el vector de búsqueda consistente."
-- ============================================================
-- Cuando un mensaje es INSERTADO → se crea un registro en
--   rw_message_embeddings con rw_is_stale = true (pendiente de generar).
-- Cuando un mensaje es ACTUALIZADO (contenido cambia) → se marca
--   el embedding existente como rw_is_stale = true.
-- El backend generará el embedding real y actualizará el registro.
-- ============================================================


-- ============================================================
-- FUNCIÓN que ejecuta el trigger
-- ============================================================
CREATE OR REPLACE FUNCTION rw_trg_message_embedding_sync()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        -- Crear placeholder del embedding como stale
        INSERT INTO rw_message_embeddings (
            rw_message_id,
            rw_embedding,
            rw_model,
            rw_is_stale
        ) VALUES (
            NEW.rw_id,
            -- Vector de ceros como placeholder hasta que el backend lo rellene
            array_fill(0.0::float4, ARRAY[1536])::vector(1536),
            'pending',
            true  -- pendiente de generación real
        )
        ON CONFLICT (rw_message_id) DO NOTHING;

    ELSIF TG_OP = 'UPDATE' THEN
        -- Si el contenido cambió, marcar el embedding como stale
        IF NEW.rw_content <> OLD.rw_content THEN
            UPDATE rw_message_embeddings
            SET    rw_is_stale   = true,
                   rw_updated_at = now()
            WHERE  rw_message_id = NEW.rw_id;
        END IF;

        -- Si el mensaje fue eliminado lógicamente, invalidar el embedding
        IF NEW.rw_is_deleted = true AND OLD.rw_is_deleted = false THEN
            UPDATE rw_message_embeddings
            SET    rw_is_stale   = true,
                   rw_updated_at = now()
            WHERE  rw_message_id = NEW.rw_id;
        END IF;
    END IF;

    RETURN NEW;
END;
$$;


-- ============================================================
-- TRIGGER: se dispara después de INSERT o UPDATE en rw_messages
-- ============================================================
DROP TRIGGER IF EXISTS trg_message_embedding_sync ON rw_messages;

CREATE TRIGGER trg_message_embedding_sync
    AFTER INSERT OR UPDATE OF rw_content, rw_is_deleted
    ON rw_messages
    FOR EACH ROW
    EXECUTE FUNCTION rw_trg_message_embedding_sync();

COMMENT ON TRIGGER trg_message_embedding_sync ON rw_messages IS
'Mantiene la tabla rw_message_embeddings sincronizada con rw_messages.
Al insertar un mensaje: crea un registro stale=true (embedding pendiente).
Al editar el contenido: marca el embedding existente como stale=true.
Al eliminar lógicamente: marca el embedding como stale=true.
El backend (worker o endpoint) genera el vector real y actualiza
rw_is_stale=false cuando completa la generación.';
