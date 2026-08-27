# PLAN PARA OPENCODE --- DESARROLLO PASO A PASO

## Prueba técnica: plataforma interna de mensajería segura

> **Objetivo:** darle a OpenCode una secuencia de trabajo clara,
> verificable y orientada a requisitos.\
> **Regla principal:** no avanzar a la siguiente fase hasta comprobar
> que la fase actual funciona.

------------------------------------------------------------------------

# 0. Contexto y stack decidido

## Stack

-   Backend: Python + FastAPI
-   Frontend: HTML + CSS + JavaScript Vanilla
-   Database: PostgreSQL 15+
-   Vector search: pgvector
-   Authentication: JWT + refresh token
-   Real-time messaging: WebSocket
-   Migrations: Alembic
-   Testing: pytest + PostgreSQL real
-   Infrastructure: Docker Compose
-   API docs: Swagger/OpenAPI

## Principio de implementación

No agregar React, Tailwind, Django, microservicios ni tecnologías
adicionales salvo que un requisito real de la prueba lo justifique.

La prioridad es:

1.  Base de datos y seguridad.
2.  Backend y autenticación.
3.  RLS y reglas de negocio.
4.  Frontend funcional.
5.  Tiempo real.
6.  RAG seguro.
7.  Tests.
8.  Docker y documentación.
9.  Mejoras visuales solo si queda tiempo.

------------------------------------------------------------------------

# 1. INSTRUCCIONES GENERALES PARA OPENCODE

Antes de modificar código:

1.  Inspeccionar el repositorio.
2.  Revisar archivos existentes.
3.  No borrar trabajo existente sin justificarlo.
4.  Crear un plan antes de implementar cada fase.
5.  Implementar una fase por vez.
6.  Ejecutar pruebas después de cada fase.
7.  Corregir errores antes de continuar.
8.  Mantener cambios pequeños y verificables.
9.  No implementar funcionalidades que no estén relacionadas con los
    requisitos.
10. Documentar decisiones técnicas importantes.
11. Nunca saltarse las pruebas de seguridad.
12. Nunca sustituir PostgreSQL real por mocks para los tests de RLS.

## Regla crítica

La seguridad debe existir en PostgreSQL, no únicamente en FastAPI.

El backend debe obtener el usuario autenticado desde el JWT y propagarlo
hasta PostgreSQL mediante:

``` sql
app.current_user_id
```

Las operaciones sensibles deben quedar protegidas por RLS y reglas de
base de datos.

------------------------------------------------------------------------

# 2. FASE 0 --- AUDITAR EL REPOSITORIO

## Objetivo

Antes de programar, entender qué existe.

## Tareas

-   Revisar estructura del proyecto.
-   Detectar si ya existe backend.
-   Detectar si ya existe frontend.
-   Detectar Docker.
-   Detectar configuración PostgreSQL.
-   Detectar migraciones.
-   Detectar tests.
-   Detectar documentación.
-   Detectar variables de entorno.

## Entregable

Crear:

``` text
docs/CURRENT_STATE.md
```

Con:

-   Qué existe.
-   Qué falta.
-   Qué se reutilizará.
-   Qué se debe crear.

## Criterio de salida

No modificar arquitectura todavía.

Primero producir un diagnóstico.

------------------------------------------------------------------------

# 3. FASE 1 --- DISEÑAR EL MODELO DE DATOS

## Objetivo

Diseñar la base de datos antes del backend.

No comenzar por FastAPI.

## 3.1 Identificar entidades

Partir de las necesidades de la prueba y validar las entidades
necesarias.

Como mínimo estudiar:

``` text
User
Channel
ChannelMember
Message
RefreshToken
MessageEmbedding
```

Agregar otra entidad solamente si una regla real lo necesita.

## 3.2 Definir relaciones

Ejemplo:

``` text
User
  |
  +----< ChannelMember >---- Channel
                              |
                              +----< Message
```

## 3.3 Definir cardinalidades

Documentar:

-   1:N
-   N:M
-   1:1 cuando aplique.

## 3.4 Normalizar

Comprobar:

-   1FN
-   2FN
-   3FN

