-- ============================================================
-- DDL — Plataforma de Mensajería Segura
-- Base de datos: bd_valentina_bolivar_thompson
-- PostgreSQL 15+ con extensión pgvector
-- Todas las tablas y columnas en inglés con prefijo rw_
-- Fechas en timestamptz (UTC)
-- ============================================================

-- 0. Extensiones requeridas
CREATE EXTENSION IF NOT EXISTS "pgcrypto";   -- Para gen_random_uuid()
CREATE EXTENSION IF NOT EXISTS "vector";     -- Para pgvector (embeddings)

-- ============================================================
-- 1. TABLA: rw_users
-- Usuarios de la plataforma.
-- ============================================================
CREATE TABLE rw_users (
    rw_id            UUID         PRIMARY KEY DEFAULT gen_random_uuid(),
    rw_email         VARCHAR(255) NOT NULL,
    rw_username      VARCHAR(100) NOT NULL,
    rw_password_hash VARCHAR(255) NOT NULL,
    rw_full_name     VARCHAR(200) NOT NULL,
    rw_role          VARCHAR(50)  NOT NULL DEFAULT 'member',
    rw_is_active     BOOLEAN      NOT NULL DEFAULT true,
    rw_created_at    TIMESTAMPTZ  NOT NULL DEFAULT now(),
    rw_updated_at    TIMESTAMPTZ  NOT NULL DEFAULT now(),

    -- Constraints
    CONSTRAINT uq_users_email    UNIQUE (rw_email),
    CONSTRAINT uq_users_username UNIQUE (rw_username),
    CONSTRAINT chk_users_role    CHECK  (rw_role IN ('admin', 'member')),
    CONSTRAINT chk_users_email   CHECK  (rw_email ~* '^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$')
);

-- Índice para búsqueda por email (login)
CREATE INDEX idx_users_email ON rw_users (rw_email);

-- ============================================================
-- 2. TABLA: rw_channels
-- Canales de conversación (públicos o privados).
-- ============================================================
CREATE TABLE rw_channels (
    rw_id          UUID         PRIMARY KEY DEFAULT gen_random_uuid(),
    rw_name        VARCHAR(200) NOT NULL,
    rw_description TEXT,
    rw_is_private  BOOLEAN      NOT NULL DEFAULT false,
    rw_created_by  UUID,
    rw_created_at  TIMESTAMPTZ  NOT NULL DEFAULT now(),
    rw_updated_at  TIMESTAMPTZ  NOT NULL DEFAULT now(),

    -- Foreign Keys
    CONSTRAINT fk_channels_created_by
        FOREIGN KEY (rw_created_by)
        REFERENCES rw_users (rw_id)
        ON DELETE SET NULL
        -- Justificación: El canal persiste aunque el creador sea eliminado.
);

-- Índice para listar canales por creador
CREATE INDEX idx_channels_created_by ON rw_channels (rw_created_by);

-- ============================================================
-- 3. TABLA: rw_channel_members
-- Membresías: relación N:M entre usuarios y canales.
-- ============================================================
CREATE TABLE rw_channel_members (
    rw_id         UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
    rw_user_id    UUID        NOT NULL,
    rw_channel_id UUID        NOT NULL,
    rw_role       VARCHAR(50) NOT NULL DEFAULT 'member',
    rw_joined_at  TIMESTAMPTZ NOT NULL DEFAULT now(),

    -- Foreign Keys
    CONSTRAINT fk_members_user
        FOREIGN KEY (rw_user_id)
        REFERENCES rw_users (rw_id)
        ON DELETE CASCADE,
        -- Justificación: Si se borra el usuario, sus membresías no tienen sentido.

    CONSTRAINT fk_members_channel
        FOREIGN KEY (rw_channel_id)
        REFERENCES rw_channels (rw_id)
        ON DELETE CASCADE,
        -- Justificación: Si se borra el canal, las membresías desaparecen.

    -- Constraints
    CONSTRAINT uq_members_user_channel UNIQUE (rw_user_id, rw_channel_id),
    CONSTRAINT chk_members_role        CHECK  (rw_role IN ('admin', 'member'))
);

-- Índice para consultar "¿a qué canales pertenece este usuario?"
CREATE INDEX idx_members_user_id    ON rw_channel_members (rw_user_id);
-- Índice para consultar "¿quiénes son miembros de este canal?"
CREATE INDEX idx_members_channel_id ON rw_channel_members (rw_channel_id);

-- ============================================================
-- 4. TABLA: rw_messages
-- Mensajes enviados dentro de los canales.
-- ============================================================
CREATE TABLE rw_messages (
    rw_id         UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
    rw_channel_id UUID        NOT NULL,
    rw_sender_id  UUID,
    rw_content    TEXT        NOT NULL,
    rw_status     VARCHAR(20) NOT NULL DEFAULT 'pending',
    rw_is_deleted BOOLEAN     NOT NULL DEFAULT false,
    rw_edited_at  TIMESTAMPTZ,
    rw_created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    rw_updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),

    -- Foreign Keys
    CONSTRAINT fk_messages_channel
        FOREIGN KEY (rw_channel_id)
        REFERENCES rw_channels (rw_id)
        ON DELETE RESTRICT,
        -- Justificación: No se puede borrar un canal que tiene mensajes.
        -- Protege la integridad del historial de conversaciones.

    CONSTRAINT fk_messages_sender
        FOREIGN KEY (rw_sender_id)
        REFERENCES rw_users (rw_id)
        ON DELETE SET NULL,
        -- Justificación: El mensaje se preserva para el historial
        -- aunque el autor sea eliminado.

    -- Constraints
    CONSTRAINT chk_messages_content CHECK (length(rw_content) > 0),
    CONSTRAINT chk_messages_status  CHECK (rw_status IN ('pending', 'sent', 'failed'))
);

