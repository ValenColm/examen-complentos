import os
import logging
from typing import List, Dict, Any
from openai import AsyncOpenAI

logger = logging.getLogger(__name__)

class AIProvider:
    """
    Abstracción del proveedor de Inteligencia Artificial.
    Usa OpenAI real para todos los embeddings y completions.
    Modelos configurables via variables de entorno:
      AI_EMBEDDING_MODEL  (default: text-embedding-3-small)
      AI_MODEL            (default: gpt-4o-mini)
    """

    def __init__(self):
        api_key = os.getenv("OPENAI_API_KEY")
        if not api_key:
            raise RuntimeError(
                "OPENAI_API_KEY no está configurada. "
                "Define la variable en el archivo .env antes de iniciar el servidor."
            )
        self.client = AsyncOpenAI(api_key=api_key)
        self.embedding_model = os.getenv("AI_EMBEDDING_MODEL", "text-embedding-3-small")
        self.chat_model      = os.getenv("AI_MODEL", "gpt-4o-mini")
        logger.info("AIProvider inicializado — embedding=%s  chat=%s",
                    self.embedding_model, self.chat_model)

    async def generate_embedding(self, text: str) -> List[float]:
        """
        Genera un vector de 1536 dimensiones para el texto dado usando OpenAI.
        """
        response = await self.client.embeddings.create(
            model=self.embedding_model,
            input=text,
        )
        return response.data[0].embedding

    async def generate_completion(self, system_prompt: str, user_prompt: str) -> Dict[str, Any]:
        """
        Genera una respuesta con el LLM configurado.
        Retorna la respuesta y los tokens usados para auditoría/billing.
        """
        response = await self.client.chat.completions.create(
            model=self.chat_model,
            messages=[
                {"role": "system", "content": system_prompt},
                {"role": "user",   "content": user_prompt},
            ],
            temperature=0.2,   # baja temperatura → respuestas factuales
            max_tokens=500,
        )
        return {
            "answer":       response.choices[0].message.content,
            "tokens_used":  response.usage.total_tokens,
        }

ai_provider = AIProvider()