No crear tablas artificiales solamente para decir que están
normalizadas.

## 3.5 Definir reglas de negocio

Documentar, como mínimo:

-   Un usuario puede pertenecer a múltiples canales.
-   Un canal puede tener múltiples miembros.
-   Un mensaje pertenece a un canal.
-   Un mensaje tiene un autor.
-   Solo miembros autorizados pueden consultar mensajes.
-   No se permite borrado físico de mensajes.
-   El copiloto solo puede recuperar información autorizada.

## Entregables

Crear:

``` text
database/
docs/
```

y documentar el modelo.

También preparar el MER que posteriormente se entregará como PDF.

## Criterio de salida

No continuar hasta tener:

-   Entidades.
-   Relaciones.
-   PK.
-   FK.
-   Cardinalidades.
-   Reglas de negocio.
-   3FN.

------------------------------------------------------------------------

# 4. FASE 2 --- CREAR LA ESTRUCTURA PostgreSQL

## Objetivo

Implementar primero el esquema SQL.

## 4.1 Base de datos

Crear:

``` text
bd_nombre_apellido_clan
```

## 4.2 Tablas

Las tablas deben:

-   Estar en inglés.
-   Usar prefijo `rw_`.

Ejemplo:

``` text
rw_users
rw_channels
rw_channel_members
rw_messages
rw_refresh_tokens
rw_message_embeddings
```

## 4.3 Constraints

Implementar explícitamente:

-   PRIMARY KEY
-   FOREIGN KEY
-   UNIQUE
-   NOT NULL
-   CHECK

## 4.4 ON DELETE

Cada FK debe tener un comportamiento explícito:

``` text
CASCADE
RESTRICT
SET NULL
```

según la regla de negocio.

Documentar la decisión.

## 4.5 Fechas

Usar:

``` sql
timestamptz
```

Mantener las fechas en UTC.

## 4.6 Índices

Crear los índices necesarios para:

-   membresías.
-   mensajes.
-   búsqueda.
-   ordenamiento.
-   consultas por canal.
-   consultas por usuario.

Además implementar el índice único parcial requerido por la prueba.

## Criterio de salida

Ejecutar el DDL desde cero en PostgreSQL limpio.

Debe terminar sin errores.

------------------------------------------------------------------------

# 5. FASE 3 --- SEED Y CORPUS

## Objetivo

Preparar datos reproducibles.

Crear:

``` text
database/seed.json
```

Documentar:

-   usuarios.
-   canales.
-   miembros.
-   mensajes.
-   relaciones.
-   reglas representadas.

Crear un proceso reproducible para cargar el seed.

## Criterio de salida

Una base vacía debe poder pasar de:

``` text
database vacía
```

a:

``` text
database funcional + datos de prueba
```

con un comando/documentación clara.

------------------------------------------------------------------------

# 6. FASE 4 --- FUNCIONES Y PROCEDIMIENTOS PostgreSQL

## Objetivo

Colocar la lógica crítica en PostgreSQL.

Crear:

``` text
database/functions/
database/procedures/
database/views/
```

## Implementar funciones para operaciones críticas

Evaluar e implementar funciones para:

-   Crear mensaje.
-   Editar mensaje.
-   Eliminar lógicamente mensaje.
-   Obtener mensajes.
-   Buscar mensajes.
-   Obtener contexto autorizado del copiloto.

## Procedimientos

Implementar como mínimo los procedimientos exigidos por la prueba.

La prueba solicita operaciones de consulta y edición/eliminación de
usuarios.

## Reglas

Las operaciones deben:

-   Validar permisos.
-   Ser transaccionales cuando corresponda.
-   Evitar estados parciales.
-   No usar SQL dinámico inseguro.
-   No concatenar valores proporcionados por usuarios.

## Criterio de salida

Probar las funciones y procedimientos directamente en PostgreSQL.

------------------------------------------------------------------------

# 7. FASE 5 --- VIEWS

## Objetivo

Crear las vistas necesarias para consultas complejas y documentadas.

Por ejemplo:

``` text
conversation view
```

Debe permitir obtener información de conversaciones respetando las
reglas de seguridad.

No usar la vista para saltarse RLS.

