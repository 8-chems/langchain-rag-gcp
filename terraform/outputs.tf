output "cloud_run_url" {
  value = google_cloud_run_v2_service.rag_api.uri
}

output "cloudsql_connection_name" {
  value = google_sql_database_instance.pgvector.connection_name
}

output "artifact_registry_repo" {
  value = "${var.region}-docker.pkg.dev/${var.project_id}/${var.repo_name}"
}

output "service_account_email" {
  value = google_service_account.rag_api.email
}

output "ci_pr_trigger" {
  value = google_cloudbuild_trigger.ci_pr.name
}

output "cd_dev_trigger" {
  value = google_cloudbuild_trigger.cd_dev.name
}

output "cd_prod_trigger" {
  value = google_cloudbuild_trigger.cd_prod.name
}

output "cloud_run_dev_url" {
  value = "https://${var.service_name}-dev-*.run.app (set after first deploy)"
}
