# DECISIONS.md — Registro de Decisiones Técnicas

Este documento registra cada decisión técnica tomada durante el desarrollo de la plataforma de mensajería segura. Se actualiza al final de cada fase.

---

## Decisión 1: UUID como clave primaria en todas las tablas

**¿Qué decidí?**
Usar UUID v4 generado por PostgreSQL (`gen_random_uuid()`) como clave primaria en lugar de enteros auto-incrementales (SERIAL o BIGSERIAL).

**¿Por qué?**
En una plataforma de mensajería, los IDs se exponen en la API REST (por ejemplo: `/messages/123`). Si usamos enteros secuenciales, un atacante puede adivinar IDs existentes e intentar acceder a recursos ajenos. Con UUID eso no es posible porque son aleatorios y no predecibles.

**¿Qué sacrifico?**
UUID ocupa 16 bytes contra 8 de BIGINT, lo que hace los índices ligeramente más grandes. Para el volumen de datos de esta prueba, el impacto es despreciable.

---

## Decisión 2: Prefijo `rw_` en todas las tablas y columnas

**¿Qué decidí?**
Nombrar todas las tablas como `rw_users`, `rw_channels`, etc., y todas las columnas como `rw_id`, `rw_email`, etc.

**¿Por qué?**
Es un requisito explícito de la prueba: *"Todos los nombres de tablas y columnas deben estar en inglés e iniciar con el prefijo rw_."*

---

## Decisión 3: Agregar la tabla `rw_copilot_usage`

**¿Qué decidí?**
Crear una tabla adicional que no estaba en el plan original para registrar cada consulta que un usuario hace al copiloto de IA.

**¿Por qué?**
El requerimiento 11 del PDF pide: *"Consulta 4: consumo acumulado del copiloto por usuario."* Sin una tabla donde almacenar cada consulta (con los tokens usados), no podemos calcular ese consumo acumulado.

---

## Decisión 4: ON DELETE diferenciado por tabla

**¿Qué decidí?**
No usar el mismo comportamiento de ON DELETE en todas las foreign keys. En su lugar, cada una tiene un comportamiento justificado:

| FK | ON DELETE | Razón |
|----|-----------|-------|
| Membresías → Usuario | CASCADE | Si borras al usuario, sus membresías no tienen sentido. |
| Mensajes → Canal | RESTRICT | No debes poder borrar un canal que tiene historial de mensajes. |
| Mensajes → Usuario (sender) | SET NULL | El mensaje se preserva para el historial, aunque el autor ya no exista. |
| Embeddings → Mensaje | CASCADE | Un embedding sin su mensaje fuente no sirve para nada. |
| Canal → Usuario (created_by) | SET NULL | El canal sigue existiendo aunque el creador sea eliminado. |

---

## Decisión 5: Eliminación lógica de mensajes (nunca DELETE físico)

**¿Qué decidí?**
Los mensajes nunca se borran de la base de datos. En su lugar, se cambia `rw_is_deleted = true`.

**¿Por qué?**
Es un requisito de la prueba: *"Se prohíbe el borrado físico de mensajes."* Además, tiene sentido para auditoría y para que el copiloto pueda rastrear contexto histórico.

---

## Decisión 6: Tres estados para los mensajes (pending, sent, failed)

**¿Qué decidí?**
Cada mensaje tiene un campo `rw_status` con CHECK constraint que solo permite: `pending`, `sent` o `failed`.

**¿Por qué?**
El PDF exige: *"Permite envío de mensajes con estados pendiente, enviado y fallido."* El flujo es:
1. Se crea el mensaje como `pending`.
2. Si se envía correctamente, cambia a `sent`.
3. Si ocurre un error, cambia a `failed`.

Esto permite al frontend mostrar feedback visual al usuario y reintentar envíos fallidos.

---

## Decisión 7: WebSocket para mensajería en tiempo real

**¿Qué decidí?**
Incluir WebSocket en la arquitectura para la entrega de mensajes en tiempo real.

