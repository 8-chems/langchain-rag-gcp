from functools import lru_cache

from langchain_core.output_parsers import StrOutputParser
from langchain_core.prompts import ChatPromptTemplate
from langchain_core.runnables import RunnableParallel, RunnablePassthrough
from langchain_google_vertexai import ChatVertexAI

from app.config import get_settings
from app.vectorstore import get_vectorstore

PROMPT = ChatPromptTemplate.from_template(
    """You are a precise assistant answering questions using only the provided context.
If the context does not contain the answer, say you don't know - do not invent facts.

Context:
{context}

Question: {question}

Answer concisely and cite which source each fact came from when relevant."""
)


@lru_cache
def get_llm() -> ChatVertexAI:
    settings = get_settings()
    return ChatVertexAI(
        model_name=settings.vertex_llm_model,
        project=settings.gcp_project_id,
        location=settings.gcp_region,
        temperature=0.1,
    )


def _format_docs(docs) -> str:
    return "\n\n".join(f"[{d.metadata.get('source', 'unknown')}] {d.page_content}" for d in docs)


def answer_question(question: str, top_k: int | None = None) -> dict:
    settings = get_settings()
    k = top_k or settings.retrieval_top_k

    retriever = get_vectorstore().as_retriever(search_kwargs={"k": k})
    llm = get_llm()

    chain = (
        RunnableParallel(context=retriever, question=RunnablePassthrough())
        | RunnableParallel(
            answer=(
                {"context": lambda x: _format_docs(x["context"]), "question": lambda x: x["question"]}
                | PROMPT
                | llm
                | StrOutputParser()
            ),
            sources=lambda x: x["context"],
        )
    )

    result = chain.invoke(question)
    return {
        "answer": result["answer"],
        "sources": [
            {"content": d.page_content, "source": d.metadata.get("source")} for d in result["sources"]
        ],
    }
