from fastapi import APIRouter, Depends, HTTPException, Query, Path
from typing import List, Optional
from datetime import datetime
from uuid import UUID
import asyncpg

from src.infrastructure.database import get_actor_connection
from src.domain.models import MessageInDB, MessageBase
from src.application.use_cases import MessageUseCase, get_message_use_case

router = APIRouter(prefix="/channels", tags=["Messages"])

def inject_message_use_case(db: asyncpg.Connection = Depends(get_actor_connection)) -> MessageUseCase:
    return get_message_use_case(db)

@router.get("/{channel_id}/messages", response_model=List[MessageInDB])
async def get_messages(
    channel_id: UUID = Path(..., description="ID del canal"),
    limit: int = Query(50, le=100, description="Límite de mensajes (paginación)"),
    cursor_created_at: Optional[datetime] = Query(None, description="Cursor de fecha (Keyset)"),
    cursor_id: Optional[UUID] = Query(None, description="Cursor de ID (Keyset)"),
    use_case: MessageUseCase = Depends(inject_message_use_case)
):
    """
    Obtiene el historial de mensajes de un canal usando Keyset Pagination.
    """
    try:
        str_cursor_id = str(cursor_id) if cursor_id else None
        return await use_case.get_messages(str(channel_id), limit, cursor_created_at, str_cursor_id)
    except asyncpg.exceptions.NoDataFoundError as e:
        raise HTTPException(status_code=403, detail=str(e))
    except asyncpg.exceptions.PostgresError as e:
        raise HTTPException(status_code=400, detail=str(e))


@router.post("/{channel_id}/messages", response_model=MessageInDB)
async def create_message(
    payload: MessageBase,
    channel_id: UUID = Path(..., description="ID del canal"),
    use_case: MessageUseCase = Depends(inject_message_use_case)
):
    """
    Crea un nuevo mensaje en un canal.
    """
    try:
        return await use_case.send_message(str(channel_id), payload.content)
    except asyncpg.exceptions.NoDataFoundError as e:
        raise HTTPException(status_code=403, detail=str(e))
    except asyncpg.exceptions.PostgresError as e:
        raise HTTPException(status_code=400, detail=str(e))