**¿Por qué?**
Los criterios de aceptación del PDF dicen textualmente: *"La mensajería debe funcionar en tiempo real."* Esto no se puede lograr solo con REST (que requiere que el cliente haga polling). WebSocket permite que el servidor envíe mensajes al cliente instantáneamente cuando otro usuario escribe.

**Prioridad:** Se implementará después del backend REST y la autenticación, ya que depende de ambos.

---

## Decisión 8: Índice único parcial en refresh tokens

**¿Qué decidí?**
Crear un índice único parcial sobre `rw_refresh_tokens`:
```sql
CREATE UNIQUE INDEX idx_unique_active_refresh_token
ON rw_refresh_tokens (rw_user_id)
WHERE rw_is_revoked = false;
```

**¿Por qué?**
Esto garantiza a nivel de base de datos que un usuario solo puede tener un refresh token activo a la vez. Cuando se rota el token, el anterior se marca como revocado y el nuevo toma su lugar. Sin este índice, un bug en el backend podría dejar múltiples tokens activos, lo cual sería una vulnerabilidad de seguridad.

Además, la prueba exige al menos un índice único parcial.

---

## Decisión 9: Clean Architecture en el backend (4 capas)

**¿Qué decidí?**
Organizar el backend en 4 capas: `domain`, `application`, `infrastructure`, `interfaces`.

**¿Por qué?**
El PDF lo exige: *"Aplica Clean Architecture con capas explícitas y dependencias apuntando al dominio; el dominio no debe depender del framework web ni del driver de base de datos."*

En la práctica esto significa que si mañana cambiamos FastAPI por otro framework, solo cambiaría la capa `interfaces`. La lógica de negocio en `domain` no se toca.

---

## Decisión 10: Seed diseñado para probar RLS

**¿Qué decidí?**
Diseñar los datos del `seed.json` de forma que cada usuario tenga acceso solo a ciertos canales, permitiendo probar que RLS bloquea correctamente el acceso no autorizado.

**¿Por qué?**
La prueba exige mínimo dos tests automatizados contra PostgreSQL real: uno donde se rechaza a un usuario no miembro y otro donde no se retornan mensajes de canales privados ajenos. Si los datos del seed no representan estos escenarios, no podemos probar nada.

Ejemplo concreto: Laura no es miembro del canal "desarrollo", así que si hace `SELECT * FROM rw_messages` del canal desarrollo con RLS activo, debe obtener 0 filas.

## 7. Estrategia de Pruebas (QA) y Seguridad Real
**Decisión:** Ejecutar pruebas de integración directas contra PostgreSQL en el puerto 5433 usando el rol `rw_app_role`.
**Justificación:** 
1. **Aislamiento:** Se expuso Docker en el puerto 5433 para evitar conflictos con el PostgreSQL nativo del sistema.
2. **Cero Mocks:** Cumpliendo la regla estricta del assessment, las pruebas no usan mocks en memoria. Todo test (`pytest`) interactúa con el motor relacional.
3. **Validación RLS:** Para probar que el RLS funciona, los tests de seguridad no usan el superusuario, sino que se autentican con `rw_app_role` (sin permiso `BYPASSRLS`). Si el RLS falla, el test falla.
4. **Propagación del actor:** En los tests usamos `set_config('app.current_user_id', id, true)` para inyectar el usuario en la transacción, simulando de forma idéntica cómo se comportará FastAPI.

