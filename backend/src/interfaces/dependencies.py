from fastapi import Depends, HTTPException
from fastapi.security import HTTPBearer, HTTPAuthorizationCredentials
import jwt
from typing import Optional
from src.core.config import settings

security = HTTPBearer()

def get_current_user_id(credentials: HTTPAuthorizationCredentials = Depends(security)) -> str:
    """
    Middleware/Dependencia para extraer el User ID actual.
    Valida el JWT provisto en el Header de Authorization (Bearer) y extrae el 'sub'.
    """
    token = credentials.credentials
    try:
        payload = jwt.decode(token, settings.JWT_SECRET, algorithms=[settings.JWT_ALGORITHM])
        user_id: str = payload.get("sub")
        if user_id is None:
            raise HTTPException(status_code=401, detail="El token no contiene el ID del usuario")
        return user_id
    except jwt.ExpiredSignatureError:
        raise HTTPException(status_code=401, detail="El token ha expirado")
    except jwt.InvalidTokenError:
        raise HTTPException(status_code=401, detail="Credenciales inválidas")

async def get_current_user(user_id: str = Depends(get_current_user_id)) -> dict:
    """
    Obtiene el usuario completo de la base de datos utilizando el ID del token.
    """
    from src.infrastructure.database import db
    try:
        async with db.pool.acquire() as conn:
            user = await conn.fetchrow(
                "SELECT rw_id as id, rw_email as email, rw_username as username, rw_full_name as full_name, rw_role as role FROM rw_users WHERE rw_id = $1::uuid",
                user_id
            )
            if not user:
                raise HTTPException(status_code=401, detail="Usuario no encontrado")
            return dict(user)
    except Exception as e:
        import logging
        logging.getLogger(__name__).error(f"Error getting user: {e}")
        raise HTTPException(status_code=401, detail="Usuario no encontrado")
