from langchain_core.documents import Document
from langchain_text_splitters import RecursiveCharacterTextSplitter

from app.config import get_settings
from app.vectorstore import get_vectorstore


def _splitter() -> RecursiveCharacterTextSplitter:
    settings = get_settings()
    return RecursiveCharacterTextSplitter(
        chunk_size=settings.chunk_size,
        chunk_overlap=settings.chunk_overlap,
    )


def ingest_text(text: str, source_name: str, metadata: dict | None = None) -> int:
    """Chunk raw text, embed it, and write it to the active vector store.

    Returns the number of chunks created.
    """
    metadata = metadata or {}
    doc = Document(page_content=text, metadata={"source": source_name, **metadata})
    chunks = _splitter().split_documents([doc])

    store = get_vectorstore()
    store.add_documents(chunks)

    # Chroma's local persistence needs an explicit flush; pgvector/Postgres
    # commits per add_documents call so this is a no-op there.
    if hasattr(store, "persist"):
        store.persist()

    return len(chunks)


def ingest_pdf(file_path: str, source_name: str) -> int:
    from langchain_community.document_loaders import PyPDFLoader

    pages = PyPDFLoader(file_path).load()
    for page in pages:
        page.metadata["source"] = source_name

    chunks = _splitter().split_documents(pages)
    store = get_vectorstore()
    store.add_documents(chunks)
    if hasattr(store, "persist"):
        store.persist()
    return len(chunks)