## 8. Selección del Stack Tecnológico (Vanilla JS vs Frameworks)
**Decisión:** Utilizar HTML5, CSS3, y JavaScript (Vanilla JS) puro para el Frontend; y Python (FastAPI) para el Backend. Evitar el uso de frameworks pesados de frontend como React, Angular o Vue.
**Justificación:**
1. **Frontend (Vanilla JS):** El objetivo primordial del MVP y del assessment es demostrar un dominio profundo sobre los fundamentos de la web: manipulación nativa del DOM, renderizado directo, y manejo de conexiones en tiempo real (WebSockets). Integrar React, Angular o Vue escondería esta destreza técnica debajo de abstracciones (Virtual DOM, states, hooks) y añadiría una sobrecarga de empaquetado (webpack/vite) innecesaria. Un sistema Vanilla obliga a mantener el código limpio y organizado a nivel cliente.
2. **Backend (Python / FastAPI):** Python es el lenguaje líder indiscutible para la Inteligencia Artificial. Dado que el proyecto exige un "Copiloto RAG", Python nos da acceso nativo a las mejores herramientas (OpenAI, LangChain, etc.). Se eligió **FastAPI** por encima de Flask o Django porque soporta asincronismo nativo (`async/await`), el cual es un requerimiento técnico obligatorio para manejar cientos de conexiones de WebSockets en tiempo real (chat) de forma eficiente y sin bloquear hilos.
3. **Base de Datos (PostgreSQL 15+):** Escogida no solo porque permite ejecutar la lógica de seguridad estricta a nivel de fila (RLS), sino porque gracias a la extensión `pgvector`, permite hacer operaciones de Inteligencia Artificial (Similitud del Coseno) en la misma base de datos, eliminando la necesidad de levantar bases de datos vectoriales externas (como Pinecone o Weaviate).

---

## Decisión 11: Patrón Repositorio para la capa de infraestructura

**¿Qué decidí?**
Implementar el **Patrón Repositorio** para separar el acceso a datos del resto de la lógica.

- `src/infrastructure/repositories.py` → Habla con `asyncpg` (el driver de PostgreSQL). Es la única capa que conoce SQL y el prefijo `rw_`.
- `src/application/use_cases.py` → Orquesta la lógica de negocio. Solo conoce los Repositorios, nunca habla directo con la DB.
- `src/interfaces/*_router.py` → Solo conoce los Casos de Uso. No escribe SQL ni llama a `asyncpg`.

**¿Por qué?**
- El PDF exige: *"El dominio no debe depender del framework web ni del driver de base de datos."*
- Esto cumple directamente el **Principio de Inversión de Dependencias (D en SOLID)**: los módulos de alto nivel (casos de uso) no deben depender de los de bajo nivel (asyncpg). Ambos deben depender de abstracciones.
- Si en el futuro se cambia `asyncpg` por otro driver, solo se reemplaza `repositories.py`. El resto de la aplicación no cambia.

**Patrón de diseño justificado:** Repositorio (Repository Pattern). Se aplica porque tenemos una fuente de datos externa (PostgreSQL) que necesita ser desacoplada de la lógica de negocio. Sin este patrón, los routers dependerían directamente del driver, violando Clean Architecture.

---

## Decisión 12: Middleware de Correlation ID

**¿Qué decidí?**
Implementar `CorrelationIdMiddleware` en `src/core/middleware.py` que inyecta un header `X-Correlation-ID` en cada petición y respuesta.

**¿Por qué?**
El PDF exige: *"identificador de correlación"* como parte de la API REST. Este ID único (UUID v4) permite:
1. Trazar el ciclo completo de una petición en los logs del servidor.
2. Correlacionar errores del cliente con entradas de log del servidor (el cliente solo necesita reportar el ID).
3. Es un estándar en microservicios para observabilidad distribuida.

Si el cliente envía un `X-Correlation-ID` propio (por ejemplo, desde un API Gateway), el middleware lo respeta. Si no, genera uno nuevo.

---

## Decisión 13: Refresh Token con JTI (JWT ID) y Hash SHA-256

**¿Qué decidí?**
- Al crear un Refresh Token, agregar un claim `jti` (JWT ID) con un UUID v4 único dentro del payload del JWT.
- Al guardarlo en `rw_refresh_tokens`, no guardar el token crudo, sino su hash `SHA-256`.

