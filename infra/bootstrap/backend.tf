terraform {
  backend "gcs" {
    bucket = "project-6d9deaa4-3e6d-4dc4-924-tfstate"
    prefix = "bootstrap"
  }
}
