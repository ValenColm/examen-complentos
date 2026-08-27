# Modelo de Datos — Plataforma de Mensajería Segura

## 1. Entidades Identificadas

Basado en los requerimientos del assessment, se identifican las siguientes entidades:

| # | Entidad                | Tabla PostgreSQL          | Propósito                                                    |
|---|------------------------|---------------------------|--------------------------------------------------------------|
| 1 | Usuario                | `rw_users`                | Representa a cada persona registrada en la plataforma.       |
| 2 | Canal                  | `rw_channels`             | Espacio de conversación (público o privado).                 |
| 3 | Miembro de Canal       | `rw_channel_members`      | Relación N:M entre usuarios y canales. Define quién pertenece a qué canal. |
| 4 | Mensaje                | `rw_messages`             | Cada mensaje enviado dentro de un canal.                     |
| 5 | Token de Refresco      | `rw_refresh_tokens`       | Almacena refresh tokens para la autenticación JWT con rotación. |
| 6 | Embedding de Mensaje   | `rw_message_embeddings`   | Vector (pgvector) asociado a cada mensaje para búsqueda semántica del copiloto RAG. |
| 7 | Uso del Copiloto       | `rw_copilot_usage`        | Registra cada consulta hecha al copiloto para calcular consumo acumulado por usuario. |

**Decisión:** Se agregó `rw_copilot_usage` porque el requerimiento 11 del PDF exige una "Consulta 4: consumo acumulado del copiloto por usuario". Necesitamos una tabla donde registrar cada uso.

---

## 2. Diagrama de Relaciones (MER Textual)

```text
                         ┌─────────────────────┐
                         │     rw_users         │
                         │─────────────────────│
                         │ PK  rw_id (UUID)     │
                         │     rw_email          │
                         │     rw_username       │
                         │     rw_password_hash  │
                         │     rw_full_name      │
                         │     rw_role           │
                         │     rw_is_active      │
                         │     rw_created_at     │
                         │     rw_updated_at     │
                         └──────────┬────────────┘
                                    │
              ┌─────────────────────┼──────────────────────────┐
              │ 1:N                 │ 1:N                      │ 1:N
              ▼                     ▼                          ▼
┌──────────────────────┐ ┌───────────────────────┐  ┌──────────────────────┐
│  rw_refresh_tokens   │ │  rw_channel_members   │  │   rw_copilot_usage   │
│──────────────────────│ │───────────────────────│  │──────────────────────│
│ PK rw_id (UUID)      │ │ PK rw_id (UUID)       │  │ PK rw_id (UUID)      │
│ FK rw_user_id        │ │ FK rw_user_id ────────┼──│ FK rw_user_id        │
│    rw_token_hash     │ │ FK rw_channel_id ─────┼─┐│    rw_query          │
│    rw_expires_at     │ │    rw_role            │ ││    rw_response       │
│    rw_is_revoked     │ │    rw_joined_at       │ ││    rw_tokens_used    │
│    rw_created_at     │ └───────────────────────┘ ││    rw_created_at     │
└──────────────────────┘                           │└──────────────────────┘
                                                   │
                                    ┌──────────────┘
                                    ▼
                         ┌─────────────────────────┐
                         │      rw_channels         │
                         │─────────────────────────│
                         │ PK  rw_id (UUID)         │
                         │     rw_name              │
                         │     rw_description       │
                         │     rw_is_private        │
                         │     rw_created_by (FK)   │
                         │     rw_created_at        │
                         │     rw_updated_at        │
                         └──────────┬───────────────┘
                                    │ 1:N
                                    ▼
                         ┌─────────────────────────┐
                         │      rw_messages         │
                         │─────────────────────────│
                         │ PK  rw_id (UUID)         │
                         │ FK  rw_channel_id        │
                         │ FK  rw_sender_id         │
                         │     rw_content           │
                         │     rw_status            │
                         │     rw_is_deleted        │
                         │     rw_edited_at         │
                         │     rw_created_at        │
                         │     rw_updated_at        │
                         └──────────┬───────────────┘
                                    │ 1:1
                                    ▼
                         ┌─────────────────────────────┐
                         │   rw_message_embeddings      │
                         │─────────────────────────────│
                         │ PK  rw_id (UUID)             │
                         │ FK  rw_message_id (UNIQUE)   │
                         │     rw_embedding (vector)    │
                         │     rw_model                 │
                         │     rw_is_stale              │
                         │     rw_created_at            │
                         │     rw_updated_at            │
                         └──────────────────────────────┘
```

