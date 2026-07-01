"""
Centralized configuration. All values come from environment variables
(.env locally, Cloud Run env vars / Secret Manager in production).
"""
from functools import lru_cache
from typing import Literal, Optional

from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", env_file_encoding="utf-8", extra="ignore")

    # --- App ---
    app_name: str = "langchain-rag-gcp"
    environment: Literal["local", "dev", "prod"] = "local"
    log_level: str = "INFO"

    # --- GCP / Vertex AI ---
    gcp_project_id: str = "your-gcp-project"
    gcp_region: str = "us-central1"
    vertex_llm_model: str = "gemini-1.5-flash-002"
    vertex_embedding_model: str = "text-embedding-005"

    # --- Vector backend ---
    # "chroma"   -> local on-disk store, great for dev / docker-compose
    # "pgvector" -> Cloud SQL Postgres + pgvector, the prod path on GCP
    vector_backend: Literal["chroma", "pgvector"] = "chroma"

    chroma_persist_dir: str = "/data/chroma"
    chroma_collection_name: str = "documents"

    # Postgres / Cloud SQL (used when vector_backend == "pgvector")
    pg_host: str = "localhost"
    pg_port: int = 5432
    pg_db: str = "ragdb"
    pg_user: str = "raguser"
    pg_password: str = "changeme"
    # When deployed on Cloud Run with a Cloud SQL connection, GCP mounts a
    # unix socket here instead of host:port. If set, this takes priority.
    pg_unix_socket_path: Optional[str] = None

    # --- Chunking ---
    chunk_size: int = 1000
    chunk_overlap: int = 150
    retrieval_top_k: int = 4

    @property
    def pg_connection_string(self) -> str:
        if self.pg_unix_socket_path:
            return (
                f"postgresql+psycopg://{self.pg_user}:{self.pg_password}@/"
                f"{self.pg_db}?host={self.pg_unix_socket_path}"
            )
        return (
            f"postgresql+psycopg://{self.pg_user}:{self.pg_password}"
            f"@{self.pg_host}:{self.pg_port}/{self.pg_db}"
        )


@lru_cache
def get_settings() -> Settings:
    return Settings()