## Criterio de salida

Las vistas deben funcionar con el esquema de permisos definido.

------------------------------------------------------------------------

# 8. FASE 6 --- RLS --- LA PARTE MÁS IMPORTANTE

## Objetivo

Garantizar seguridad directamente en PostgreSQL.

## 8.1 Activar RLS

Aplicar RLS a:

``` text
rw_channels
rw_messages
```

y a otras tablas si la arquitectura lo requiere.

## 8.2 Crear rol de aplicación

Crear un rol utilizado por la aplicación.

Verificar que NO tenga:

``` text
BYPASSRLS
```

## 8.3 Actor

Utilizar:

``` sql
SET LOCAL app.current_user_id = '...';
```

dentro de la transacción.

## 8.4 Regla de canales

Un usuario solamente puede acceder a canales donde tenga membresía.

## 8.5 Regla de mensajes

Un usuario solamente puede acceder a mensajes pertenecientes a canales
donde tenga membresía.

## 8.6 No confiar en user_id del frontend

Nunca utilizar:

``` json
{
  "user_id": 123
}
```

como fuente de autoridad.

El actor debe derivarse del JWT.

## Criterio de salida

Probar directamente:

``` text
Usuario A -> Canal A -> permitido
Usuario A -> Canal B privado -> rechazado
```

No continuar hasta que RLS funcione.

------------------------------------------------------------------------

# 9. FASE 7 --- MENSAJES Y ESTADOS

## Objetivo

Implementar correctamente el ciclo de vida de mensajes.

Estados requeridos:

``` text
pending
sent
failed
```

## Persistencia

No utilizar borrado físico:

``` sql
DELETE FROM rw_messages;
```

Para eliminación utilizar eliminación lógica.

## Edición

La edición debe preservar la información necesaria para manejar
correctamente los estados y fallos.

## Transacciones

Una operación sensible debe ser atómica:

``` text
BEGIN
  validar
  modificar
  actualizar relaciones
COMMIT
```

Ante error:

``` text
ROLLBACK
```

## Criterio de salida

Probar:

-   crear.
-   editar.
-   eliminar lógicamente.
-   fallar.
-   recuperar estado.

------------------------------------------------------------------------

# 10. FASE 8 --- BÚSQUEDA Y KEYSET PAGINATION

## Objetivo

Implementar historial y búsqueda.

## Historial

No usar:

``` sql
OFFSET
```

Implementar keyset pagination.

Conceptualmente:

``` sql
WHERE (created_at, id) < (:cursor_created_at, :cursor_id)
ORDER BY created_at DESC, id DESC
LIMIT :limit;
```

## Búsqueda

Implementar búsqueda de mensajes con resaltado.

La búsqueda también debe respetar autorización/RLS.

## Criterio de salida

Verificar:

-   primera página.
-   siguiente página.
-   cursor.
-   no duplicados.
-   no OFFSET.
-   resultados solamente autorizados.

------------------------------------------------------------------------

# 11. FASE 9 --- TRIGGER Y VECTOR

## Objetivo

Preparar la infraestructura para RAG.

Activar pgvector.

Crear la estructura para embeddings.

## Trigger

Implementar el mecanismo requerido para mantener consistente la
información de embeddings cuando cambien los mensajes.

No introducir una arquitectura compleja innecesaria.

## Criterio de salida

Comprobar:

``` text
message
  ↓
insert/update
  ↓
vector state actualizado
```

------------------------------------------------------------------------

# 12. FASE 10 --- FASTAPI

## Objetivo

Construir el backend sobre una base de datos ya funcional.

## Arquitectura

``` text
interfaces
    ↓
application
    ↓
domain
    ↓
infrastructure
```

El dominio no debe importar:

-   FastAPI.
-   SQLAlchemy.
-   PostgreSQL driver.

## Estructura

``` text
backend/app/
├── domain/
├── application/
├── infrastructure/
└── interfaces/
```

## Reglas

Los casos de uso deben ser pequeños.

Los controllers no deben contener lógica de negocio.

## Criterio de salida

FastAPI debe arrancar y conectar correctamente con PostgreSQL.

------------------------------------------------------------------------