---

## 3. Cardinalidades

| Relación                           | Cardinalidad | Descripción                                              |
|------------------------------------|:------------:|----------------------------------------------------------|
| `rw_users` → `rw_channel_members`  | 1 : N        | Un usuario puede ser miembro de muchos canales.           |
| `rw_channels` → `rw_channel_members`| 1 : N       | Un canal puede tener muchos miembros.                     |
| `rw_users` ↔ `rw_channels`         | N : M        | Relación muchos a muchos a través de `rw_channel_members`.|
| `rw_channels` → `rw_messages`      | 1 : N        | Un canal contiene muchos mensajes.                        |
| `rw_users` → `rw_messages`         | 1 : N        | Un usuario puede enviar muchos mensajes.                  |
| `rw_messages` → `rw_message_embeddings` | 1 : 1   | Cada mensaje tiene a lo sumo un embedding asociado.       |
| `rw_users` → `rw_refresh_tokens`   | 1 : N        | Un usuario puede tener múltiples refresh tokens activos.  |
| `rw_users` → `rw_copilot_usage`    | 1 : N        | Un usuario puede hacer múltiples consultas al copiloto.   |
| `rw_users` → `rw_channels` (created_by) | 1 : N   | Un usuario puede crear múltiples canales.                 |

---

## 4. Atributos Detallados y Constraints

### 4.1 `rw_users`
| Columna            | Tipo             | Constraints                          | Notas                                    |
|--------------------|------------------|--------------------------------------|------------------------------------------|
| `rw_id`            | UUID             | PK, DEFAULT gen_random_uuid()        | Identificador único.                     |
| `rw_email`         | VARCHAR(255)     | UNIQUE, NOT NULL                     | Correo electrónico del usuario.          |
| `rw_username`      | VARCHAR(100)     | UNIQUE, NOT NULL                     | Nombre de usuario visible.               |
| `rw_password_hash` | VARCHAR(255)     | NOT NULL                             | Hash bcrypt/argon2, NUNCA texto plano.   |
| `rw_full_name`     | VARCHAR(200)     | NOT NULL                             | Nombre completo para el copiloto.        |
| `rw_role`          | VARCHAR(50)      | NOT NULL, CHECK (IN 'admin','member')| Cargo/rol del usuario.                   |
| `rw_is_active`     | BOOLEAN          | NOT NULL, DEFAULT true               | Para desactivación lógica.               |
| `rw_created_at`    | TIMESTAMPTZ      | NOT NULL, DEFAULT now()              | Fecha de creación en UTC.                |
| `rw_updated_at`    | TIMESTAMPTZ      | NOT NULL, DEFAULT now()              | Última actualización en UTC.             |

### 4.2 `rw_channels`
| Columna            | Tipo             | Constraints                          | Notas                                    |
|--------------------|------------------|--------------------------------------|------------------------------------------|
| `rw_id`            | UUID             | PK, DEFAULT gen_random_uuid()        | Identificador único.                     |
| `rw_name`          | VARCHAR(200)     | NOT NULL                             | Nombre del canal.                        |
| `rw_description`   | TEXT             |                                      | Descripción opcional.                    |
| `rw_is_private`    | BOOLEAN          | NOT NULL, DEFAULT false              | true = solo miembros explícitos.         |
| `rw_created_by`    | UUID             | FK → rw_users(rw_id), ON DELETE SET NULL | Creador del canal.                   |
| `rw_created_at`    | TIMESTAMPTZ      | NOT NULL, DEFAULT now()              | Fecha de creación en UTC.                |
| `rw_updated_at`    | TIMESTAMPTZ      | NOT NULL, DEFAULT now()              | Última actualización en UTC.             |

