# Riwi Messaging Platform

> Plataforma de mensajería interna segura con Copiloto de IA — PostgreSQL RLS + pgvector + FastAPI + Vanilla JS (SPA)

---

## 🚀 Inicio Rápido (Comando Único)

```bash
cp .env.example .env        # 1. Configura tu OPENAI_API_KEY en el archivo .env
docker compose up --build   # 2. Listo. Se compila e inicializa todo automáticamente.
```

El comando `docker compose up` realiza automáticamente:
- Inicia **PostgreSQL 15** con la extensión `pgvector`.
- Espera a que la base de datos esté completamente lista (*healthcheck*).
- Ejecuta las migraciones completas (DDL, RLS, funciones PL/pgSQL, procedimientos almacenados, vistas y triggers).
- Carga el corpus de datos semilla (`database/seed.json`).
- Genera los vectores embeddings reales con la API de OpenAI para el corpus inicial.
- Inicia el servidor **FastAPI** en el puerto **8080**.

Accede a la aplicación en **http://localhost:8080** cuando veas en los logs:
```text
INFO: Uvicorn running on http://0.0.0.0:8080
```

### 🔑 Credenciales de Prueba (Cargadas automáticamente)

| Usuario | Email | Contraseña | Rol | Canales Autorizados |
| :--- | :--- | :--- | :--- | :--- |
| **Carlos Méndez** | `carlos.mendez@riwi.co` | `password123` | Admin | `#general` (Público), `#desarrollo` (Privado) |
| **Laura García** | `laura.garcia@riwi.co` | `password123` | Member | `#general` (Público), `#recursos-humanos` (Privado) |
| **Andrés López** | `andres.lopez@riwi.co` | `password123` | Member | `#general` (Público), `#desarrollo` (Privado) |

---

## ⚙️ Requisitos Previos

- **Docker** y **Docker Compose** (v2+)
- Una clave válida `OPENAI_API_KEY` en el archivo `.env`
- *(No se requiere Python ni entornos virtuales locales para ejecutar la solución completa mediante Docker)*

---

## 🗄️ Migraciones y Carga de Datos (Script Idempotente)

Si necesitas reiniciar o re-ejecutar manualmente la base de datos y migraciones:

```bash
./scripts/setup_db.sh
```

Este script es **idempotente** (seguro de ejecutar múltiples veces). Aplica en orden:
1. DDL (Tablas, llaves primarias UUID, índices y restricciones)
2. Funciones PL/pgSQL transaccionales (`messages.sql`)
3. Procedimientos almacenados (`users.sql`)
4. Vistas de conversación (`conversations.sql`)
5. Triggers de sincronización de embeddings (`embeddings.sql`)
6. Políticas de Seguridad por Fila (**Row Level Security - RLS**)
7. Carga del corpus de datos de prueba (`database/seed.json`) y generación de embeddings con OpenAI

---

## 🛑 Detener Contenedores

```bash
docker compose down
```

---

## 🧪 Ejecución de Pruebas Automáticas

Las pruebas automatizadas se ejecutan contra una instancia real de PostgreSQL (sin mocks):

```bash
# Opción 1: Mediante script de pruebas
./scripts/run_tests.sh

# Opción 2: Directo con pytest (requiere DB levantada)
pytest tests/ -v
```

**Cobertura de pruebas:**
- Aislamiento y denegación de RLS a nivel de base de datos.
- Paginación por cursor (Keyset pagination).
- Búsqueda Full-Text (FTS).
- RAG del Copiloto IA con control de acceso y generación de citas.

---

## 🧑‍💻 Desarrollo Local (Sin Docker para el Backend)

```bash
# 1. Iniciar solo la base de datos
docker compose up -d db

# 2. Crear entorno virtual
python3 -m venv .venv
source .venv/bin/activate
pip install -r backend/requirements.txt -r requirements-test.txt

# 3. Ejecutar migraciones
./scripts/setup_db.sh

# 4. Iniciar el servidor de desarrollo
.venv/bin/uvicorn src.main:app --app-dir backend --port 8080 --reload
```

---