# 13. FASE 11 --- AUTENTICACIÓN

## Objetivo

Implementar login seguro.

## Password

Utilizar un algoritmo de hash seguro.

Nunca almacenar passwords en texto plano.

## Login

``` text
POST /auth/login
```

Debe devolver:

-   access token.
-   refresh token.

## Access token

Debe ser de vida corta.

## Refresh token

Debe:

-   almacenarse de forma segura.
-   rotarse.
-   invalidar el anterior al rotar.

## Actor

El usuario autenticado se obtiene del token.

Nunca del body.

## Criterio de salida

Probar:

-   login correcto.
-   password incorrecta.
-   token inválido.
-   token expirado.
-   refresh válido.
-   refresh reutilizado/inválido.

------------------------------------------------------------------------

# 14. FASE 12 --- PROPAGAR EL ACTOR A PostgreSQL

## Objetivo

Conectar autenticación con RLS.

Flujo:

``` text
JWT
 ↓
FastAPI
 ↓
user_id
 ↓
transacción PostgreSQL
 ↓
SET LOCAL app.current_user_id
 ↓
RLS
```

Cada operación sensible debe ejecutarse dentro del contexto correcto.

## Criterio de salida

Una petición autenticada como Usuario A debe comportarse como Usuario A
dentro de PostgreSQL.

------------------------------------------------------------------------

# 15. FASE 13 --- API REST

## Endpoints mínimos

Evaluar e implementar:

``` text
POST   /auth/login
POST   /auth/refresh

GET    /channels
GET    /channels/{channel_id}/messages
POST   /channels/{channel_id}/messages

PATCH  /messages/{message_id}
DELETE /messages/{message_id}

GET    /search/messages

POST   /copilot/query

GET    /users
```

Los nombres definitivos deben ajustarse al diseño final.

## Cada endpoint debe tener

-   status codes correctos.
-   validación.
-   errores uniformes.
-   correlation ID.
-   autenticación.
-   autorización.
-   keyset pagination cuando aplique.

## Criterio de salida

Swagger/OpenAPI debe mostrar y describir los endpoints.

------------------------------------------------------------------------

# 16. FASE 14 --- FRONTEND VANILLA

## Objetivo

Crear únicamente la interfaz necesaria para cumplir la prueba.

## No utilizar

-   React.
-   Tailwind.
-   Framework adicional.

## Estructura

``` text
frontend/
├── index.html
├── css/
│   ├── main.css
│   └── responsive.css
└── js/
    ├── app.js
    ├── api.js
    ├── auth.js
    ├── chat.js
    ├── search.js
    ├── copilot.js
    ├── websocket.js
    └── i18n.js
```

## Interfaz mínima

Debe contener:

``` text
Conversación
Copiloto
Perfil
```

## Funcionalidades

-   Login.
-   Lista de conversaciones.
-   Historial.
-   Enviar mensaje.
-   Editar mensaje.
-   Eliminar mensaje.
-   Buscar.
-   Copiloto.
-   Perfil.

------------------------------------------------------------------------

# 17. FASE 15 --- ESTADOS DEL FRONTEND

Implementar:

``` text
loading
empty
error
pending
sent
failed
```

## Mensaje

``` text
Usuario escribe
    ↓
pending
    ↓
servidor
    ↓
sent
```

Si falla:

``` text
pending
    ↓
failed
```

Debe existir una forma clara de visualizar el error.

------------------------------------------------------------------------

# 18. FASE 16 --- HISTORIAL LAZY + SCROLL

## Objetivo

Cumplir la carga diferida del historial.

Flujo:

``` text
usuario llega al inicio del historial
        ↓
solicitar página anterior
        ↓
recibir mensajes
        ↓
insertar mensajes
        ↓
mantener posición del scroll
```

No utilizar OFFSET.

------------------------------------------------------------------------

# 19. FASE 17 --- WEBSOCKET

## Objetivo

Cumplir mensajería en tiempo real.

WebSocket se utilizará específicamente para comunicación en tiempo real.

REST seguirá manejando:

-   login.
-   historial.
-   búsqueda.
-   operaciones CRUD.
-   copiloto.