-- Índice para historial de mensajes por canal con keyset pagination
-- Se ordena por (rw_created_at DESC, rw_id DESC) para paginación eficiente
CREATE INDEX idx_messages_channel_created
    ON rw_messages (rw_channel_id, rw_created_at DESC, rw_id DESC);

-- Índice para consultar mensajes por usuario
CREATE INDEX idx_messages_sender ON rw_messages (rw_sender_id);

-- Índice para búsqueda full-text de mensajes
CREATE INDEX idx_messages_content_search
    ON rw_messages USING gin (to_tsvector('spanish', rw_content));

-- ============================================================
-- 5. TABLA: rw_message_embeddings
-- Vectores (pgvector) para búsqueda semántica del copiloto RAG.
-- Relación 1:1 con rw_messages.
-- ============================================================
CREATE TABLE rw_message_embeddings (
    rw_id         UUID         PRIMARY KEY DEFAULT gen_random_uuid(),
    rw_message_id UUID         NOT NULL,
    rw_embedding  vector(1536) NOT NULL,
    rw_model      VARCHAR(100) NOT NULL,
    rw_is_stale   BOOLEAN      NOT NULL DEFAULT false,
    rw_created_at TIMESTAMPTZ  NOT NULL DEFAULT now(),
    rw_updated_at TIMESTAMPTZ  NOT NULL DEFAULT now(),

    -- Foreign Keys
    CONSTRAINT fk_embeddings_message
        FOREIGN KEY (rw_message_id)
        REFERENCES rw_messages (rw_id)
        ON DELETE CASCADE,
        -- Justificación: El embedding no tiene sentido sin su mensaje fuente.

    -- Constraints (1:1 relación)
    CONSTRAINT uq_embeddings_message UNIQUE (rw_message_id)
);

-- Índice para búsqueda vectorial removido por incompatibilidad con datos semilla pequeños
-- CREATE INDEX idx_embeddings_vector ON rw_message_embeddings USING ivfflat ...

-- ============================================================
-- 6. TABLA: rw_refresh_tokens
-- Tokens de refresco para autenticación JWT con rotación.
-- ============================================================
CREATE TABLE rw_refresh_tokens (
    rw_id         UUID         PRIMARY KEY DEFAULT gen_random_uuid(),
    rw_user_id    UUID         NOT NULL,
    rw_token_hash VARCHAR(255) NOT NULL,
    rw_expires_at TIMESTAMPTZ  NOT NULL,
    rw_is_revoked BOOLEAN      NOT NULL DEFAULT false,
    rw_created_at TIMESTAMPTZ  NOT NULL DEFAULT now(),

    -- Foreign Keys
    CONSTRAINT fk_refresh_tokens_user
        FOREIGN KEY (rw_user_id)
        REFERENCES rw_users (rw_id)
        ON DELETE CASCADE,
        -- Justificación: Al borrar un usuario, sus sesiones deben invalidarse.

    -- Constraints
    CONSTRAINT uq_refresh_tokens_hash UNIQUE (rw_token_hash)
);

-- ============================================================
-- ÍNDICE ÚNICO PARCIAL (Requerido por la prueba)
-- Garantiza que solo exista UN refresh token activo por usuario.
-- Los tokens revocados (rw_is_revoked = true) no afectan esta restricción.
-- ============================================================
CREATE UNIQUE INDEX idx_unique_active_refresh_token
    ON rw_refresh_tokens (rw_user_id)
    WHERE rw_is_revoked = false;

-- Índice para búsqueda por hash del token (durante refresh)
CREATE INDEX idx_refresh_tokens_hash ON rw_refresh_tokens (rw_token_hash);

-- ============================================================
-- 7. TABLA: rw_copilot_usage
-- Registro de consultas al copiloto IA para calcular consumo acumulado.
-- ============================================================
CREATE TABLE rw_copilot_usage (
    rw_id         UUID    PRIMARY KEY DEFAULT gen_random_uuid(),
    rw_user_id    UUID    NOT NULL,
    rw_query      TEXT    NOT NULL,
    rw_response   TEXT,
    rw_tokens_used INTEGER NOT NULL DEFAULT 0,
    rw_created_at TIMESTAMPTZ NOT NULL DEFAULT now(),

    -- Foreign Keys
    CONSTRAINT fk_copilot_usage_user
        FOREIGN KEY (rw_user_id)
        REFERENCES rw_users (rw_id)
        ON DELETE CASCADE,
        -- Justificación: Al borrar un usuario, su historial de uso del copiloto se borra.

    -- Constraints
    CONSTRAINT chk_copilot_tokens CHECK (rw_tokens_used >= 0)
);

-- Índice para consultar consumo acumulado por usuario
CREATE INDEX idx_copilot_usage_user ON rw_copilot_usage (rw_user_id);

-- ============================================================
-- FIN DEL DDL
-- ============================================================