### 4.3 `rw_channel_members`
| Columna            | Tipo             | Constraints                          | Notas                                    |
|--------------------|------------------|--------------------------------------|------------------------------------------|
| `rw_id`            | UUID             | PK, DEFAULT gen_random_uuid()        | Identificador único.                     |
| `rw_user_id`       | UUID             | FK → rw_users(rw_id), ON DELETE CASCADE, NOT NULL | Si se borra el usuario, se borra la membresía. |
| `rw_channel_id`    | UUID             | FK → rw_channels(rw_id), ON DELETE CASCADE, NOT NULL | Si se borra el canal, se borran las membresías. |
| `rw_role`          | VARCHAR(50)      | NOT NULL, DEFAULT 'member', CHECK (IN 'admin','member') | Rol dentro del canal.    |
| `rw_joined_at`     | TIMESTAMPTZ      | NOT NULL, DEFAULT now()              | Fecha de ingreso.                        |
| **UNIQUE**         |                  | `(rw_user_id, rw_channel_id)`        | Un usuario no puede ser miembro duplicado. |

### 4.4 `rw_messages`
| Columna            | Tipo             | Constraints                          | Notas                                    |
|--------------------|------------------|--------------------------------------|------------------------------------------|
| `rw_id`            | UUID             | PK, DEFAULT gen_random_uuid()        | Identificador único.                     |
| `rw_channel_id`    | UUID             | FK → rw_channels(rw_id), ON DELETE RESTRICT, NOT NULL | No se puede borrar un canal con mensajes. |
| `rw_sender_id`     | UUID             | FK → rw_users(rw_id), ON DELETE SET NULL | Si se borra el usuario, el mensaje queda huérfano pero preservado. |
| `rw_content`       | TEXT             | NOT NULL, CHECK (length > 0)         | Contenido del mensaje.                   |
| `rw_status`        | VARCHAR(20)      | NOT NULL, DEFAULT 'pending', CHECK (IN 'pending','sent','failed') | Estado del mensaje. |
| `rw_is_deleted`    | BOOLEAN          | NOT NULL, DEFAULT false              | Eliminación lógica.                      |
| `rw_edited_at`     | TIMESTAMPTZ      |                                      | NULL si nunca fue editado.               |
| `rw_created_at`    | TIMESTAMPTZ      | NOT NULL, DEFAULT now()              | Fecha de envío en UTC.                   |
| `rw_updated_at`    | TIMESTAMPTZ      | NOT NULL, DEFAULT now()              | Última actualización en UTC.             |

### 4.5 `rw_message_embeddings`
| Columna            | Tipo             | Constraints                          | Notas                                    |
|--------------------|------------------|--------------------------------------|------------------------------------------|
| `rw_id`            | UUID             | PK, DEFAULT gen_random_uuid()        | Identificador único.                     |
| `rw_message_id`    | UUID             | FK → rw_messages(rw_id), ON DELETE CASCADE, UNIQUE, NOT NULL | 1:1 con mensaje. Si se borra el mensaje, se borra el embedding. |
| `rw_embedding`     | vector(1536)     | NOT NULL                             | Vector generado por el motor de embeddings. |
| `rw_model`         | VARCHAR(100)     | NOT NULL                             | Nombre del modelo usado (e.g., text-embedding-3-small). |
| `rw_is_stale`      | BOOLEAN          | NOT NULL, DEFAULT false              | true cuando el mensaje fue editado y el embedding aún no fue regenerado. |
| `rw_created_at`    | TIMESTAMPTZ      | NOT NULL, DEFAULT now()              | Fecha de creación del embedding.         |
| `rw_updated_at`    | TIMESTAMPTZ      | NOT NULL, DEFAULT now()              | Última actualización del embedding.      |