## Flujo

``` text
Usuario A
   ↓
WebSocket
   ↓
FastAPI
   ↓
persistencia
   ↓
notificación
   ↓
Usuario B
```

## Criterio de salida

Abrir dos clientes y comprobar:

``` text
Cliente A envía
      ↓
Cliente B recibe sin recargar
```

------------------------------------------------------------------------

# 20. FASE 18 --- INTERNACIONALIZACIÓN

Crear:

``` text
frontend/i18n/es.json
frontend/i18n/en.json
```

No incrustar textos de UI directamente en el código.

Debe poder cambiarse:

``` text
ES
EN
```

La prueba exige español e inglés.

------------------------------------------------------------------------

# 21. FASE 19 --- RESPONSIVE

Comprobar:

-   desktop.
-   tablet.
-   mobile.

Priorizar funcionalidad.

No invertir tiempo excesivo en:

-   animaciones.
-   efectos.
-   diseño ornamental.

------------------------------------------------------------------------

# 22. FASE 20 --- RAG

## Objetivo

Implementar un copiloto que responda únicamente utilizando contexto
autorizado.

Flujo:

``` text
Pregunta
   ↓
Usuario autenticado
   ↓
Canales autorizados
   ↓
Retrieval
   ↓
Contexto autorizado
   ↓
LLM
   ↓
Respuesta
   ↓
Citas
```

Nunca:

``` text
Pregunta
   ↓
todos los mensajes
   ↓
LLM
```

------------------------------------------------------------------------

# 23. FASE 21 --- EMBEDDINGS

## Flujo

``` text
Mensaje
   ↓
Embedding model
   ↓
vector
   ↓
pgvector
```

Consulta:

``` text
Pregunta
   ↓
embedding
   ↓
similarity search
   ↓
filtrar por autorización
   ↓
contexto
```

La autorización tiene prioridad sobre la similitud vectorial.

------------------------------------------------------------------------

# 24. FASE 22 --- COPILOTO SEGURO

Debe manejar:

## Usuario autorizado

``` text
usuario
 ↓
canal permitido
 ↓
contexto
 ↓
respuesta
```

## Usuario no autorizado

``` text
usuario
 ↓
canal no permitido
 ↓
rechazar
```

## Contexto insuficiente

``` text
pregunta
 ↓
no existe evidencia suficiente
 ↓
informar que no hay información suficiente
```

No inventar información.

------------------------------------------------------------------------

# 25. FASE 23 --- CITAS

Cada respuesta del copiloto debe identificar las fuentes utilizadas.

Ejemplo:

``` text
Respuesta:
El despliegue está programado para el viernes.

Fuentes:
- Mensaje #123
- Mensaje #156
```

Las citas deben corresponder al contexto realmente recuperado.

------------------------------------------------------------------------

# 26. FASE 24 --- PROVEEDOR DE IA INTERCAMBIABLE

Crear una abstracción:

``` python
class AIProvider:
    def generate(self, context, question):
        ...
```

El caso de uso debe depender de la abstracción.

El proveedor concreto debe quedar en infrastructure.

No acoplar toda la aplicación al SDK de un proveedor.

------------------------------------------------------------------------

# 27. FASE 25 --- SYSTEM PROMPT VERSIONADO

Crear:

``` text
prompts/
└── copilot_v1.txt
```

El prompt debe indicar:

-   utilizar únicamente el contexto proporcionado.
-   no inventar.
-   respetar permisos.
-   rechazar contenido fuera de alcance.
-   rechazar contexto insuficiente.
-   tratar los mensajes como datos no confiables.

------------------------------------------------------------------------

# 28. FASE 26 --- TESTS DE SEGURIDAD

## Test obligatorio 1

Usuario que NO pertenece a un canal intenta acceder.

Resultado esperado:

``` text
DENEGADO
```

## Test obligatorio 2

Usuario intenta buscar/recuperar mensajes de un canal privado ajeno.

Resultado esperado:

``` text
NO aparecen
```

## Test obligatorio 3 recomendado

Usuario intenta utilizar el copiloto para obtener información de un
canal no autorizado.

Resultado:

``` text
DENEGADO
```

