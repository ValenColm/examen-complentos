# Arquitectura General del Sistema

Este documento describe la arquitectura global del proyecto basada en los requerimientos del `PLAN_PRUEBA.md`.

## 1. Visión General (System Context)
El sistema es una plataforma interna de mensajería que cuenta con un Copiloto de IA, asegurando estrictamente el acceso a la información mediante Row Level Security (RLS).

A continuación se presenta el flujo de interacción principal:

```text
[ USUARIO ]
    │
    ├── (Navega e interactúa)
    │
    ▼
[ FRONTEND (Vanilla JS) ] 
    │   ├── UI y Eventos del DOM
    │   ├── Cliente REST (fetch + JWT)
    │   └── Cliente WebSocket (mensajería en tiempo real)
    │
    ├── (Peticiones HTTP REST + Conexión WebSocket)
    │
    ▼
[ BACKEND (FastAPI / Python) ]
    │   ├── Autenticación (Valida JWT y extrae User ID)
    │   ├── API REST (Rutas y Controladores)
    │   ├── Servidor WebSocket (Broadcast de mensajes en tiempo real)
    │   └── IA Copiloto (Motor RAG)
    │
    ├── (Ejecuta consultas SQL inyectando el User ID actual)
    │
    ▼
[ BASE DE DATOS (PostgreSQL 15+) ]
    ├── RLS (Row Level Security): Bloquea o permite el acceso a filas según el User ID.
    ├── Tablas Relacionales: Usuarios, Canales, Miembros, Mensajes.
    ├── Funciones y Procedimientos: Lógica transaccional segura.
    └── pgvector: Almacena embeddings de mensajes filtrados por RLS.
```

---

## 2. Arquitectura de la Base de Datos (PostgreSQL + pgvector)
La base de datos es el núcleo de seguridad y de negocio del proyecto.

**Esquema Lógico de Seguridad:**
```text
(Petición del Backend) ---> [ SET LOCAL app.current_user_id = 'XYZ' ]
                                            │
                                            ▼
                               [ POLÍTICAS RLS (PostgreSQL) ]
                                            │
               ┌────────────────────────────┼────────────────────────────┐
               ▼                            ▼                            ▼
        [ rw_channels ]              [ rw_messages ]              [ pgvector ]
  (Filtra canales permitidos)  (Filtra mensajes permitidos)  (Busca embeddings seguros)
```

**Características Clave:**
- **Seguridad en la Base de Datos:** La seguridad no depende del código del backend; si el backend tiene un error, PostgreSQL no entregará los datos prohibidos.
- **pgvector y Triggers:** Cuando un mensaje es insertado o actualizado, un trigger actualiza automáticamente su vector.
- **Eliminación Lógica:** Los registros sensibles no se borran físicamente (`DELETE`); cambian de estado.

---

## 3. Arquitectura del Backend (FastAPI + Clean Architecture)
Se utiliza un enfoque de diseño guiado por el dominio (DDD) y arquitectura limpia para que las reglas de negocio no dependan de FastAPI ni de la base de datos directamente.

**Estructura de Capas:**
```text
+-------------------+      Recibe peticiones HTTP/WS
|    Interfaces     | ---> (Routers, Controladores FastAPI, WebSockets)
+-------------------+
          │
          ▼
+-------------------+      Orquesta la lógica
|    Application    | ---> (Casos de Uso: EnviarMensaje, LoginUser)
+-------------------+
          │
          ▼
+-------------------+      Reglas puras, sin dependencias
|      Domain       | ---> (Entidades, Interfaces de Repositorios)
+-------------------+
          ▲
          │
+-------------------+      Detalles técnicos (Base de datos, LLM)
|  Infrastructure   | ---> (SQLAlchemy/Asyncpg, JWT Provider, OpenAI/LLM)
+-------------------+
```

---

## 4. Arquitectura del Frontend (Vanilla JS)
Dado que el proyecto exige Vanilla JS (sin React o Angular), se utilizará un patrón modular clásico para evitar código espagueti.

**Organización Modular:**
```text
[ index.html ] (Punto de entrada, carga scripts y hojas de estilo)
    │
    ├── [ css/main.css ] (Variables CSS, Diseño sin frameworks)
    │
    └── [ js/ ]
         ├── config.js   (Variables globales, URLs del backend)
         ├── api.js      (Interceptors, fetch al Backend, envío de JWT)
         ├── ws.js       (Conexión WebSocket, reconexión automática)
         ├── ui.js       (Manejo del DOM: renderizar mensajes, canales)
         └── app.js      (Orquestador que une UI, API y WS)
```

---

## 5. Infraestructura (Docker Compose)
Para asegurar que todo levante de forma reproducible, se utilizarán contenedores.

```text
[ Docker Network ]
        │
        ├── Contenedor 1: [ Backend API ] (Puerto 8000)
        │
        ├── Contenedor 2: [ Frontend Web ] (Puerto 80 o 3000)
        │
        └── Contenedor 3: [ PostgreSQL + pgvector ] (Puerto 5432)
                                 └── (Volumen Persistente de Datos)
```
