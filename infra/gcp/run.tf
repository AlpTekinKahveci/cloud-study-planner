variable "frontend_image" {
  type = string

  default = "europe-west1-docker.pkg.dev/project-6d9deaa4-3e6d-4dc4-924/study-planner/frontend@sha256:6196f2faf0480443b6bead2d262d8a7376b7d9d05d2d716bb1fe7b4ea37fda3d"
}

data "terraform_remote_state" "aws" {
  backend = "gcs"

  config = {
    bucket = "project-6d9deaa4-3e6d-4dc4-924-tfstate"
    prefix = "aws"
  }
}

resource "google_service_account" "frontend" {
  account_id   = "study-planner-frontend"
  display_name = "Cloud Study Planner Runtime"

  depends_on = [google_project_service.iam]
}

resource "google_cloud_run_v2_service" "frontend" {
  name                 = "cloud-study-planner"
  location             = "europe-west1"
  deletion_protection  = false
  ingress              = "INGRESS_TRAFFIC_ALL"
  invoker_iam_disabled = true

  scaling {
    min_instance_count = 0
    max_instance_count = 2
  }

  template {
    service_account = google_service_account.frontend.email
    timeout         = "60s"

    containers {
      image = var.frontend_image

      ports {
        container_port = 8080
      }

      resources {
        limits = {
          cpu    = "1"
          memory = "512Mi"
        }

        cpu_idle = true
      }

      env {
        name  = "API_URL"
        value = data.terraform_remote_state.aws.outputs.api_url
      }
    }
  }

  depends_on = [google_project_service.apis]
}

output "frontend_url" {
  value = google_cloud_run_v2_service.frontend.uri
}