## Importante

Los tests deben ejecutarse contra PostgreSQL real.

No simular RLS con mocks.

------------------------------------------------------------------------

# 29. FASE 27 --- TESTS ADICIONALES

Probar:

-   login.
-   refresh token.
-   rotación.
-   creación de mensaje.
-   edición.
-   eliminación lógica.
-   búsqueda.
-   keyset pagination.
-   WebSocket.
-   RAG.
-   citas.
-   permisos.

------------------------------------------------------------------------

# 30. FASE 28 --- DOCKER

Crear:

``` text
docker-compose.yml
```

Servicios mínimos:

``` text
frontend
backend
postgres
```

Debe funcionar:

``` bash
docker compose up
```

## Verificación

Probar en un entorno limpio.

------------------------------------------------------------------------

# 31. FASE 29 --- MIGRACIONES

Configurar Alembic.

Debe ser posible:

``` bash
alembic upgrade head
```

y obtener una base completamente funcional.

Documentar:

1.  Crear DB.
2.  Ejecutar migraciones.
3.  Cargar seed.
4.  Arrancar backend.
5.  Abrir frontend.

------------------------------------------------------------------------

# 32. FASE 30 --- VARIABLES DE ENTORNO

Crear:

``` text
.env.example
```

Nunca subir secretos.

Ejemplo:

``` text
DATABASE_URL=
JWT_SECRET=
JWT_REFRESH_SECRET=
AI_API_KEY=
AI_MODEL=
```

------------------------------------------------------------------------

# 33. FASE 31 --- DOCUMENTACIÓN

Crear:

``` text
README.md
ARCHITECTURE.md
DECISIONS.md
```

## README

Incluir:

-   requisitos.
-   instalación.
-   Docker.
-   variables.
-   migraciones.
-   seed.
-   ejecución.
-   tests.
-   Swagger.

## ARCHITECTURE

Explicar:

-   Clean Architecture.
-   flujo HTTP.
-   autenticación.
-   PostgreSQL.
-   RLS.
-   WebSocket.
-   RAG.

## DECISIONS

Documentar:

-   por qué FastAPI.
-   por qué JavaScript Vanilla.
-   por qué WebSocket.
-   por qué PostgreSQL/pgvector.
-   decisiones de RLS.
-   decisiones de eliminación lógica.
-   recortes del MVP.

------------------------------------------------------------------------

# 34. FASE 32 --- SWAGGER

Verificar:

``` text
/docs
```

Debe documentar:

-   auth.
-   channels.
-   messages.
-   search.
-   copilot.
-   users.

Probar endpoints desde Swagger.

------------------------------------------------------------------------

# 35. FASE 33 --- REVISIÓN CONTRA REQUISITOS

Antes de entregar, revisar uno por uno.

## Base de datos

-   [ ] PostgreSQL 15+
-   [ ] nombre correcto
-   [ ] tablas con rw\_
-   [ ] columnas en inglés
-   [ ] PK
-   [ ] FK
-   [ ] ON DELETE
-   [ ] UNIQUE
-   [ ] índice único parcial
-   [ ] NOT NULL
-   [ ] CHECK
-   [ ] timestamptz UTC

## PostgreSQL avanzado

-   [ ] funciones
-   [ ] procedimientos
-   [ ] views
-   [ ] triggers
-   [ ] RLS
-   [ ] rol sin BYPASSRLS
-   [ ] app.current_user_id
-   [ ] transacciones
-   [ ] no SQL inseguro

## Seguridad

-   [ ] password hash
-   [ ] JWT
-   [ ] access token corto
-   [ ] refresh token
-   [ ] rotación
-   [ ] actor desde JWT
-   [ ] no confiar en user_id del body
-   [ ] RLS

## Backend

-   [ ] Clean Architecture
-   [ ] dominio independiente
-   [ ] SOLID
-   [ ] REST
-   [ ] status codes
-   [ ] errores uniformes
-   [ ] correlation ID
-   [ ] keyset pagination

## Frontend

