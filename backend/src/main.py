from fastapi import FastAPI, Depends
from fastapi.middleware.cors import CORSMiddleware
from fastapi.staticfiles import StaticFiles
from fastapi.responses import FileResponse
from contextlib import asynccontextmanager
import os

from src.core.config import settings
from src.core.middleware import CorrelationIdMiddleware
from src.infrastructure.database import db
from src.interfaces.channels_router import router as channels_router
from src.interfaces.messages_router import router as messages_router
from src.interfaces.auth_router import router as auth_router
from src.interfaces.ws_router import router as ws_router
from src.interfaces.copilot_router import router as copilot_router

@asynccontextmanager
async def lifespan(app: FastAPI):
    # Startup
    await db.connect()
    yield
    # Shutdown
    await db.close()

app = FastAPI(
    title=settings.PROJECT_NAME,
    version=settings.VERSION,
    lifespan=lifespan
)

# Correlation ID Middleware (Debe ir antes que CORS para que el header viaje siempre)
app.add_middleware(CorrelationIdMiddleware)

# CORS
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"], # TODO: Restringir en prod
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

app.include_router(auth_router, prefix="/api/v1")
app.include_router(channels_router, prefix="/api/v1")
app.include_router(messages_router, prefix="/api/v1")
app.include_router(ws_router, prefix="/api/v1")
app.include_router(copilot_router, prefix="/api/v1")

@app.get("/health")
async def health_check():
    # Test simple de base de datos
    is_db_up = False
    try:
        if db.pool:
            async with db.pool.acquire() as conn:
                await conn.fetchval("SELECT 1")
                is_db_up = True
    except Exception:
        pass
        
    return {
        "status": "ok",
        "database": "connected" if is_db_up else "disconnected"
    }

# ── Servir el frontend como archivos estáticos ──────────────────
# La carpeta del frontend está un nivel arriba de backend/
_frontend_dir = os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(__file__))), "frontend")

# Montar carpetas estáticas (css, js, i18n)
app.mount("/css", StaticFiles(directory=os.path.join(_frontend_dir, "css")), name="css")
app.mount("/js", StaticFiles(directory=os.path.join(_frontend_dir, "js")), name="js")
app.mount("/i18n", StaticFiles(directory=os.path.join(_frontend_dir, "i18n")), name="i18n")

@app.get("/")
async def serve_frontend():
    return FileResponse(os.path.join(_frontend_dir, "index.html"))