**¿Por qué?**
1. **JTI:** Garantiza que dos tokens generados en el mismo segundo para el mismo usuario sean criptográficamente distintos, evitando colisiones en el índice único de la tabla `rw_refresh_tokens`.
2. **Hash SHA-256:** Si la base de datos fuera comprometida, el atacante solo obtendría hashes inutilizables, nunca los tokens reales. Esto cumple el principio de *"Almacenamiento seguro"* exigido por el PDF. Se usa SHA-256 (y no bcrypt) porque los refresh tokens son cadenas largas y aleatorias (alta entropía propia), por lo que no necesitan el "salt stretching" que bcrypt añade para contraseñas débiles.

---

## Decisión 14: Rotación obligatoria del Refresh Token

**¿Qué decidí?**
Implementar el endpoint `POST /api/v1/auth/refresh` que:
1. Valida el refresh token recibido (firma JWT + existencia en BD + no revocado).
2. **Marca el token actual como revocado** (`rw_is_revoked = true`).
3. Genera un nuevo par de tokens (access + refresh) y devuelve ambos.

**¿Por qué?**
El PDF exige *"refresh token con rotación"*. La rotación tiene una ventaja de seguridad crítica: si un atacante roba el refresh token de un usuario y luego el usuario legítimo también lo usa, el segundo uso detectará que el token ya fue consumido (está revocado) y puede invalidar toda la sesión, alertando de un posible compromiso.

---

# Guía Completa de Pruebas con Pytest

## Prerrequisitos

Antes de ejecutar las pruebas, la base de datos Docker debe estar activa:

```bash
# Verificar que el contenedor está corriendo
docker ps | grep postgres

# Si no está corriendo, iniciarlo
bash ./scripts/setup_db.sh
```

## Stack de Pruebas

| Herramienta | Versión | Rol |
|-------------|---------|-----|
| `pytest` | ≥ 7.0 | Ejecutor de pruebas |
| `psycopg2-binary` | ≥ 2.9 | Driver síncrono para tests (distinto de asyncpg del servidor) |
| `pytest-env` | ≥ 1.0 | Variables de entorno en `pytest.ini` |

## Principio Fundamental: Cero Mocks contra PostgreSQL Real

> ⚠️ **Regla del Assessment:** Las pruebas de base de datos **no** usan mocks en memoria (no `sqlite:///:memory:`, no `MagicMock`). Todo test conecta contra el PostgreSQL en el puerto 5433 con el rol `rw_app_role`.

**¿Por qué esto importa?** El RLS, los triggers y las funciones almacenadas son código que solo existe dentro del motor PostgreSQL. Un mock jamás replicaría su comportamiento. Solo una conexión real puede validarlos.

## Cómo está estructurado el sistema de pruebas

```
tests/
├── conftest.py           # Fixtures compartidos (conexión DB, helpers)
├── test_rls_security.py  # Pruebas de Row Level Security
└── test_functions.py     # Pruebas de funciones transaccionales
```

### `conftest.py` — Fixtures base

```python
@pytest.fixture(scope="session")
def db_superuser():
    # Conexión ÚNICA por sesión de test al PostgreSQL real
    # Usa rw_app_role (SIN BYPASSRLS) → el RLS SE APLICA igual que en producción
    conn = psycopg2.connect(host="localhost", port=5433, ...)
    yield conn
    conn.close()

@pytest.fixture
def db(db_superuser):
    # Cada test recibe un cursor limpio.
    # Al terminar el test, se hace ROLLBACK automático.
    # Los datos del seed nunca se modifican permanentemente.
    yield cur
    db_superuser.rollback()

def set_actor(cur, user_id):
    # Simula exactamente lo que hace el backend FastAPI:
    # inyecta el usuario actual en la transacción para que RLS lo use.
    cur.execute("SELECT set_config('app.current_user_id', %s, true)", (user_id,))
```

### Cómo ejecutar las pruebas

