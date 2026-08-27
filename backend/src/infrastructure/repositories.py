import asyncpg
from typing import List, Dict, Any, Optional
from datetime import datetime

class ChannelRepository:
    def __init__(self, db: asyncpg.Connection):
        self.db = db
        
    async def get_all_channels(self) -> List[Dict[str, Any]]:
        records = await self.db.fetch(
            "SELECT rw_id as id, rw_name as name, rw_is_private as is_private, rw_created_at as created_at, rw_updated_at as updated_at FROM rw_channels ORDER BY rw_name ASC"
        )
        return [dict(r) for r in records]

class MessageRepository:
    def __init__(self, db: asyncpg.Connection):
        self.db = db

    async def get_channel_messages(self, channel_id: str, limit: int, cursor_created_at: Optional[datetime], cursor_id: Optional[str]) -> List[Dict[str, Any]]:
        records = await self.db.fetch(
            "SELECT * FROM rw_get_channel_messages($1, $2, $3, $4)",
            channel_id, limit, cursor_created_at, cursor_id
        )
        res = []
        for rec in records:
            r = dict(rec)
            res.append({
                "id": r["rw_id"],
                "channel_id": r["rw_channel_id"],
                "sender_id": r["rw_sender_id"],
                "sender_name": r.get("rw_sender_name"),
                "content": r["rw_content"],
                "status": r["rw_status"],
                "is_deleted": r["rw_is_deleted"],
                "edited_at": r["rw_edited_at"],
                "created_at": r["rw_created_at"],
                "updated_at": r["rw_updated_at"]
            })
        return res
        
    async def create_message(self, channel_id: str, content: str) -> Dict[str, Any]:
        r = await self.db.fetchrow(
            "SELECT * FROM rw_create_message($1, $2)",
            channel_id, content
        )
        if not r:
            raise Exception("No se pudo crear el mensaje")
        return {
            "id": r["rw_id"],
            "channel_id": r["rw_channel_id"],
            "sender_id": r["rw_sender_id"],
            "content": r["rw_content"],
            "status": r["rw_status"],
            "is_deleted": r["rw_is_deleted"],
            "edited_at": r["rw_edited_at"],
            "created_at": r["rw_created_at"],
            "updated_at": r["rw_updated_at"]
        }
