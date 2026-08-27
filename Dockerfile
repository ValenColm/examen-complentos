FROM python:3.12-slim

# Avoid .pyc files and buffered stdout/stderr
ENV PYTHONDONTWRITEBYTECODE=1
ENV PYTHONUNBUFFERED=1

WORKDIR /app

# System dependencies (build tools + psql client for entrypoint wait)
RUN apt-get update && apt-get install -y --no-install-recommends \
    build-essential \
    libpq-dev \
    postgresql-client \
    && rm -rf /var/lib/apt/lists/*

# Python dependencies
COPY backend/requirements.txt /app/requirements.txt
RUN pip install --no-cache-dir -r /app/requirements.txt

# Application code
COPY backend/  /app/backend/
COPY frontend/ /app/frontend/
COPY database/ /app/database/
COPY scripts/  /app/scripts/

# Entrypoint: waits for DB, runs migrations, starts FastAPI
COPY docker-entrypoint.sh /app/docker-entrypoint.sh
RUN chmod +x /app/docker-entrypoint.sh /app/scripts/setup_db.sh

EXPOSE 8080

ENTRYPOINT ["/app/docker-entrypoint.sh"]