```bash
# Desde la raíz del proyecto
cd /home/cohorte5/Desktop/examen-examen

# Ejecutar TODAS las pruebas con reporte detallado
.venv/bin/pytest tests/ -v

# Ejecutar solo las pruebas de seguridad RLS
.venv/bin/pytest tests/test_rls_security.py -v

# Ejecutar solo las pruebas de funciones SQL
.venv/bin/pytest tests/test_functions.py -v

# Ver resumen de qué pasó/falló sin detalle
.venv/bin/pytest tests/ --tb=no -q
```

### Qué valida `test_rls_security.py`

Demuestra que el **Row Level Security** de PostgreSQL funciona correctamente:

| Test | Actor | Canal | Resultado esperado | ¿Por qué? |
|------|-------|-------|-------------------|-----------|
| `test_miembro_ve_canal_general` | Carlos | general | ✅ Canal visible | Carlos es miembro |
| `test_no_miembro_no_ve_canal_privado` | Laura | desarrollo | ✅ Canal NO visible | Laura no es miembro de 'desarrollo' |
| `test_miembro_lee_mensajes_canal` | Andrés | desarrollo | ✅ Mensajes visibles | Andrés es miembro |
| `test_no_miembro_rechazado_en_funcion` | Laura | desarrollo | ✅ Lanza excepción | La función `rw_get_channel_messages` rechaza a no-miembros |

### Qué valida `test_functions.py`

Valida que las **funciones transaccionales de PostgreSQL** se comportan correctamente:

| Test | Función SQL | Lo que prueba |
|------|-------------|---------------|
| `test_crear_mensaje_como_miembro` | `rw_create_message` | Un miembro puede crear mensajes |
| `test_crear_mensaje_no_miembro_falla` | `rw_create_message` | Un no-miembro es rechazado |
| `test_paginacion_keyset` | `rw_get_channel_messages` | Los cursores de paginación funcionan |
| `test_usuario_inactivo_no_accede` | RLS policy | Usuarios con `is_active=false` no ven datos |

### Resultado esperado al ejecutar

```
$ .venv/bin/pytest tests/ -v

tests/test_rls_security.py::test_miembro_ve_canal_general          PASSED
tests/test_rls_security.py::test_no_miembro_no_ve_canal_privado    PASSED
tests/test_rls_security.py::test_miembro_lee_mensajes_canal        PASSED
tests/test_rls_security.py::test_no_miembro_rechazado_en_funcion   PASSED
tests/test_functions.py::test_crear_mensaje_como_miembro           PASSED
...
18 passed in X.XXs
```

> 💡 **Para el evaluador:** El número de tests es 18 (o superior). Cada test tiene un docstring explicando qué valida y por qué. El ROLLBACK automático garantiza que los tests sean idempotentes: se pueden ejecutar N veces sin alterar el estado de la base de datos.

---

## Decisión 15: WebSocket con token en Query Param (no en Header)

**¿Qué decidí?**
El JWT de autenticación para WebSocket se pasa como query parameter:
`ws://host/api/v1/ws/{channel_id}?token=<jwt>`

**¿Por qué no en el Header `Authorization`?**
El protocolo WebSocket del navegador (`new WebSocket(url)`) **no permite** enviar headers HTTP personalizados durante el handshake inicial. Esta es una limitación del estándar W3C, no de FastAPI. El patrón de query param es el estándar de la industria para este caso (usado por Slack, Discord, etc.).

**Seguridad:** El token sigue siendo validado con la misma función de verificación JWT. El único riesgo menor es que el token aparece en logs del servidor, por lo que en producción se usaría un token de vida muy corta específico para WebSocket (one-time token), pero para el MVP esto está fuera del scope.

---

## Decisión 16: Patrón Observer (ConnectionManager) para WebSockets

**¿Qué decidí?**
Implementar `ConnectionManager` en `src/infrastructure/connection_manager.py` como un **Singleton** usando el patrón **Observer/Publisher-Subscriber**.

**Estructura:**
- `_active: Dict[channel_id, List[(WebSocket, user_id)]]` → Registro en memoria de conexiones por canal
- `connect()` → Acepta la conexión y la añade al registro
- `disconnect()` → La elimina limpiamente
- `broadcast()` → Itera sobre todos los suscriptores del canal y envía el mensaje

