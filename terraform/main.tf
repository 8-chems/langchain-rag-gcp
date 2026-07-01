terraform {
  required_version = ">= 1.5"
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 5.40"
    }
  }
}

provider "google" {
  project = var.project_id
  region  = var.region
}

# ---------------------------------------------------------------------------
# APIs
# ---------------------------------------------------------------------------
resource "google_project_service" "services" {
  for_each = toset([
    "run.googleapis.com",
    "artifactregistry.googleapis.com",
    "sqladmin.googleapis.com",
    "aiplatform.googleapis.com",
    "secretmanager.googleapis.com",
    "cloudbuild.googleapis.com",
  ])
  service            = each.key
  disable_on_destroy = false
}

# ---------------------------------------------------------------------------
# Artifact Registry - holds the API's Docker images
# ---------------------------------------------------------------------------
resource "google_artifact_registry_repository" "rag_images" {
  repository_id = var.repo_name
  location      = var.region
  format        = "DOCKER"
  depends_on    = [google_project_service.services]
}

# ---------------------------------------------------------------------------
# Cloud SQL (Postgres + pgvector) - durable vector store for production
# ---------------------------------------------------------------------------
resource "google_sql_database_instance" "pgvector" {
  name             = "${var.service_name}-db"
  database_version = "POSTGRES_16"
  region           = var.region

  settings {
    tier = "db-custom-2-7680" # 2 vCPU / 7.5GB, adjust to your workload
    ip_configuration {
      ipv4_enabled = true
    }
  }

  deletion_protection = true
  depends_on           = [google_project_service.services]
}

resource "google_sql_database" "ragdb" {
  name     = "ragdb"
  instance = google_sql_database_instance.pgvector.name
}

resource "google_sql_user" "raguser" {
  name     = "raguser"
  instance = google_sql_database_instance.pgvector.name
  password = var.db_password
}

# pgvector extension must be enabled once per database; do this via a
# one-time `CREATE EXTENSION IF NOT EXISTS vector;` run through Cloud SQL
# Studio, psql, or a migration job after the instance is created.

# ---------------------------------------------------------------------------
# Secret Manager - DB password, kept out of env vars in plaintext
# ---------------------------------------------------------------------------
resource "google_secret_manager_secret" "pg_password" {
  secret_id = "rag-pg-password"
  replication {
    auto {}
  }
  depends_on = [google_project_service.services]
}

resource "google_secret_manager_secret_version" "pg_password_value" {
  secret      = google_secret_manager_secret.pg_password.id
  secret_data = var.db_password
}

# ---------------------------------------------------------------------------
# Service account for Cloud Run - Vertex AI + Cloud SQL + Secret access only
# ---------------------------------------------------------------------------
resource "google_service_account" "rag_api" {
  account_id   = "${var.service_name}-sa"
  display_name = "LangChain RAG API runtime identity"
}

resource "google_project_iam_member" "vertex_user" {
  project = var.project_id
  role    = "roles/aiplatform.user"
  member  = "serviceAccount:${google_service_account.rag_api.email}"
}

resource "google_project_iam_member" "cloudsql_client" {
  project = var.project_id
  role    = "roles/cloudsql.client"
  member  = "serviceAccount:${google_service_account.rag_api.email}"
}

resource "google_secret_manager_secret_iam_member" "pg_password_access" {
  secret_id = google_secret_manager_secret.pg_password.id
  role      = "roles/secretmanager.secretAccessor"
  member    = "serviceAccount:${google_service_account.rag_api.email}"
}

# ---------------------------------------------------------------------------
# Cloud Run service
# ---------------------------------------------------------------------------
resource "google_cloud_run_v2_service" "rag_api" {
  name     = var.service_name
  location = var.region

  template {
    service_account = google_service_account.rag_api.email

    containers {
      image = var.container_image != "" ? var.container_image : "us-docker.pkg.dev/cloudrun/container/hello"

      env {
        name  = "ENVIRONMENT"
        value = "prod"
      }
      env {
        name  = "GCP_PROJECT_ID"
        value = var.project_id
      }
      env {
        name  = "GCP_REGION"
        value = var.region
      }
      env {
        name  = "VECTOR_BACKEND"
        value = "pgvector"
      }
      env {
        name  = "PG_UNIX_SOCKET_PATH"
        value = "/cloudsql/${google_sql_database_instance.pgvector.connection_name}"
      }
      env {
        name  = "PG_DB"
        value = "ragdb"
      }
      env {
        name  = "PG_USER"
        value = "raguser"
      }
      env {
        name = "PG_PASSWORD"
        value_source {
          secret_key_ref {
            secret  = google_secret_manager_secret.pg_password.secret_id
            version = "latest"
          }
        }
      }

      resources {
        limits = {
          cpu    = "2"
          memory = "2Gi"
        }
      }
    }

    annotations = {
      "run.googleapis.com/cloudsql-instances" = google_sql_database_instance.pgvector.connection_name
    }
  }

  depends_on = [google_project_service.services]
}

resource "google_cloud_run_v2_service_iam_member" "public_invoke" {
  name     = google_cloud_run_v2_service.rag_api.name
  location = var.region
  role     = "roles/run.invoker"
  member   = "allUsers" # remove this resource to require authentication
}
