# ─────────────────────────────────────────────────────────────────────────────
# Cloud Build Triggers — the glue that turns cloudbuild.yaml / ci.yaml
# from inert config files into an actual CI/CD pipeline.
#
# Without these triggers, nothing ever runs automatically.
# That was the gap in the original project.
#
# Trigger map:
#   PR  →  any branch       →  ci.yaml       (lint + tests only, no deploy)
#   push → dev branch       →  cloudbuild.yaml  (deploy to dev Cloud Run)
#   push → main branch      →  cloudbuild.yaml  (deploy to prod Cloud Run)
# ─────────────────────────────────────────────────────────────────────────────

# Service account that Cloud Build uses to run pipelines.
# Separate from the Cloud Run runtime SA so permissions stay minimal.
resource "google_service_account" "cloudbuild_sa" {
  account_id   = "cloudbuild-pipeline-sa"
  display_name = "Cloud Build CI/CD pipeline identity"
}

resource "google_project_iam_member" "cloudbuild_run_admin" {
  project = var.project_id
  role    = "roles/run.admin"
  member  = "serviceAccount:${google_service_account.cloudbuild_sa.email}"
}

resource "google_project_iam_member" "cloudbuild_sa_user" {
  project = var.project_id
  role    = "roles/iam.serviceAccountUser"
  member  = "serviceAccount:${google_service_account.cloudbuild_sa.email}"
}

resource "google_project_iam_member" "cloudbuild_ar_writer" {
  project = var.project_id
  role    = "roles/artifactregistry.writer"
  member  = "serviceAccount:${google_service_account.cloudbuild_sa.email}"
}

resource "google_project_iam_member" "cloudbuild_secret_accessor" {
  project = var.project_id
  role    = "roles/secretmanager.secretAccessor"
  member  = "serviceAccount:${google_service_account.cloudbuild_sa.email}"
}

resource "google_project_iam_member" "cloudbuild_log_writer" {
  project = var.project_id
  role    = "roles/logging.logWriter"
  member  = "serviceAccount:${google_service_account.cloudbuild_sa.email}"
}

# ── GitHub repository connection ───────────────────────────────────────────
# After `terraform apply`, open the GCP Console → Cloud Build → Repositories
# and complete the OAuth handshake with GitHub (one-time click). Then the
# triggers below can receive push/PR events from the repo.
resource "google_cloudbuildv2_connection" "github" {
  location = var.region
  name     = "github-connection"

  github_config {
    app_installation_id = var.github_app_installation_id
    authorizer_credential {
      oauth_token_secret_version = google_secret_manager_secret_version.github_token.name
    }
  }

  depends_on = [google_project_service.services]
}

resource "google_cloudbuildv2_repository" "app_repo" {
  location          = var.region
  name              = var.github_repo_name
  parent_connection = google_cloudbuildv2_connection.github.name
  remote_uri        = "https://github.com/${var.github_owner}/${var.github_repo_name}.git"
}

# ── CI trigger: fires on every Pull Request ────────────────────────────────
resource "google_cloudbuild_trigger" "ci_pr" {
  name            = "${var.service_name}-ci-pr"
  location        = var.region
  service_account = google_service_account.cloudbuild_sa.id
  description     = "CI: lint + tests on every pull request"

  repository_event_config {
    repository = google_cloudbuildv2_repository.app_repo.id
    pull_request {
      branch          = "^(main|dev)$"
      comment_control = "COMMENTS_ENABLED_FOR_EXTERNAL_CONTRIBUTORS_ONLY"
    }
  }

  filename = "ci.yaml"

  depends_on = [google_cloudbuildv2_repository.app_repo]
}

# ── CD trigger: fires on push to dev ──────────────────────────────────────
resource "google_cloudbuild_trigger" "cd_dev" {
  name            = "${var.service_name}-cd-dev"
  location        = var.region
  service_account = google_service_account.cloudbuild_sa.id
  description     = "CD: build + deploy to Cloud Run DEV on push to dev branch"

  repository_event_config {
    repository = google_cloudbuildv2_repository.app_repo.id
    push {
      branch = "^dev$"
    }
  }

  filename = "cloudbuild.yaml"

  substitutions = {
    _ENV                 = "dev"
    _REGION              = var.region
    _REPO                = var.repo_name
    _SERVICE             = var.service_name
    _CLOUDSQL_CONNECTION = google_sql_database_instance.pgvector.connection_name
  }

  depends_on = [google_cloudbuildv2_repository.app_repo]
}

# ── CD trigger: fires on push to main ─────────────────────────────────────
resource "google_cloudbuild_trigger" "cd_prod" {
  name            = "${var.service_name}-cd-prod"
  location        = var.region
  service_account = google_service_account.cloudbuild_sa.id
  description     = "CD: build + deploy to Cloud Run PROD on push to main branch"

  repository_event_config {
    repository = google_cloudbuildv2_repository.app_repo.id
    push {
      branch = "^main$"
    }
  }

  filename = "cloudbuild.yaml"

  substitutions = {
    _ENV                 = "prod"
    _REGION              = var.region
    _REPO                = var.repo_name
    _SERVICE             = var.service_name
    _CLOUDSQL_CONNECTION = google_sql_database_instance.pgvector.connection_name
  }

  depends_on = [google_cloudbuildv2_repository.app_repo]
}

# ── GitHub token secret (used for the Cloud Build ↔ GitHub connection) ────
resource "google_secret_manager_secret" "github_token" {
  secret_id = "github-token"
  replication {
    auto {}
  }
  depends_on = [google_project_service.services]
}

resource "google_secret_manager_secret_version" "github_token" {
  secret      = google_secret_manager_secret.github_token.id
  secret_data = var.github_token
}
