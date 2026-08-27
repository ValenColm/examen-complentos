from pydantic import BaseModel, ConfigDict, Field
from typing import Optional, List
from datetime import datetime
from uuid import UUID

# ==========================================
# DTOs Base y de Dominio (Entities)
# ==========================================

class UserBase(BaseModel):
    username: str
    email: str
    full_name: str
    role: str = "member"

class UserInDB(UserBase):
    id: UUID
    is_active: bool
    created_at: datetime
    updated_at: datetime
    
    model_config = ConfigDict(from_attributes=True)

class ChannelBase(BaseModel):
    name: str
    is_private: bool

class ChannelInDB(ChannelBase):
    id: UUID
    created_at: datetime
    updated_at: datetime
    
    model_config = ConfigDict(from_attributes=True)

class MessageBase(BaseModel):
    content: str

class MessageInDB(MessageBase):
    id: UUID
    channel_id: UUID
    sender_id: UUID
    sender_name: Optional[str] = None
    status: str
    is_deleted: bool
    edited_at: Optional[datetime]
    created_at: datetime
    updated_at: datetime
    
    model_config = ConfigDict(from_attributes=True)

# ==========================================
# Request / Response Schemas
# ==========================================

class ChannelResponse(ChannelInDB):
    pass

class PaginatedMessagesResponse(BaseModel):
    messages: List[MessageInDB]
    next_cursor_created_at: Optional[datetime]
    next_cursor_id: Optional[UUID]

class LoginRequest(BaseModel):
    email: str
    password: str

class TokenResponse(BaseModel):
    access_token: str
    refresh_token: str
    token_type: str = "bearer"
    user: UserInDB
