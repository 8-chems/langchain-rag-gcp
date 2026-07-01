"""
Vector store factory.

Why two backends?
- Cloud Run instances are stateless and ephemeral: anything written to local
  disk (Chroma's default) disappears on scale-down/restart and isn't shared
  across concurrent instances. Fine for local docker-compose dev, wrong for
  production.
- pgvector on Cloud SQL gives you a durable, shared, concurrent-safe store
  that scales with the rest of your GCP stack and needs no extra service.

Swap backends purely via the VECTOR_BACKEND env var - application code
(rag_chain.py, ingestion.py) never needs to know which one is active.
"""
from functools import lru_cache

from langchain_core.vectorstores import VectorStore
from langchain_google_vertexai import VertexAIEmbeddings

from app.config import get_settings


@lru_cache
def get_embeddings() -> VertexAIEmbeddings:
    settings = get_settings()
    return VertexAIEmbeddings(
        model_name=settings.vertex_embedding_model,
        project=settings.gcp_project_id,
        location=settings.gcp_region,
    )


@lru_cache
def get_vectorstore() -> VectorStore:
    settings = get_settings()
    embeddings = get_embeddings()

    if settings.vector_backend == "chroma":
        from langchain_community.vectorstores import Chroma

        return Chroma(
            collection_name=settings.chroma_collection_name,
            embedding_function=embeddings,
            persist_directory=settings.chroma_persist_dir,
        )

    if settings.vector_backend == "pgvector":
        from langchain_postgres import PGVector

        return PGVector(
            embeddings=embeddings,
            collection_name=settings.chroma_collection_name,
            connection=settings.pg_connection_string,
            use_jsonb=True,
        )

    raise ValueError(f"Unsupported VECTOR_BACKEND: {settings.vector_backend}")
