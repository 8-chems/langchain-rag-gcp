from typing import Optional

from pydantic import BaseModel, Field


class IngestTextRequest(BaseModel):
    text: str = Field(..., min_length=1, description="Raw text to chunk, embed, and store")
    source_name: str = Field(default="manual-input", description="Label to tag this document's chunks")
    metadata: dict = Field(default_factory=dict)


class IngestResponse(BaseModel):
    source_name: str
    chunks_created: int


class QueryRequest(BaseModel):
    question: str = Field(..., min_length=1)
    top_k: Optional[int] = Field(default=None, ge=1, le=20)


class SourceChunk(BaseModel):
    content: str
    source: Optional[str] = None
    score: Optional[float] = None


class QueryResponse(BaseModel):
    answer: str
    sources: list[SourceChunk]


class HealthResponse(BaseModel):
    status: str
    vector_backend: str
    environment: str