### 4.6 `rw_refresh_tokens`
| Columna            | Tipo             | Constraints                          | Notas                                    |
|--------------------|------------------|--------------------------------------|------------------------------------------|
| `rw_id`            | UUID             | PK, DEFAULT gen_random_uuid()        | Identificador único.                     |
| `rw_user_id`       | UUID             | FK → rw_users(rw_id), ON DELETE CASCADE, NOT NULL | Si se borra el usuario, se borran sus tokens. |
| `rw_token_hash`    | VARCHAR(255)     | UNIQUE, NOT NULL                     | Hash del refresh token (nunca el token crudo). |
| `rw_expires_at`    | TIMESTAMPTZ      | NOT NULL                             | Fecha de expiración en UTC.              |
| `rw_is_revoked`    | BOOLEAN          | NOT NULL, DEFAULT false              | true si fue revocado por rotación.       |
| `rw_created_at`    | TIMESTAMPTZ      | NOT NULL, DEFAULT now()              | Fecha de creación en UTC.                |

### 4.7 `rw_copilot_usage`
| Columna            | Tipo             | Constraints                          | Notas                                    |
|--------------------|------------------|--------------------------------------|------------------------------------------|
| `rw_id`            | UUID             | PK, DEFAULT gen_random_uuid()        | Identificador único.                     |
| `rw_user_id`       | UUID             | FK → rw_users(rw_id), ON DELETE CASCADE, NOT NULL | Usuario que hizo la consulta. |
| `rw_query`         | TEXT             | NOT NULL                             | Pregunta realizada al copiloto.          |
| `rw_response`      | TEXT             |                                      | Respuesta del copiloto (puede ser NULL si falló). |
| `rw_tokens_used`   | INTEGER          | NOT NULL, DEFAULT 0, CHECK (>= 0)   | Tokens consumidos en esta consulta.      |
| `rw_created_at`    | TIMESTAMPTZ      | NOT NULL, DEFAULT now()              | Fecha de la consulta.                    |

---

## 5. Justificación de ON DELETE

| FK                                      | Comportamiento    | Justificación                                                                  |
|-----------------------------------------|-------------------|--------------------------------------------------------------------------------|
| `rw_channel_members.rw_user_id`         | CASCADE           | Si un usuario se elimina, sus membresías desaparecen con él.                   |
| `rw_channel_members.rw_channel_id`      | CASCADE           | Si un canal se elimina, todas las membresías de ese canal desaparecen.         |
| `rw_messages.rw_channel_id`             | RESTRICT          | No se permite borrar un canal si tiene mensajes. Protege integridad del historial. |
| `rw_messages.rw_sender_id`              | SET NULL          | Los mensajes se preservan para el historial aunque el usuario sea borrado.     |
| `rw_message_embeddings.rw_message_id`   | CASCADE           | El embedding no tiene sentido sin su mensaje fuente.                           |
| `rw_refresh_tokens.rw_user_id`          | CASCADE           | Al borrar un usuario, sus sesiones deben invalidarse.                          |
| `rw_copilot_usage.rw_user_id`           | CASCADE           | Al borrar un usuario, su historial de uso del copiloto se borra.               |
| `rw_channels.rw_created_by`             | SET NULL          | El canal persiste aunque el creador sea eliminado.                             |

---

## 6. Índice Único Parcial (Requerido por la Prueba)

Se implementará un **índice único parcial** sobre `rw_channel_members` para garantizar que un usuario activo no pueda tener membresía duplicada en el mismo canal:

```sql
CREATE UNIQUE INDEX idx_unique_active_membership
ON rw_channel_members (rw_user_id, rw_channel_id);
```

Adicionalmente, si en el futuro se agrega una columna `rw_is_active` a la membresía, el índice sería:
```sql
CREATE UNIQUE INDEX idx_unique_active_membership
ON rw_channel_members (rw_user_id, rw_channel_id)
WHERE rw_is_active = true;
```

