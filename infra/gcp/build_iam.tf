resource "google_project_service" "iam" {
  service            = "iam.googleapis.com"
  disable_on_destroy = false
}

resource "google_service_account" "build" {
  account_id   = "study-planner-build"
  display_name = "Cloud Study Planner Build"

  depends_on = [google_project_service.iam]
}

resource "google_artifact_registry_repository_iam_member" "build_writer" {
  project    = "project-6d9deaa4-3e6d-4dc4-924"
  location   = "europe-west1"
  repository = google_artifact_registry_repository.frontend.repository_id
  role       = "roles/artifactregistry.writer"
  member     = "serviceAccount:${google_service_account.build.email}"
}

resource "google_storage_bucket_iam_member" "build_reader" {
  bucket = google_storage_bucket.build.name
  role   = "roles/storage.objectViewer"
  member = "serviceAccount:${google_service_account.build.email}"
}

resource "google_project_iam_member" "build_logs" {
  project = "project-6d9deaa4-3e6d-4dc4-924"
  role    = "roles/logging.logWriter"
  member  = "serviceAccount:${google_service_account.build.email}"
}

output "build_service_account" {
  value = google_service_account.build.email
}
