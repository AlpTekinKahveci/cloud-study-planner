terraform {
  required_version = ">= 1.11.0"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 7.0"
    }
  }

  backend "gcs" {
    bucket = "project-6d9deaa4-3e6d-4dc4-924-tfstate"
    prefix = "gcp"
  }
}

provider "google" {
  project = "project-6d9deaa4-3e6d-4dc4-924"
  region  = "europe-west1"
}

resource "google_project_service" "apis" {
  for_each = toset([
    "run.googleapis.com",
    "artifactregistry.googleapis.com",
    "cloudbuild.googleapis.com"
  ])

  service            = each.value
  disable_on_destroy = false
}

resource "google_artifact_registry_repository" "frontend" {
  location      = "europe-west1"
  repository_id = "study-planner"
  description   = "Cloud Study Planner container images"
  format        = "DOCKER"

  depends_on = [google_project_service.apis]
}

resource "google_storage_bucket" "build" {
  name                        = "project-6d9deaa4-3e6d-4dc4-924-build"
  location                    = "europe-west1"
  storage_class               = "STANDARD"
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"
  force_destroy               = true

  lifecycle_rule {
    condition {
      age = 7
    }
    action {
      type = "Delete"
    }
  }
}

output "artifact_registry" {
  value = "europe-west1-docker.pkg.dev/project-6d9deaa4-3e6d-4dc4-924/study-planner"
}

output "build_bucket" {
  value = google_storage_bucket.build.name
}
