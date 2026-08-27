import uuid
from starlette.middleware.base import BaseHTTPMiddleware
from fastapi import Request

class CorrelationIdMiddleware(BaseHTTPMiddleware):
    """
    Middleware que asegura que cada petición HTTP y su respuesta 
    contengan un X-Correlation-ID para la trazabilidad (exigido por el assessment).
    """
    async def dispatch(self, request: Request, call_next):
        # Tomar el ID existente si viene en los headers (por ejemplo, de un microservicio upstream)
        # o generar uno nuevo
        correlation_id = request.headers.get("X-Correlation-ID", str(uuid.uuid4()))
        
        # Guardarlo en el estado del request por si algún logger lo necesita
        request.state.correlation_id = correlation_id
        
        # Continuar la ejecución
        response = await call_next(request)
        
        # Inyectarlo en la respuesta
        response.headers["X-Correlation-ID"] = correlation_id
        
        return response
