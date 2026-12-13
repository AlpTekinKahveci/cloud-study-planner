resource "google_project_iam_custom_role" "bucket_iam_reader" {
  project     = local.project
  role_id     = "studyBucketIamReader"
  title       = "Study Planner Bucket IAM Reader"
  description = "Read bucket IAM policy during Terraform refresh"

  permissions = [
    "storage.buckets.getIamPolicy"
  ]
}

resource "google_storage_bucket_iam_member" "build_policy_reader" {
  for_each = local.modes

  bucket = "${local.project}-build"
  role   = google_project_iam_custom_role.bucket_iam_reader.name
  member = "serviceAccount:${google_service_account.github[each.key].email}"
}