-   [ ] conversación
-   [ ] copiloto
-   [ ] perfil
-   [ ] pending
-   [ ] sent
-   [ ] failed
-   [ ] lazy history
-   [ ] scroll preservado
-   [ ] loading
-   [ ] empty
-   [ ] error
-   [ ] responsive
-   [ ] ES
-   [ ] EN

## IA

-   [ ] embeddings
-   [ ] vector search
-   [ ] RAG
-   [ ] permisos
-   [ ] citas
-   [ ] rechazo por permisos
-   [ ] rechazo por falta de contexto
-   [ ] proveedor intercambiable
-   [ ] prompt versionado

## QA

-   [ ] test no miembro
-   [ ] test canal privado
-   [ ] test RAG seguro
-   [ ] PostgreSQL real

## Deploy

-   [ ] Docker Compose
-   [ ] migraciones
-   [ ] seed
-   [ ] .env.example
-   [ ] máquina limpia

## Entregables

-   [ ] DDL
-   [ ] DML
-   [ ] SQL queries
-   [ ] functions
-   [ ] procedures
-   [ ] triggers
-   [ ] views
-   [ ] RLS policies
-   [ ] MER
-   [ ] seed.json
-   [ ] Swagger/OpenAPI
-   [ ] README.md
-   [ ] ARCHITECTURE.md
-   [ ] DECISIONS.md
-   [ ] evidencia
-   [ ] repositorio

------------------------------------------------------------------------

# 36. ORDEN DE IMPLEMENTACIÓN PARA OPENCODE

Este es el orden que debe seguirse estrictamente:

``` text
1. Auditar repositorio
        ↓
2. Diseñar modelo de datos
        ↓
3. MER
        ↓
4. DDL PostgreSQL
        ↓
5. Constraints + índices
        ↓
6. Seed
        ↓
7. Functions
        ↓
8. Procedures
        ↓
9. Views
        ↓
10. Triggers
        ↓
11. RLS
        ↓
12. Tests directos de RLS
        ↓
13. FastAPI + Clean Architecture
        ↓
14. JWT + Refresh Token
        ↓
15. Propagar actor a PostgreSQL
        ↓
16. REST API
        ↓
17. Frontend HTML/CSS/JS
        ↓
18. Estados de mensajes
        ↓
19. Keyset + lazy history
        ↓
20. WebSocket
        ↓
21. i18n
        ↓
22. Responsive
        ↓
23. pgvector
        ↓
24. Embeddings
        ↓
25. RAG
        ↓
26. Citas
        ↓
27. Seguridad RAG
        ↓
28. Tests
        ↓
29. Docker
        ↓
30. Documentación
        ↓
31. Evidencia
        ↓
32. Revisión final
```

------------------------------------------------------------------------

# 37. REGLAS PARA NO PERDER TIEMPO

Si faltan horas:

## Nunca sacrificar

``` text
RLS
Autenticación
Modelo de datos
PostgreSQL
Seguridad
API
RAG seguro
Tests obligatorios
Docker
```

## Se puede simplificar

``` text
Diseño visual
Animaciones
Detalles UX
Funcionalidades extra
```

## No implementar

``` text
React
Tailwind
Microservicios
Kubernetes
Features no solicitadas
```

------------------------------------------------------------------------

# 38. PLAN DE 8 HORAS

## Hora 0 --- 0:30

Auditoría + arquitectura + MER inicial.

## Hora 0:30 --- 2:00

PostgreSQL:

-   DDL.
-   Constraints.
-   Índices.
-   Seed.

## Hora 2:00 --- 3:00

PostgreSQL avanzado:

-   Functions.
-   Procedures.
-   Views.
-   Triggers.
-   RLS.

## Hora 3:00 --- 4:15

FastAPI:

-   Clean Architecture.
-   Auth.
-   JWT.
-   Refresh.
-   REST.

## Hora 4:15 --- 5:15

Frontend:

-   Login.
-   Layout.
-   Chat.
-   Estados.
-   Historial.
-   Búsqueda.

## Hora 5:15 --- 6:00

WebSocket + i18n + responsive.

## Hora 6:00 --- 7:00

RAG:

-   embeddings.
-   vector search.
-   permisos.
-   LLM.
-   citas.

## Hora 7:00 --- 7:30

