import asyncpg
from typing import Optional, AsyncGenerator
from src.core.config import settings

class Database:
    def __init__(self):
        self.pool: Optional[asyncpg.Pool] = None

    async def connect(self):
        """Inicializa el pool de conexiones"""
        self.pool = await asyncpg.create_pool(
            host=settings.PGHOST,
            port=settings.PGPORT,
            database=settings.PGDATABASE,
            user=settings.PGUSER,
            password=settings.PGPASSWORD,
            min_size=1,
            max_size=10
        )
        print("✅ Pool de base de datos inicializado.")

    async def close(self):
        """Cierra el pool de conexiones"""
        if self.pool:
            await self.pool.close()
            print("🛑 Pool de base de datos cerrado.")

db = Database()

async def get_connection() -> AsyncGenerator[asyncpg.Connection, None]:
    """
    Dependencia de FastAPI para obtener una conexión a la BD.
    Las consultas normales la usarán.
    """
    if not db.pool:
        raise Exception("Database pool is not initialized")
    
    async with db.pool.acquire() as conn:
        yield conn

from fastapi import Depends
from src.interfaces.dependencies import get_current_user_id

async def get_actor_connection(user_id: str = Depends(get_current_user_id)) -> AsyncGenerator[asyncpg.Connection, None]:
    """
    Obtiene una conexión y fuerza el RLS fijando el usuario actual en la transacción.
    Este es el núcleo de seguridad de la arquitectura.
    """
    if not db.pool:
        raise Exception("Database pool is not initialized")
    
    async with db.pool.acquire() as conn:
        async with conn.transaction():
            # Inyectar el context del actor (RLS)
            await conn.execute("SELECT set_config('app.current_user_id', $1, true)", str(user_id))
            yield conn

async def get_system_connection() -> AsyncGenerator[asyncpg.Connection, None]:
    """
    Obtiene una conexión sin inyectar RLS de actor. 
    Usada SOLO para operaciones de sistema como el Login, donde aún no hay un actor autenticado.
    """
    if not db.pool:
        raise Exception("Database pool is not initialized")
        
    async with db.pool.acquire() as conn:
        yield conn
