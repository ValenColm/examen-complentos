#!/usr/bin/env python3
"""
scripts/load_seed.py
Carga el seed.json en PostgreSQL respetando el orden de FK.
Genera embeddings reales con OpenAI para todos los mensajes del seed.
Ignora claves que comiencen con '_' (metadatos).
"""
import argparse
import json
import os
import sys
from pathlib import Path

import psycopg2
from openai import OpenAI


def get_connection(host, port, dbname, user, password):
    return psycopg2.connect(
        host=host, port=port, dbname=dbname, user=user, password=password
    )


def clean_val(v):
    if isinstance(v, str):
        if v.startswith("msg-"):
            return v[4:]
        elif v.startswith("cu-") or v.startswith("ch-") or v.startswith("cm-"):
            return v[3:]
    return v


def load_table(cur, table: str, rows: list[dict]):
    """Inserta filas en una tabla, ignorando claves con prefijo '_'."""
    if not rows:
        return

    clean_rows = [
        {k: clean_val(v) for k, v in row.items() if not k.startswith("_")}
        for row in rows
    ]

    columns = list(clean_rows[0].keys())
    values  = [[row.get(col) for col in columns] for row in clean_rows]

    col_str      = ", ".join(columns)
    placeholders = ", ".join(["%s"] * len(columns))
    sql = (
        f"INSERT INTO {table} ({col_str}) VALUES ({placeholders}) "
        f"ON CONFLICT DO NOTHING"
    )

    for row_vals in values:
        cur.execute(sql, row_vals)

    print(f"  [{table}] {len(values)} fila(s) insertada(s).")


def embed_messages(cur, openai_client: OpenAI, embedding_model: str):
    """
    Obtiene todos los mensajes que tienen embeddings pendientes (stale)
    y genera vectores reales con OpenAI, luego los persiste en la BD.
    """
    cur.execute("""
        SELECT e.rw_id, m.rw_content
        FROM rw_message_embeddings e
        JOIN rw_messages m ON m.rw_id = e.rw_message_id
        WHERE e.rw_is_stale = true;
    """)
    rows = cur.fetchall()

    if not rows:
        print("  [rw_message_embeddings] Sin mensajes pendientes.")
        return

    contents = [r[1] for r in rows]
    print(f"  [rw_message_embeddings] Generando {len(contents)} embedding(s) con OpenAI ({embedding_model})...")

    response = openai_client.embeddings.create(
        model=embedding_model,
        input=contents,
    )

    for (emb_id, _), emb_obj in zip(rows, response.data):
        vec_str = "[" + ",".join(str(v) for v in emb_obj.embedding) + "]"
        cur.execute(
            """
            UPDATE rw_message_embeddings
            SET rw_embedding = %s::vector,
                rw_model     = %s,
                rw_is_stale  = false,
                rw_updated_at = now()
            WHERE rw_id = %s
            """,
            (vec_str, embedding_model, emb_id),
        )

    print(f"  [rw_message_embeddings] {len(rows)} vector(es) actualizado(s).")


def main():
    parser = argparse.ArgumentParser(description="Carga seed.json en PostgreSQL")
    parser.add_argument("--host",            default="localhost")
    parser.add_argument("--port",            type=int, default=5432)
    parser.add_argument("--dbname",          default="bd_valentina_bolivar_thompson")
    parser.add_argument("--user",            default="postgres")
    parser.add_argument("--password",        default="postgres")
    parser.add_argument("--seed",            default="database/seed.json")
    parser.add_argument("--embedding-model", default=os.getenv("AI_EMBEDDING_MODEL", "text-embedding-3-small"))
    args = parser.parse_args()

    # Require real OpenAI key
    openai_api_key = os.getenv("OPENAI_API_KEY")
    if not openai_api_key:
        print("ERROR: OPENAI_API_KEY no está definida en el entorno.", file=sys.stderr)
        sys.exit(1)

    openai_client = OpenAI(api_key=openai_api_key)

    seed_path = Path(args.seed)
    if not seed_path.exists():
        print(f"ERROR: No se encontró {seed_path}", file=sys.stderr)
        sys.exit(1)

    with open(seed_path, encoding="utf-8") as f:
        seed = json.load(f)

    # Orden de inserción respetando FK
    tables_order = [
        "rw_users",
        "rw_channels",
        "rw_channel_members",
        "rw_messages",
        "rw_refresh_tokens",
        "rw_copilot_usage",
    ]

    conn = get_connection(args.host, args.port, args.dbname, args.user, args.password)
    conn.autocommit = False

    try:
        cur = conn.cursor()
        print("\nCargando seed...")

        # El índice ivfflat requiere ≥ (lists × 100) filas para funcionar.
        # Con el seed pequeño (9 mensajes) devuelve 0 resultados.
        # Lo eliminamos para que pgvector use búsqueda secuencial exacta.
        cur.execute("DROP INDEX IF EXISTS idx_embeddings_vector;")

        for table in tables_order:
            if table in seed and not table.startswith("_"):
                load_table(cur, table, seed[table])

        # Comprometer las filas para que el trigger haya creado los
        # registros en rw_message_embeddings (stale=true) antes de embeddings.
        conn.commit()

        # Ahora generar embeddings reales con OpenAI
        embed_messages(cur, openai_client, args.embedding_model)
        conn.commit()

        print("\n✅ Seed cargado exitosamente.\n")
    except Exception as e:
        conn.rollback()
        print(f"\n❌ Error cargando seed: {e}", file=sys.stderr)
        sys.exit(1)
    finally:
        conn.close()


if __name__ == "__main__":
    main()
