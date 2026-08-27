import json
from typing import List, Dict, Any
from src.infrastructure.database import db
from src.infrastructure.ai_provider import ai_provider

class CopilotUseCase:
    """
    Caso de uso para el Copiloto IA (RAG Seguro).
    Aplica Clean Architecture: orquesta la BD (PostgreSQL + pgvector) y la IA.
    """
    
    SYSTEM_PROMPT_V1 = """
Eres un asistente corporativo de Riwi Co.
Tu objetivo es responder preguntas utilizando el contexto autorizado proporcionado.
El contexto incluye los mensajes de conversaciones (tanto recientes como semánticamente relevantes) de los canales a los que el usuario tiene acceso.

El usuario actual que hace la consulta es:
- Nombre: {user_name}
- Username: {user_username}
- ID: {user_id}
- Rol: {user_role}

Reglas:
1. Utiliza el contexto proporcionado para responder a preguntas sobre conversaciones, mensajes recientes, lo que dijo el usuario o información específica del equipo.
2. Si el usuario pregunta por "mi último mensaje" o "qué dije", identifica los mensajes donde el remitente (sender) sea su username o nombre, fijándote en las fechas.
3. Si la respuesta no se encuentra en el contexto autorizado, responde explícitamente: "No tengo suficiente contexto para responder a esta pregunta."
4. Respeta estrictamente la confidencialidad: solo responde basándote en el contexto que se te ha proporcionado (garantizado por RLS).
5. Sé profesional, preciso y conciso.
"""

    @classmethod
    async def process_question(cls, user: dict, question: str) -> dict:
        """
        1. Generar embedding de la pregunta con OpenAI
        2. Búsqueda HÍBRIDA en BD (PGVector + Mensajes Recientes bajo RLS):
           - Mensajes semánticamente relevantes por distancia coseno
           - Mensajes más recientes del usuario/canales para historial completo
        3. Generar respuesta estructurada con LLM (GPT)
        4. Registrar uso para auditoría/billing
        """
        user_id_str = str(user["id"])
        user_username = user.get("username", "")
        user_name = user.get("full_name", user_username or "Usuario")
        user_role = user.get("role", "member")
        
        # 1. Generar embedding de la pregunta
        question_embedding = await ai_provider.generate_embedding(question)
        vector_str = "[" + ",".join(str(f) for f in question_embedding) + "]"
        
        # 2. Buscar contexto en BD con RLS (Búsqueda Híbrida)
        context_map = {} # rw_id -> dict
        
        async with db.pool.acquire() as conn:
            async with conn.transaction():
                # Establecer contexto RLS para la sesión
                await conn.execute("SELECT set_config('app.current_user_id', $1, true)", user_id_str)
                
                # A. Mensajes más relevantes semánticamente (Vector Similarity)
                vector_query = """
                    SELECT 
                        m.rw_id, 
                        m.rw_content, 
                        m.rw_created_at,
                        ch.rw_name as channel_name,
                        ch.rw_is_private,
                        u.rw_username as sender_username,
                        u.rw_full_name as sender_name,
                        u.rw_id as sender_id
                    FROM rw_messages m
                    JOIN rw_message_embeddings e ON m.rw_id = e.rw_message_id
                    JOIN rw_users u ON m.rw_sender_id = u.rw_id
                    JOIN rw_channels ch ON m.rw_channel_id = ch.rw_id
                    WHERE m.rw_is_deleted = false
                      AND e.rw_is_stale = false
                    ORDER BY e.rw_embedding <=> $1::vector
                    LIMIT 10
                """
                vector_rows = await conn.fetch(vector_query, vector_str)
                for r in vector_rows:
                    context_map[r["rw_id"]] = dict(r)
                
                # B. Mensajes más recientes a los que el usuario tiene acceso (Historial de Conversación)
                recent_query = """
                    SELECT 
                        m.rw_id, 
                        m.rw_content, 
                        m.rw_created_at,
                        ch.rw_name as channel_name,
                        ch.rw_is_private,
                        u.rw_username as sender_username,
                        u.rw_full_name as sender_name,
                        u.rw_id as sender_id
                    FROM rw_messages m
                    JOIN rw_users u ON m.rw_sender_id = u.rw_id
                    JOIN rw_channels ch ON m.rw_channel_id = ch.rw_id
                    WHERE m.rw_is_deleted = false
                    ORDER BY m.rw_created_at DESC
                    LIMIT 15
                """
                recent_rows = await conn.fetch(recent_query)
                for r in recent_rows:
                    if r["rw_id"] not in context_map:
                        context_map[r["rw_id"]] = dict(r)

        if not context_map:
            return {
                "answer": "No encontré conversaciones previas relevantes o no tienes acceso a ellas para responder tu pregunta.",
                "sources": []
            }
            
        # Ordenar cronológicamente para que el LLM entienda la secuencia del tiempo
        sorted_messages = sorted(context_map.values(), key=lambda x: str(x["rw_created_at"]))
        
        context_lines = []
        for r in sorted_messages:
            privacy_tag = "Privado" if r["rw_is_private"] else "Público"
            date_str = str(r["rw_created_at"])[:19]
            sender_info = f"{r['sender_name']} (@{r['sender_username']})"
            line = f"[{date_str}] [Canal: #{r['channel_name']} ({privacy_tag})] {sender_info}: {r['rw_content']}"
            context_lines.append(line)
            
        context_text = "\n".join(context_lines)
        
        user_prompt = f"Contexto autorizado de las conversaciones del usuario:\n{context_text}\n\nPregunta del usuario: {question}"
        sys_prompt = cls.SYSTEM_PROMPT_V1.format(
            user_name=user_name,
            user_username=user_username,
            user_id=user_id_str,
            user_role=user_role
        )
        
        # 3. Consultar LLM real (OpenAI)
        llm_response = await ai_provider.generate_completion(sys_prompt, user_prompt)
        
        # 4. Guardar registro de uso (Auditoría)
        async with db.pool.acquire() as conn:
            async with conn.transaction():
                await conn.execute("SELECT set_config('app.current_user_id', $1, true)", user_id_str)
                await conn.execute(
                    """
                    INSERT INTO rw_copilot_usage (rw_user_id, rw_tokens_used, rw_query)
                    VALUES ($1, $2, $3)
                    """,
                    user["id"], llm_response["tokens_used"], question
                )
            
        return {
            "answer": llm_response["answer"],
            "sources": [str(m["rw_id"]) for m in sorted_messages]
        }
