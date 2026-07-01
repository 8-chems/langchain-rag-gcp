variable "project_id" {
  description = "GCP project ID"
  type        = string
}

variable "region" {
  description = "GCP region"
  type        = string
  default     = "us-central1"
}

variable "service_name" {
  description = "Cloud Run service name"
  type        = string
  default     = "langchain-rag-api"
}

variable "repo_name" {
  description = "Artifact Registry repository name"
  type        = string
  default     = "rag-images"
}

variable "db_password" {
  description = "Password for the pgvector Cloud SQL user"
  type        = string
  sensitive   = true
}

variable "container_image" {
  description = "Full image path to deploy (push once via Cloud Build/docker before first apply)"
  type        = string
  default     = "" # e.g. us-central1-docker.pkg.dev/PROJECT/rag-images/langchain-rag-api:latest
}
