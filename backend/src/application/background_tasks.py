import logging
from src.infrastructure.ai_provider import ai_provider
from src.infrastructure.database import db

logger = logging.getLogger(__name__)

async def sync_message_embedding(message_id: str, content: str):
    """
    Tarea en background para generar el embedding de un mensaje
    y actualizar rw_message_embeddings (desmarcarlo de stale).
    """
    try:
        # Generar embedding con OpenAI (o mock)
        vector = await ai_provider.generate_embedding(content)
        
        # Guardar en base de datos
        async with db.pool.acquire() as conn:
            # Utilizamos una conexión normal, acá podríamos saltar RLS si usamos un rol con bypassrls,
            # o simplemente no setear el config, ya que rw_message_embeddings no tiene RLS que nos bloquee
            # la actualización si somos admin o rw_app_role.
            
            # Formateamos el vector para pgvector
            vector_str = "[" + ",".join(str(f) for f in vector) + "]"
            
            await conn.execute(
                """
                UPDATE rw_message_embeddings
                SET rw_embedding = $1::vector,
                    rw_model = 'text-embedding-3-small',
                    rw_is_stale = false,
                    rw_updated_at = now()
                WHERE rw_message_id = $2
                """,
                vector_str, message_id
            )
            logger.info(f"Embedding generated and saved for message {message_id}")
    except Exception as e:
        logger.error(f"Failed to generate embedding for {message_id}: {e}")
