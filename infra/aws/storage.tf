resource "aws_dynamodb_table" "study_planner" {
  name           = "cloud-study-planner"
  billing_mode   = "PROVISIONED"
  table_class    = "STANDARD"
  read_capacity  = 5
  write_capacity = 5
  hash_key       = "pk"
  range_key      = "sk"

  attribute {
    name = "pk"
    type = "S"
  }

  attribute {
    name = "sk"
    type = "S"
  }
}

resource "aws_s3_bucket" "notes" {
  bucket_prefix = "cloud-study-notes-"
  force_destroy = true
}

resource "aws_s3_bucket_public_access_block" "notes" {
  bucket = aws_s3_bucket.notes.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "notes" {
  bucket = aws_s3_bucket.notes.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

output "dynamodb_table_name" {
  value = aws_dynamodb_table.study_planner.name
}

output "notes_bucket_name" {
  value = aws_s3_bucket.notes.bucket
}
