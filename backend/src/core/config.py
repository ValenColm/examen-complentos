from pydantic_settings import BaseSettings, SettingsConfigDict

class Settings(BaseSettings):
    PROJECT_NAME: str = "Riwi Messaging API"
    VERSION: str = "1.0.0"
    
    # DB (usando asyncpg por defecto)
    PGHOST: str = "127.0.0.1"
    PGPORT: int = 5433
    PGDATABASE: str = "bd_valentina_bolivar_thompson"
    PGUSER: str = "rw_app_role"
    PGPASSWORD: str = "rw_test_pass"
    
    JWT_SECRET: str = "super_secret_jwt_key_here"
    JWT_ALGORITHM: str = "HS256"
    ACCESS_TOKEN_EXPIRE_MINUTES: int = 1440 # 24 horas por simplicidad del MVP
    REFRESH_TOKEN_EXPIRE_DAYS: int = 7
    
    model_config = SettingsConfigDict(env_file=".env", env_file_encoding="utf-8", extra="ignore")

settings = Settings()
