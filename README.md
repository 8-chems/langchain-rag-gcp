# LangChain RAG API on GCP

FastAPI + LangChain Retrieval-Augmented Generation service. Uses Vertex AI
(Gemini for generation, `text-embedding-005` for embeddings) and a swappable
vector backend:

- **Chroma** — local on-disk store, used in `docker-compose` for dev.
- **pgvector on Cloud SQL** — durable, shared, concurrent-safe store for
  production. This matters because Cloud Run instances are stateless and
  scale to zero/many — anything written to local disk doesn't survive that.

```
┌─────────────┐      ┌──────────────────┐      ┌────────────────────┐
│   Client    │─────▶│  FastAPI service │─────▶│   Vertex AI Gemini  │
└─────────────┘      │   (Cloud Run)    │      │  + Embeddings API   │
                      └────────┬─────────┘      └────────────────────┘
                               │
                               ▼
                      ┌──────────────────┐
                      │  Cloud SQL (PG)  │
                      │   + pgvector     │
                      └──────────────────┘
```

## Project layout

```
app/
  main.py          FastAPI routes: /health, /ingest/text, /ingest/pdf, /query
  config.py        Settings (env-driven)
  schemas.py       Pydantic request/response models
  vectorstore.py   Chroma/pgvector factory
  ingestion.py     Chunk + embed + store documents
  rag_chain.py     LCEL retrieval chain (retriever -> prompt -> Gemini)
Dockerfile
docker-compose.yml
cloudbuild.yaml     CI/CD: build -> push -> deploy
deploy.sh           Manual one-shot deploy alternative
terraform/           Artifact Registry, Cloud SQL, Cloud Run, IAM, secrets
```

## Local development

1. Auth so the container can call Vertex AI:
   ```bash
   gcloud auth application-default login
   ```
2. Copy env file and fill in your project:
   ```bash
   cp .env.example .env
   # edit GCP_PROJECT_ID at minimum
   ```
3. Run it (defaults to the Chroma backend, no Postgres needed):
   ```bash
   docker compose up --build
   ```
4. Try it:
   ```bash
   curl -X POST localhost:8080/ingest/text \
     -H "Content-Type: application/json" \
     -d '{"text": "LangChain is a framework for building LLM apps.", "source_name": "demo"}'

   curl -X POST localhost:8080/query \
     -H "Content-Type: application/json" \
     -d '{"question": "What is LangChain?"}'
   ```

To exercise the production-equivalent path locally, set `VECTOR_BACKEND=pgvector`
in `.env` before `docker compose up` — the `pgvector` service in
`docker-compose.yml` mirrors the Cloud SQL setup.

## Deploying to GCP

### Option A — Terraform (recommended for repeatable infra)

```bash
cd terraform
terraform init
terraform apply \
  -var="project_id=YOUR_PROJECT" \
  -var="db_password=$(openssl rand -base64 24)"
```

This provisions Artifact Registry, a Cloud SQL Postgres instance, a Secret
Manager secret for the DB password, an IAM-scoped service account, and a
Cloud Run service (initially running a placeholder image).

**One manual step after `apply`:** pgvector's extension must be created once
per database. Connect via Cloud SQL Studio or `psql` through the Cloud SQL
Auth Proxy and run:
```sql
CREATE EXTENSION IF NOT EXISTS vector;
```

Then build and push the real image, and point Cloud Run at it:
```bash
gcloud builds submit --tag \
  us-central1-docker.pkg.dev/YOUR_PROJECT/rag-images/langchain-rag-api:latest
terraform apply -var="project_id=YOUR_PROJECT" -var="db_password=..." \
  -var="container_image=us-central1-docker.pkg.dev/YOUR_PROJECT/rag-images/langchain-rag-api:latest"
```

### Option B — Cloud Build trigger / manual script

Once the Cloud SQL instance and Artifact Registry repo exist (e.g. from
Terraform), either:
- wire `cloudbuild.yaml` to a Cloud Build trigger on push to `main`, or
- run `CLOUDSQL_CONNECTION=PROJECT:REGION:INSTANCE ./deploy.sh` for a manual deploy.

## Swapping in a different vector store

`app/vectorstore.py` is the only place that knows about Chroma vs. pgvector.
To add another backend (e.g. Vertex AI Vector Search for very large corpora,
or Qdrant), add a branch there returning any LangChain `VectorStore` —
nothing else in the app needs to change.

## Notes on scaling further

- For corpora beyond a few million vectors, consider **Vertex AI Vector
  Search** instead of pgvector — it's purpose-built for ANN at scale, at the
  cost of more setup (index building, deployed endpoints).
- Add a Serverless VPC Connector + private IP on Cloud SQL if you don't want
  the database reachable over a public IP at all.
- The `/ingest/pdf` endpoint loads the whole file into memory via a temp
  file; for large batch ingestion, push files to GCS and ingest via a
  Cloud Run Job or Cloud Function trigger instead of the request path.
