"""
src/interfaces/ws_router.py

Endpoint WebSocket para mensajería en tiempo real.

Flujo completo:
1. Cliente se conecta: ws://<host>/api/v1/ws/{channel_id}?token=<jwt>
2. El servidor valida el JWT, extrae user_id y verifica que el usuario
   sea miembro del canal (delegado a RLS en PostgreSQL).
3. El cliente puede enviar mensajes JSON con {content: "..."}
4. El servidor llama a rw_create_message() (función atómica en PG),
   persiste el mensaje y hace broadcast a TODOS los conectados al canal.
5. Al desconectarse, el cliente se elimina del registro del canal.
"""
import json
import logging
import jwt

import asyncio
import asyncpg
from fastapi import APIRouter, WebSocket, WebSocketDisconnect, Query
from fastapi import status as http_status

from src.core.config import settings
from src.infrastructure.database import db
from src.infrastructure.connection_manager import manager
from src.application.background_tasks import sync_message_embedding

logger = logging.getLogger(__name__)

router = APIRouter(tags=["WebSocket"])


def _extract_user_id_from_token(token: str) -> str:
    """
    Valida el JWT y extrae el user_id (sub).
    Lanza ValueError si el token es inválido o expirado.
    """
    try:
        payload = jwt.decode(token, settings.JWT_SECRET, algorithms=[settings.JWT_ALGORITHM])
        user_id = payload.get("sub")
        if not user_id:
            raise ValueError("Token sin subject (sub)")
        return user_id
    except jwt.ExpiredSignatureError:
        raise ValueError("Token expirado")
    except jwt.InvalidTokenError as e:
        raise ValueError(f"Token inválido: {e}")


@router.websocket("/ws/{channel_id}")
async def websocket_endpoint(
    websocket: WebSocket,
    channel_id: str,
    token: str = Query(..., description="JWT de acceso enviado como query param")
):
    """
    Endpoint WebSocket principal.
    
    El token se pasa como query param porque los navegadores no permiten
    enviar headers HTTP personalizados al abrir una conexión WebSocket.
    Este es el patrón estándar de la industria para autenticar WS.
    """
    # ── 1. Autenticar ANTES de aceptar la conexión ────────────────────────────
    try:
        user_id = _extract_user_id_from_token(token)
    except ValueError as e:
        # Rechazar la conexión con código 4001 (no autorizado, espacio WebSocket)
        await websocket.close(code=4001, reason=str(e))
        return

    # ── 2. Verificar membresía al canal a través de PostgreSQL (RLS) ──────────
    #    Necesitamos inyectar el actor antes de consultar rw_channel_members
    #    porque la tabla está protegida por RLS.
    try:
        async with db.pool.acquire() as conn:
            async with conn.transaction():
                # Inyectar el actor (igual que get_actor_connection)
                await conn.execute(
                    "SELECT set_config('app.current_user_id', $1, true)",
                    str(user_id)
                )
                is_member = await conn.fetchval(
                    """
                    SELECT EXISTS(
                        SELECT 1 FROM rw_channel_members
                        WHERE rw_channel_id = $1::uuid
                        AND rw_user_id = $2::uuid
                    )
                    """,
                    channel_id, user_id
                )
        if not is_member:
            await websocket.close(code=4003, reason="No eres miembro de este canal")
            return
    except Exception as e:
        logger.error(f"Error verificando membresía: {e}")
        await websocket.close(code=4500, reason="Error interno del servidor")
        return

    # ── 3. Conectar al manager ────────────────────────────────────────────────
    await manager.connect(websocket, channel_id, user_id)
    
    # Notificar a los demás que alguien se conectó
    await manager.broadcast(channel_id, {
        "type": "system",
        "event": "user_connected",
        "user_id": user_id,
        "channel_id": channel_id,
        "connected_count": manager.get_connected_count(channel_id)
    })

    try:
        while True:
            # ── 4. Esperar mensajes del cliente ───────────────────────────────
            raw = await websocket.receive_text()
            
            try:
                data = json.loads(raw)
            except json.JSONDecodeError:
                await websocket.send_text(json.dumps({
                    "type": "error",
                    "detail": "Mensaje debe ser JSON válido"
                }))
                continue

            content = data.get("content", "").strip()
            if not content:
                await websocket.send_text(json.dumps({
                    "type": "error",
                    "detail": "El campo 'content' es requerido y no puede estar vacío"
                }))
                continue

            # ── 5. Persistir el mensaje con la función atómica de PostgreSQL ──
            #    Abrimos una conexión con el actor inyectado para que RLS
            #    y la función rw_create_message operen correctamente.
            try:
                async with db.pool.acquire() as conn:
                    async with conn.transaction():
                        await conn.execute(
                            "SELECT set_config('app.current_user_id', $1, true)",
                            str(user_id)
                        )
                        row = await conn.fetchrow(
                            "SELECT * FROM rw_create_message($1, $2)",
                            channel_id, content
                        )
                
                # Lanzar generación de embedding en background (Phase 9 - RAG)
                asyncio.create_task(sync_message_embedding(row["rw_id"], content))

                message_payload = {
                    "type": "message",
                    "id":         str(row["rw_id"]),
                    "channel_id": str(row["rw_channel_id"]),
                    "sender_id":  str(row["rw_sender_id"]),
                    "content":    row["rw_content"],
                    "status":     row["rw_status"],
                    "created_at": row["rw_created_at"].isoformat(),
                }

                # ── 6. Broadcast a todos los conectados en el canal ───────────
                await manager.broadcast(channel_id, message_payload)

            except asyncpg.exceptions.PostgresError as e:
                logger.error(f"Error DB al crear mensaje: {e}")
                await websocket.send_text(json.dumps({
                    "type": "error",
                    "detail": "No se pudo guardar el mensaje"
                }))

    except WebSocketDisconnect:
        manager.disconnect(websocket, channel_id)
        await manager.broadcast(channel_id, {
            "type": "system",
            "event": "user_disconnected",
            "user_id": user_id,
            "channel_id": channel_id,
            "connected_count": manager.get_connected_count(channel_id)
        })
        logger.info(f"Usuario {user_id} desconectado del canal {channel_id}")
    except Exception as e:
        logger.error(f"Error inesperado en WS canal {channel_id}: {e}")
        manager.disconnect(websocket, channel_id)