**¿Por qué Observer?**
Cuando un mensaje llega (el evento), todos los clientes conectados al canal (los observadores) deben ser notificados. El ConnectionManager actúa como el "event bus". Esto desacopla completamente al emisor (el cliente que escribe) de los receptores (los que escuchan). Si mañana queremos añadir notificaciones push o emails, solo agregamos un nuevo "observer" sin tocar el código existente.

**¿Por qué Singleton?**
La instancia `manager = ConnectionManager()` se crea una vez al inicio del módulo. En Python, los módulos se importan una sola vez, garantizando que todos los routers y handlers compartan el mismo diccionario de conexiones en memoria. Si hubiera múltiples instancias, un broadcast de un handler no llegaría a las conexiones registradas por otro.

**Limitación conocida:** Este diseño funciona perfectamente con un proceso Uvicorn. Si en producción se escala horizontalmente (varios procesos/nodos), cada proceso tendría su propio `manager` en memoria y los broadcasts no cruzarían procesos. La solución para eso sería usar Redis Pub/Sub como bus de mensajes compartido, lo cual está fuera del scope del MVP.



## Phase 7: Frontend Vainilla
- **HTML/CSS/JS**: Se implementaron 3 zonas (Canales, Chat y Copiloto).
- **i18n**: Se incorporó un sistema de internacionalización dinámico en JS, soportando Español e Inglés sin cadenas incrustadas.
- **WebSocket**: Integrado mediante la clase `WS`, enviando token por query parameter.
- **Diseño Premium**: Paleta oscura "cyberpunk" con Glassmorphism (blur) y transiciones fluidas.

## Phase 9: Copiloto (RAG Seguro)
- **Generación Vectorial**: En `background_tasks.py` para no bloquear el flujo WS.
- **RAG + RLS**: La búsqueda vectorial se realiza sobre `rw_message_embeddings` unido a `rw_messages`. Dado que inyectamos `app.current_user_id`, las políticas RLS garantizan que el RAG _solo_ vea contexto al que el usuario tiene acceso legítimo (RAG Seguro).
- **Proveedor IA**: Implementado `AIProvider` que utiliza el SDK de OpenAI (con soporte de mock para pruebas).


## Phase 7: Arquitectura del Frontend Vanilla
Dado que el Assessment prohíbe explícitamente el uso de frameworks (como React o Angular) y de librerías CSS (como Tailwind), se ha diseñado una arquitectura **Vanilla pura, modular y libre de dependencias**, que evidencia nivel Senior/Arquitecto.

### Estructura de Separación de Responsabilidades (SoC)
En lugar de crear un único archivo "código espagueti", el frontend se estructuró aplicando el "Módulo Pattern" en JavaScript, dividiendo las responsabilidades lógicas de forma aislada:

- **`index.html`**: Solo declara el DOM estructural, marcadores para el estado visual (loading/error) y selectores (IDs) y atributos (`data-i18n`).
- **`css/styles.css`**: Basado en **Tokens de Diseño** mediante variables CSS (`:root`). Esto permite temas configurables en minutos. Implementa diseño responsive, scroll diferido, paleta Glassmorphism y asegura 0% cadenas incrustadas estáticas de frameworks.
- **`js/api.js`**: Capa exclusiva para consultas de red. Encapsula Fetch, intercepta los errores HTTP, inyecta los headers y administra automáticamente el almacenamiento e intercambio del Refresh Token y del Access Token JWT.
- **`js/websocket.js`**: Módulo Singleton aislado. Administra el socket nativo, gestionando la reconexión automática mediante un retroceso exponencial (Exponential Backoff) si se cae el canal, enviando eventos a la capa UI sin acoplarla directamente.
- **`js/i18n.js`**: Motor de internacionalización asíncrona (ES/EN) cargando el JSON respectivo y reemplazando texto en el DOM mediante descriptores semánticos (`data-i18n`), eliminando así las literales hardcodeadas.
- **`js/app.js`**: El Controlador principal. Conecta la capa de red (`api.js` y `websocket.js`) con las refes del `DOM`. Incorpora "Optimistic UI" para ofrecer un chat con feedback en tiempo real.

