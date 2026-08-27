from fastapi import APIRouter, Depends
from typing import List
import asyncpg

from src.infrastructure.database import get_actor_connection
from src.interfaces.dependencies import get_current_user_id
from src.domain.models import ChannelResponse
from src.application.use_cases import ChannelUseCase, get_channel_use_case

router = APIRouter(prefix="/channels", tags=["Channels"])

# Construimos la dependencia de FastAPI que inyecta la DB al constructor del UseCase
def inject_channel_use_case(db: asyncpg.Connection = Depends(get_actor_connection)) -> ChannelUseCase:
    return get_channel_use_case(db)

@router.get("/", response_model=List[ChannelResponse])
async def list_channels(
    use_case: ChannelUseCase = Depends(inject_channel_use_case)
):
    """
    Lista los canales a los que el usuario tiene acceso.
    """
    records = await use_case.list_channels()
    return records