**Nota:** Se usará el índice parcial sobre `rw_refresh_tokens` para garantizar que solo exista un token no revocado por usuario:
```sql
CREATE UNIQUE INDEX idx_unique_active_refresh_token
ON rw_refresh_tokens (rw_user_id)
WHERE rw_is_revoked = false;
```

---

## 7. Justificación del Tipo de Clave Elegido

Se eligió **UUID v4** (`gen_random_uuid()`) como clave primaria para todas las tablas. Las razones son:

| Criterio                    | UUID                                              | SERIAL / BIGSERIAL                              |
|-----------------------------|---------------------------------------------------|--------------------------------------------------|
| **Seguridad**               | No predecible. Un atacante no puede adivinar IDs. | Secuencial y predecible (1, 2, 3...).            |
| **Generación distribuida**  | Se puede generar en el cliente o en el servidor sin colisiones. | Requiere consultar la secuencia de la BD.   |
| **Exposición en URLs/API**  | Seguro para exponer en endpoints REST.             | Expone información del volumen de datos.         |
| **Merge de datos**          | Sin conflictos al importar datos entre entornos.   | Requiere remapeo de IDs.                         |
| **Rendimiento en índices**  | Ligeramente más lento que BIGINT (16 bytes vs 8).  | Más rápido por ser más pequeño.                  |

**Decisión:** La seguridad y la no-predecibilidad son prioritarios en una plataforma de mensajería. El costo marginal en rendimiento del UUID es aceptable para nuestro volumen de datos. Además, PostgreSQL optimiza bien los UUID con índices B-tree nativos.

---

## 8. Normalización

### Primera Forma Normal (1FN)
✅ **Cumple.** Todas las columnas contienen valores atómicos (no hay listas, arrays ni JSON anidado en columnas regulares). Cada fila se identifica de forma única por su PK (UUID).

### Segunda Forma Normal (2FN)
✅ **Cumple.** Todos los atributos no-clave dependen completamente de la clave primaria. No hay dependencias parciales porque todas las PKs son simples (un solo UUID). La tabla `rw_channel_members` no tiene atributos que dependan solo de `rw_user_id` o solo de `rw_channel_id`.

### Tercera Forma Normal (3FN)
✅ **Cumple.** No hay dependencias transitivas. Por ejemplo:
- En `rw_messages`, el `rw_content` depende del mensaje, no transitivamente del canal.
- En `rw_users`, el `rw_full_name` depende del usuario, no de otro atributo no-clave.
- No se almacenan datos derivados (como conteos de mensajes) en las tablas base.

---

## 9. Reglas de Negocio

1. **Membresía obligatoria:** Un usuario solo puede acceder (leer/escribir) a canales donde tenga una membresía activa en `rw_channel_members`.
2. **Mensajes visibles solo para miembros:** Un usuario solo puede consultar mensajes de canales donde es miembro (aplicado por RLS).
3. **Sin borrado físico de mensajes:** Los mensajes se eliminan lógicamente cambiando `rw_is_deleted = true`. La columna `rw_content` se preserva.
4. **Estados de mensaje:** Todo mensaje pasa por el ciclo `pending → sent` o `pending → failed`. Los estados se validan mediante CHECK constraints.
5. **Copiloto restringido:** El copiloto RAG solo puede recuperar mensajes de canales donde el usuario autenticado es miembro. Nunca accede a mensajes globales.
6. **Autenticación desde JWT:** El `user_id` siempre se extrae del token JWT y se propaga a PostgreSQL como `app.current_user_id`. Nunca se acepta del body de la petición.
7. **Refresh token con rotación:** Al refrescar, el token anterior se marca como revocado (`rw_is_revoked = true`) y se emite uno nuevo.
8. **Contraseñas siempre hasheadas:** Almacenadas como hash seguro (bcrypt o argon2). Texto plano invalida la prueba.
