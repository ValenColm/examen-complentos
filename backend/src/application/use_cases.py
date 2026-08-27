from typing import List, Dict, Any, Optional
from datetime import datetime
import asyncpg
from src.infrastructure.repositories import ChannelRepository, MessageRepository

class ChannelUseCase:
    """Caso de Uso para canales"""
    def __init__(self, repo: ChannelRepository):
        self.repo = repo
        
    async def list_channels(self) -> List[Dict[str, Any]]:
        # Aquí iría cualquier validación adicional de dominio (delgada)
        return await self.repo.get_all_channels()

class MessageUseCase:
    """Caso de Uso para mensajes"""
    def __init__(self, repo: MessageRepository):
        self.repo = repo
        
    async def get_messages(self, channel_id: str, limit: int, cursor_created_at: Optional[datetime], cursor_id: Optional[str]) -> List[Dict[str, Any]]:
        if limit <= 0 or limit > 100:
            raise ValueError("El límite debe estar entre 1 y 100")
        return await self.repo.get_channel_messages(channel_id, limit, cursor_created_at, cursor_id)
        
    async def send_message(self, channel_id: str, content: str) -> Dict[str, Any]:
        if not content or len(content.strip()) == 0:
            raise ValueError("El mensaje no puede estar vacío")
        return await self.repo.create_message(channel_id, content)

# ---------------------------------------------------------
# Builders para Inyección de Dependencias
# ---------------------------------------------------------

def get_channel_use_case(db: asyncpg.Connection) -> ChannelUseCase:
    """Construye e inyecta el repositorio en el caso de uso"""
    repo = ChannelRepository(db)
    return ChannelUseCase(repo)

def get_message_use_case(db: asyncpg.Connection) -> MessageUseCase:
    """Construye e inyecta el repositorio en el caso de uso"""
    repo = MessageRepository(db)
    return MessageUseCase(repo)
