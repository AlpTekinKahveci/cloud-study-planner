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
    prefix = "ci-gcp"
  }
}

locals {
  project        = "project-6d9deaa4-3e6d-4dc4-924"
  project_number = "927376603347"
  region         = "europe-west1"
  state_bucket   = "${local.project}-tfstate"
  modes          = toset(["plan", "deploy"])
}

provider "google" {
  project = local.project
  region  = local.region
}

resource "google_project_service" "apis" {
  for_each = toset([
    "cloudresourcemanager.googleapis.com",
    "sts.googleapis.com",
    "iamcredentials.googleapis.com"
  ])

  service            = each.value
  disable_on_destroy = false
}

resource "google_iam_workload_identity_pool" "github" {
  workload_identity_pool_id = "study-planner-github"
  display_name              = "Study Planner GitHub"

  depends_on = [google_project_service.apis]
}

resource "google_iam_workload_identity_pool_provider" "github" {
  workload_identity_pool_id = (
    google_iam_workload_identity_pool.github.workload_identity_pool_id
  )

  workload_identity_pool_provider_id = "github-actions"
  display_name                       = "GitHub Actions"

  attribute_mapping = {
    "google.subject"             = "assertion.sub"
    "attribute.repository_id"    = "assertion.repository_id"
    "attribute.repository_owner" = "assertion.repository_owner_id"
    "attribute.ci_mode"          = "assertion.event_name == 'push' ? 'deploy' : 'plan'"
  }

  attribute_condition = <<-CEL
    assertion.repository_owner_id == '72729738' &&
    assertion.repository_id == '1495088676' &&
    (
      (assertion.event_name == 'pull_request' &&
       assertion.base_ref == 'main') ||
      (assertion.event_name == 'push' &&
       assertion.ref == 'refs/heads/main')
    )
  CEL

  oidc {
    issuer_uri = "https://token.actions.githubusercontent.com"
  }
}

resource "google_service_account" "github" {
  for_each = local.modes

  account_id   = "study-github-${each.key}"
  display_name = "Study Planner GitHub ${each.key}"
}

resource "google_service_account_iam_member" "federation" {
  for_each = local.modes

  service_account_id = google_service_account.github[each.key].name
  role               = "roles/iam.workloadIdentityUser"

  member = "principalSet://iam.googleapis.com/projects/${local.project_number}/locations/global/workloadIdentityPools/${google_iam_workload_identity_pool.github.workload_identity_pool_id}/attribute.ci_mode/${each.key}"

  depends_on = [
    google_iam_workload_identity_pool_provider.github
  ]
}

resource "google_project_iam_member" "viewer" {
  for_each = local.modes

  project = local.project
  role    = "roles/viewer"
  member  = "serviceAccount:${google_service_account.github[each.key].email}"
}

resource "google_project_iam_member" "service_usage" {
  for_each = local.modes

  project = local.project
  role    = "roles/serviceusage.serviceUsageConsumer"
  member  = "serviceAccount:${google_service_account.github[each.key].email}"
}

resource "google_storage_bucket_iam_member" "state_reader" {
  for_each = local.modes

  bucket = local.state_bucket
  role   = "roles/storage.objectViewer"
  member = "serviceAccount:${google_service_account.github[each.key].email}"
}

resource "google_storage_bucket_iam_member" "state_writer" {
  bucket = local.state_bucket
  role   = "roles/storage.objectAdmin"
  member = "serviceAccount:${google_service_account.github["deploy"].email}"

  condition {
    title = "ApplicationStateOnly"

    expression = "resource.name.startsWith('projects/_/buckets/${local.state_bucket}/objects/aws/') || resource.name.startsWith('projects/_/buckets/${local.state_bucket}/objects/gcp/')"
  }
}

resource "google_artifact_registry_repository_iam_member" "deploy_writer" {
  project    = local.project
  location   = local.region
  repository = "study-planner"
  role       = "roles/artifactregistry.writer"
  member     = "serviceAccount:${google_service_account.github["deploy"].email}"
}

resource "google_cloud_run_v2_service_iam_member" "deploy" {
  project  = local.project
  location = local.region
  name     = "cloud-study-planner"
  role     = "roles/run.admin"
  member   = "serviceAccount:${google_service_account.github["deploy"].email}"
}

resource "google_service_account_iam_member" "runtime_user" {
  service_account_id = "projects/${local.project}/serviceAccounts/study-planner-frontend@${local.project}.iam.gserviceaccount.com"

  role   = "roles/iam.serviceAccountUser"
  member = "serviceAccount:${google_service_account.github["deploy"].email}"
}

output "workload_identity_provider" {
  value = google_iam_workload_identity_pool_provider.github.name
}

output "plan_service_account" {
  value = google_service_account.github["plan"].email
}

output "deploy_service_account" {
  value = google_service_account.github["deploy"].email
}