## 📖 Documentación Interactiva de la API

Una vez en ejecución, la documentación interactiva Swagger/OpenAPI está disponible en:

- **Swagger UI:** [http://localhost:8080/docs](http://localhost:8080/docs)
- **ReDoc:** [http://localhost:8080/redoc](http://localhost:8080/redoc)

---

## 📊 Consultas SQL Requeridas (Sección 11)

El archivo [`database/queries.sql`](database/queries.sql) contiene las 4 consultas exigidas:

1. **Paginación por Cursor (Keyset Pagination)** sin `OFFSET`.
2. **Búsqueda Full-Text (FTS)** con resaltado de coincidencias (`ts_headline`).
3. **Recuperación de Contexto RAG Seguro** (RLS + `pgvector`).
4. **Consumo Acumulado de Tokens del Copiloto por Usuario**.

---

## 📂 Estructura del Proyecto

```text
├── backend/                  # Aplicación FastAPI (Clean Architecture)
│   ├── src/
│   │   ├── domain/           # Entidades y contratos de interfaz
│   │   ├── application/      # Casos de uso (Autenticación, Copiloto RAG)
│   │   ├── infrastructure/   # Adaptadores (asyncpg, OpenAI SDK)
│   │   └── interfaces/       # Routers HTTP y WebSockets
│   └── requirements.txt
├── database/                 # Recursos de PostgreSQL
│   ├── functions/            # Funciones PL/pgSQL
│   ├── procedures/           # Procedimientos almacenados
│   ├── triggers/             # Trigger para marcar/sincronizar embeddings
│   ├── views/                # Vistas seguras de conversaciones
│   ├── ddl.sql               # Esquema DDL de tablas
│   ├── rls.sql               # Políticas de Row Level Security
│   ├── queries.sql           # Consultas SQL requeridas (Sección 11)
│   └── seed.json             # Corpus de datos semilla
├── docs/                     # Documentación técnica
│   ├── ARCHITECTURE.md       # Arquitectura del sistema y flujo de datos
│   └── DATA_MODEL.md         # Modelo ER y decisiones de normalización (3FN)
├── frontend/                 # Single Page Application (SPA) — Vanilla JS
│   ├── index.html
│   ├── css/styles.css        # Tema oscuro con estilo Glassmorphism
│   ├── js/                   # Controladores, API, WebSockets e i18n
│   └── i18n/                 # Internacionalización (es.json, en.json)
├── scripts/
│   ├── setup_db.sh           # Configuración idempotente de BD
│   ├── load_seed.py          # Cargador de corpus e integración con OpenAI
│   └── run_tests.sh          # Ejecutor de tests
├── docker-compose.yml        # Orquestación de contenedores
├── Dockerfile                # Imagen Docker de producción
├── docker-entrypoint.sh      # Script de inicio del contenedor
├── DECISIONS.md              # Log de decisiones de arquitectura
└── .env.example              # Plantilla de variables de entorno
```

---

## 🔐 Arquitectura de Seguridad

- **Row Level Security (RLS):** Todo acceso a los datos se valida en el motor PostgreSQL. Ningún usuario puede leer ni buscar contenidos de canales a los que no pertenece, incluso realizando consultas a través del Copiloto de IA.
- **pgvector Integrado con RLS:** Las búsquedas de similitud vectorial corren dentro de PostgreSQL, aplicando las políticas de RLS antes de retornar candidatos.
- **Autenticación JWT:** Manejo de sesiones sin estado con rotación de refresh tokens.
- **Eliminación Lógica (Soft Deletes):** Los mensajes eliminados mantienen trazabilidad con `rw_is_deleted = true`.

---

## 📄 Documentación Adicional

| Archivo | Contenido |
| :--- | :--- |
| [`DECISIONS.md`](DECISIONS.md) | Registro y justificación de decisiones de arquitectura y diseño |
| [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) | Arquitectura del sistema, diagramas de flujo y componentes |
| [`docs/DATA_MODEL.md`](docs/DATA_MODEL.md) | Modelo Entidad-Relación y justificación de normalización en 3FN |
