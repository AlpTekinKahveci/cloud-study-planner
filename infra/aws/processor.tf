data "aws_caller_identity" "current" {}

data "archive_file" "upload_processor" {
  type        = "zip"
  source_file = "${path.module}/../../functions/upload_processor/handler.py"
  output_path = "${path.module}/upload_processor.zip"
}

resource "aws_iam_role" "upload_processor" {
  name = "cloud-study-upload-processor-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = "sts:AssumeRole"
      Principal = {
        Service = "lambda.amazonaws.com"
      }
    }]
  })
}

resource "aws_cloudwatch_log_group" "upload_processor" {
  name              = "/aws/lambda/cloud-study-upload-processor"
  retention_in_days = 7
}

resource "aws_iam_role_policy" "upload_processor" {
  name = "cloud-study-upload-processor-policy"
  role = aws_iam_role.upload_processor.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["dynamodb:UpdateItem"]
        Resource = aws_dynamodb_table.study_planner.arn
      },
      {
        Effect = "Allow"
        Action = [
          "logs:CreateLogStream",
          "logs:PutLogEvents"
        ]
        Resource = "${aws_cloudwatch_log_group.upload_processor.arn}:*"
      }
    ]
  })
}

resource "aws_lambda_function" "upload_processor" {
  function_name = "cloud-study-upload-processor"
  description   = "Processes uploaded study note metadata"

  role             = aws_iam_role.upload_processor.arn
  runtime          = "python3.12"
  handler          = "handler.lambda_handler"
  filename         = data.archive_file.upload_processor.output_path
  source_code_hash = data.archive_file.upload_processor.output_base64sha256

  memory_size = 128
  timeout     = 15

  environment {
    variables = {
      TABLE_NAME = aws_dynamodb_table.study_planner.name
    }
  }

  depends_on = [
    aws_iam_role_policy.upload_processor,
    aws_cloudwatch_log_group.upload_processor
  ]
}

resource "aws_lambda_permission" "allow_s3" {
  statement_id   = "AllowS3Invoke"
  action         = "lambda:InvokeFunction"
  function_name  = aws_lambda_function.upload_processor.function_name
  principal      = "s3.amazonaws.com"
  source_arn     = aws_s3_bucket.notes.arn
  source_account = data.aws_caller_identity.current.account_id
}

resource "aws_s3_bucket_notification" "notes_upload" {
  bucket = aws_s3_bucket.notes.id

  lambda_function {
    lambda_function_arn = aws_lambda_function.upload_processor.arn
    events              = ["s3:ObjectCreated:*"]
    filter_prefix       = "uploads/"
  }

  depends_on = [aws_lambda_permission.allow_s3]
}

output "upload_processor_name" {
  value = aws_lambda_function.upload_processor.function_name
}
