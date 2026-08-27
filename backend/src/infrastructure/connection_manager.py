"""
src/infrastructure/connection_manager.py

Gestor de conexiones WebSocket usando el Patrón Observer.

Responsabilidades:
- Mantener un registro de conexiones activas por canal.
- Hacer broadcast de mensajes a todos los miembros conectados de un canal.
- Manejar desconexiones limpias sin tirar el servidor.

Patrón de diseño: Observer (Publisher-Subscriber)
Justificación: Cuando un mensaje llega a un canal, todos los "suscriptores" 
(clientes WebSocket conectados a ese canal) deben ser notificados. El 
ConnectionManager actúa como el "Event Bus" central. Esto desacopla 
completamente al emisor del mensaje de los receptores.
"""
from fastapi import WebSocket
from collections import defaultdict
from typing import Dict, List
import json
import logging

logger = logging.getLogger(__name__)


class ConnectionManager:
    def __init__(self):
        # Mapa: channel_id -> lista de (websocket, user_id)
        self._active: Dict[str, List[tuple[WebSocket, str]]] = defaultdict(list)

    async def connect(self, websocket: WebSocket, channel_id: str, user_id: str) -> None:
        """Acepta la conexión WS y la registra en el canal."""
        await websocket.accept()
        self._active[channel_id].append((websocket, user_id))
        logger.info(f"Usuario {user_id} conectado al canal {channel_id}. "
                    f"Total en canal: {len(self._active[channel_id])}")

    def disconnect(self, websocket: WebSocket, channel_id: str) -> None:
        """Elimina la conexión del registro al desconectarse."""
        self._active[channel_id] = [
            (ws, uid) for ws, uid in self._active[channel_id] if ws is not websocket
        ]
        logger.info(f"WS desconectado del canal {channel_id}. "
                    f"Restantes: {len(self._active[channel_id])}")

    async def broadcast(self, channel_id: str, message: dict) -> None:
        """
        Envía el mensaje JSON a TODOS los clientes conectados al canal.
        Si una conexión falla durante el envío, la elimina silenciosamente
        para no interrumpir el broadcast al resto.
        """
        dead_connections = []
        payload = json.dumps(message, default=str)

        for websocket, user_id in self._active[channel_id]:
            try:
                await websocket.send_text(payload)
            except Exception as e:
                logger.warning(f"Error al enviar a usuario {user_id}: {e}. Marcando como muerta.")
                dead_connections.append(websocket)

        # Limpiar conexiones muertas
        for dead_ws in dead_connections:
            self.disconnect(dead_ws, channel_id)

    def get_connected_count(self, channel_id: str) -> int:
        """Retorna cuántos clientes están conectados a un canal."""
        return len(self._active[channel_id])


# Singleton compartido por toda la aplicación (instancia única en memoria)
manager = ConnectionManager()
