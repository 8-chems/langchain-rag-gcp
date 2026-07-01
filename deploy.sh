#!/usr/bin/env bash
# Manual deploy to Cloud Run. Run `gcloud auth login` and
# `gcloud config set project YOUR_PROJECT` first, then:
#   ./deploy.sh
set -euo pipefail

PROJECT_ID=$(gcloud config get-value project)
REGION="us-central1"
REPO="rag-images"
SERVICE="langchain-rag-api"
CLOUDSQL_CONNECTION="${CLOUDSQL_CONNECTION:?Set CLOUDSQL_CONNECTION=PROJECT:REGION:INSTANCE}"
TAG=$(git rev-parse --short HEAD 2>/dev/null || date +%s)

IMAGE="${REGION}-docker.pkg.dev/${PROJECT_ID}/${REPO}/${SERVICE}:${TAG}"

echo "==> Building ${IMAGE}"
docker build -t "${IMAGE}" .

echo "==> Pushing image"
docker push "${IMAGE}"

echo "==> Deploying to Cloud Run"
gcloud run deploy "${SERVICE}" \
  --image="${IMAGE}" \
  --region="${REGION}" \
  --platform=managed \
  --add-cloudsql-instances="${CLOUDSQL_CONNECTION}" \
  --set-env-vars="ENVIRONMENT=prod,GCP_PROJECT_ID=${PROJECT_ID},GCP_REGION=${REGION},VECTOR_BACKEND=pgvector,PG_UNIX_SOCKET_PATH=/cloudsql/${CLOUDSQL_CONNECTION}" \
  --set-secrets="PG_PASSWORD=rag-pg-password:latest" \
  --allow-unauthenticated

echo "==> Done. Service URL:"
gcloud run services describe "${SERVICE}" --region="${REGION}" --format="value(status.url)"
