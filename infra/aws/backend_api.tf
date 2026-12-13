data "archive_file" "backend_api" {
  type        = "zip"
  source_dir  = "${path.module}/../../backend/build"
  output_path = "${path.module}/backend_api.zip"
}

resource "aws_iam_role" "backend_api" {
  name = "cloud-study-backend-api-role"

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

resource "aws_cloudwatch_log_group" "backend_api" {
  name              = "/aws/lambda/cloud-study-backend-api"
  retention_in_days = 7
}

resource "aws_iam_role_policy" "backend_api" {
  name = "cloud-study-backend-api-policy"
  role = aws_iam_role.backend_api.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "dynamodb:GetItem",
          "dynamodb:PutItem",
          "dynamodb:UpdateItem",
          "dynamodb:DeleteItem",
          "dynamodb:Query"
        ]
        Resource = aws_dynamodb_table.study_planner.arn
      },
      {
        Effect = "Allow"
        Action = [
          "s3:PutObject",
          "s3:GetObject",
          "s3:DeleteObject"
        ]
        Resource = "${aws_s3_bucket.notes.arn}/uploads/*"
      },
      {
        Effect = "Allow"
        Action = [
          "secretsmanager:GetSecretValue"
        ]
        Resource = aws_secretsmanager_secret.user_key.arn
      },
      {
        Effect = "Allow"
        Action = [
          "logs:CreateLogStream",
          "logs:PutLogEvents"
        ]
        Resource = "${aws_cloudwatch_log_group.backend_api.arn}:*"
      }
    ]
  })
}

resource "aws_lambda_function" "backend_api" {
  function_name = "cloud-study-backend-api"
  description   = "Study Planner REST API with Entra ID authentication"

  role             = aws_iam_role.backend_api.arn
  runtime          = "python3.12"
  handler          = "handler.lambda_handler"
  architectures    = ["x86_64"]
  filename         = data.archive_file.backend_api.output_path
  source_code_hash = data.archive_file.backend_api.output_base64sha256

  memory_size = 256
  timeout     = 25

  environment {
    variables = {
      TABLE_NAME          = aws_dynamodb_table.study_planner.name
      NOTES_BUCKET        = aws_s3_bucket.notes.bucket
      USER_KEY_SECRET_ARN = aws_secretsmanager_secret.user_key.arn
    }
  }

  depends_on = [
    aws_iam_role_policy.backend_api,
    aws_cloudwatch_log_group.backend_api,
    aws_secretsmanager_secret_version.user_key
  ]
}

resource "aws_apigatewayv2_api" "backend" {
  name          = "cloud-study-planner-api"
  protocol_type = "HTTP"
  description   = "Cloud Study Planner HTTP API"
}

resource "aws_apigatewayv2_integration" "backend" {
  api_id                 = aws_apigatewayv2_api.backend.id
  integration_type       = "AWS_PROXY"
  integration_uri        = aws_lambda_function.backend_api.invoke_arn
  integration_method     = "POST"
  payload_format_version = "2.0"
  timeout_milliseconds   = 29000
}

resource "aws_apigatewayv2_route" "backend" {
  api_id             = aws_apigatewayv2_api.backend.id
  route_key          = "$default"
  authorization_type = "NONE"
  target             = "integrations/${aws_apigatewayv2_integration.backend.id}"
}

resource "aws_apigatewayv2_stage" "backend" {
  api_id      = aws_apigatewayv2_api.backend.id
  name        = "$default"
  auto_deploy = true

  default_route_settings {
    throttling_burst_limit = 20
    throttling_rate_limit  = 10
  }
}

resource "aws_lambda_permission" "allow_api_gateway" {
  statement_id  = "AllowAPIGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.backend_api.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.backend.execution_arn}/*/*"
}

output "api_url" {
  value = aws_apigatewayv2_api.backend.api_endpoint
}

output "backend_function_name" {
  value = aws_lambda_function.backend_api.function_name
}
