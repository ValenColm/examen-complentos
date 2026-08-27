from fastapi import APIRouter, Depends
from pydantic import BaseModel
from src.interfaces.dependencies import get_current_user
from src.application.ai_use_cases import CopilotUseCase

router = APIRouter(prefix="/copilot", tags=["Copilot"])

class CopilotRequest(BaseModel):
    question: str

@router.post("/ask")
async def ask_copilot(
    request: CopilotRequest,
    current_user: dict = Depends(get_current_user)
):
    """
    Endpoint para consultar al copiloto IA.
    Utiliza RAG seguro: solo incluye contexto de canales a los que el usuario tiene acceso.
    """
    response = await CopilotUseCase.process_question(current_user, request.question)
    return response
