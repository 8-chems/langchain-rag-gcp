#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────────────────────
# MANUAL EMERGENCY DEPLOY — use this only to:
#   • bootstrap the very first image before CI/CD is wired up
#   • hotfix production when the CI/CD pipeline itself is broken
#
# Normal workflow: push to dev → Cloud Build deploys automatically.
#                  merge to main → Cloud Build deploys automatically.
# You should rarely need this script in day-to-day operation.
# ─────────────────────────────────────────────────────────────────────────────
set -euo pipefail

ENV="${ENV:-dev}"   # override: ENV=prod ./deploy.sh

PROJECT_ID=$(gcloud config get-value project)
REGION="us-central1"
REPO="rag-images"
SERVICE="langchain-rag-api"
CLOUDSQL_CONNECTION="${CLOUDSQL_CONNECTION:?Set CLOUDSQL_CONNECTION=PROJECT:REGION:INSTANCE}"
TAG=$(git rev-parse --short HEAD 2>/dev/null || date +%s)

IMAGE="${REGION}-docker.pkg.dev/${PROJECT_ID}/${REPO}/${SERVICE}-${ENV}:${TAG}"

echo "==> [MANUAL DEPLOY] env=${ENV} image=${IMAGE}"
echo "==> If CI/CD is working, you shouldn't need this script."
echo ""

docker build -t "${IMAGE}" .
docker push "${IMAGE}"

gcloud run deploy "${SERVICE}-${ENV}" \
  --image="${IMAGE}" \
  --region="${REGION}" \
  --platform=managed \
  --add-cloudsql-instances="${CLOUDSQL_CONNECTION}" \
  --set-env-vars="ENVIRONMENT=${ENV},GCP_PROJECT_ID=${PROJECT_ID},GCP_REGION=${REGION},VECTOR_BACKEND=pgvector,PG_UNIX_SOCKET_PATH=/cloudsql/${CLOUDSQL_CONNECTION}" \
  --set-secrets="PG_PASSWORD=rag-pg-password:latest" \
  --allow-unauthenticated

echo ""
echo "==> Deployed. URL:"
gcloud run services describe "${SERVICE}-${ENV}" \
  --region="${REGION}" --format="value(status.url)"