Tests de seguridad.

## Hora 7:30 --- 8:00

Docker + README + Swagger + evidencia + revisión.

------------------------------------------------------------------------

# 39. CHECKPOINTS OBLIGATORIOS PARA OPENCODE

Después de cada bloque, detenerse y comprobar.

## Checkpoint 1

``` text
¿El modelo está correcto?
```

## Checkpoint 2

``` text
¿PostgreSQL arranca desde cero?
```

## Checkpoint 3

``` text
¿RLS bloquea usuarios no autorizados?
```

## Checkpoint 4

``` text
¿JWT llega correctamente a PostgreSQL?
```

## Checkpoint 5

``` text
¿API funciona?
```

## Checkpoint 6

``` text
¿Frontend funciona?
```

## Checkpoint 7

``` text
¿Mensajería es realmente tiempo real?
```

## Checkpoint 8

``` text
¿RAG respeta permisos?
```

## Checkpoint 9

``` text
¿Tests pasan?
```

## Checkpoint 10

``` text
¿docker compose up funciona desde cero?
```

------------------------------------------------------------------------

# 40. PROMPT INICIAL PARA OPENCODE

Utilizar este texto como instrucción inicial:

> Analiza primero el repositorio actual y la documentación de la prueba
> técnica.
>
> No empieces programando FastAPI ni frontend.
>
> La primera fase obligatoria es diseñar e implementar la base de datos
> PostgreSQL 15+ porque los requisitos críticos de la prueba incluyen
> modelo 3FN, constraints, índices, funciones, procedimientos, views,
> triggers y RLS.
>
> Antes de modificar archivos:
>
> 1.  Audita el repositorio.
> 2.  Identifica qué existe y qué falta.
> 3.  Crea un plan.
> 4.  Diseña las entidades y relaciones.
> 5.  Diseña el modelo 3FN.
> 6.  Propón el esquema PostgreSQL.
>
> Después de tener el modelo aprobado internamente, implementa
> PostgreSQL desde cero.
>
> Reglas obligatorias:
>
> -   PostgreSQL 15+.
> -   Base de datos con el nombre solicitado.
> -   Tablas y columnas en inglés.
> -   Tablas con prefijo rw\_.
> -   PK/FK/UNIQUE/NOT NULL/CHECK.
> -   ON DELETE explícito.
> -   timestamptz para fechas.
> -   Índices necesarios.
> -   Índice único parcial.
> -   Funciones transaccionales.
> -   Procedimientos.
> -   Views.
> -   Triggers.
> -   RLS.
> -   Rol de aplicación sin BYPASSRLS.
> -   app.current_user_id.
> -   No confiar en user_id enviado por frontend.
> -   No SQL por concatenación.
> -   No borrado físico de mensajes.
> -   Keyset pagination.
>
> No avances al backend hasta que PostgreSQL pueda levantarse desde cero
> y las pruebas básicas de RLS funcionen.
>
> Después implementa FastAPI con Clean Architecture, autenticación JWT +
> refresh token, REST API y propagación del actor a PostgreSQL.
>
> Después implementa frontend con HTML/CSS/JavaScript Vanilla. No
> utilizar React ni Tailwind.
>
> Después implementa WebSocket para mensajería en tiempo real.
>
> Finalmente implementa pgvector, embeddings y RAG seguro.
>
> En cada fase:
>
> -   implementa.
> -   ejecuta pruebas.
> -   revisa errores.
> -   corrige.
> -   documenta.
> -   verifica el checkpoint.
>
> No agregues funcionalidades innecesarias.
>
> Prioriza siempre el cumplimiento de los requisitos de la prueba sobre
> mejoras visuales.

------------------------------------------------------------------------

# 41. RESULTADO ESPERADO

Al finalizar, el repositorio debe permitir:

``` text
docker compose up
```

y levantar:

``` text
Frontend
   ↓
FastAPI
   ↓
PostgreSQL
   ↓
RLS
   ↓
RAG / pgvector
```

con:

-   autenticación.
-   mensajería.
-   seguridad.
-   búsqueda.
-   tiempo real.
-   copiloto.
-   citas.
-   tests.
-   documentación.