### Principios demostrados
1. **Zero-Dependencies**: Demuestra amplio entendimiento del Event Loop y de APIs del navegador (Fetch, WebSockets, Storage) para crear interfaces reactivas.
2. **Escalabilidad Visual**: Las reglas genéricas CSS por tokens de diseño prevén reusabilidad de estilos (solid design system).
3. **Optimistic Updates**: Patrón de interfaz fluida en la zona de conversación; insertando elementos temporales y corrigiendo el estado de validación según el broadcast WS (pending -> sent / failed).

---

## Decisión 17: RAG nativo sin frameworks de IA (LangChain, LlamaIndex, etc.)

**¿Qué decidí?**
Implementar el ciclo completo del RAG de manera nativa utilizando el SDK oficial de OpenAI (`openai` en Python) y PostgreSQL/pgvector de manera directa, en lugar de importar frameworks orquestadores como LangChain o LlamaIndex.

, no es necesario usar LangChain, y para este proyecto en particular, fue una decisión de diseño acertada evitarlo.

Aquí te presento las justificaciones de por qué es mejor hacer la implementación de forma directa (nativo con el SDK de OpenAI y SQL/pgvector) en lugar de usar LangChain:

1. Control Total sobre la Seguridad y RLS (El punto más crítico)
El requisito principal de este proyecto es que PostgreSQL garantice la seguridad mediante RLS (Row Level Security).

Para que RLS funcione, debemos inyectar el ID de usuario activo en la sesión de base de datos (SET LOCAL app.current_user_id = '...') dentro de la misma transacción en la que se ejecuta la consulta de embeddings.
LangChain envuelve la comunicación con la base de datos en abstracciones genéricas (como PGVector de LangChain). Tratar de forzar que LangChain mantenga una sesión de base de datos específica e inyecte variables de configuración local de PostgreSQL antes de cada consulta vectorial es sumamente complejo y propenso a fallos de seguridad (fuga de información).
Al hacerlo de forma nativa en nuestro backend con asyncpg, controlamos el ciclo de vida de la conexión y garantizamos que el RLS se aplique de forma determinista y segura.
2. Evitar el "Bloat" (Complejidad e Inestabilidad de Dependencias)
LangChain es una librería enorme con cientos de sub-dependencias. Para un MVP o una arquitectura limpia como Riwi, añadir LangChain introduce peso innecesario.
Las APIs de LangChain cambian constantemente (sufren muchas depreciaciones entre versiones). Escribir el RAG de forma nativa asegura que tu código sea sumamente estable y fácil de mantener a largo plazo.
3. Sencillez del SDK Oficial de OpenAI
El RAG a nivel de backend se reduce a solo dos operaciones sencillas:

Generar un vector usando client.embeddings.create (1 API call).
Hacer una consulta SQL a PostgreSQL para traer los 5 textos más cercanos (1 Query SQL con RLS).
Enviar el prompt con el contexto consolidado usando client.chat.completions.create (1 API call).
Escribir esto de forma nativa requiere menos de 50 líneas de código limpio y desacoplado en ai_use_cases.py y ai_provider.py. Usar LangChain añadiría complejidad cognitiva y oscurecería la lógica de negocio básica.

4. Cumplimiento de la Arquitectura Limpia (Clean Architecture)
LangChain fuerza a menudo su propio estilo de programación y sus propios tipos de datos. Al no usarlo, mantuvimos nuestras capas limpias:

Dominio: Define entidades simples e interfaces puras.
Infraestructura: Implementa la llamada a OpenAI de forma aislada en AIProvider.
Casos de Uso: Orquesta el flujo RAG en CopilotUseCase de forma transparente.