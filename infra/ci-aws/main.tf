terraform {
  required_version = ">= 1.11.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 6.23.0, < 7.0.0"
    }
  }

  backend "gcs" {
    bucket = "project-6d9deaa4-3e6d-4dc4-924-tfstate"
    prefix = "ci-aws"
  }
}

provider "aws" {
  region = "eu-north-1"

  default_tags {
    tags = {
      Project   = "CloudStudyPlanner"
      ManagedBy = "Terraform"
    }
  }
}

data "aws_caller_identity" "current" {}

data "terraform_remote_state" "app" {
  backend = "gcs"

  config = {
    bucket = "project-6d9deaa4-3e6d-4dc4-924-tfstate"
    prefix = "aws"
  }
}

locals {
  account = data.aws_caller_identity.current.account_id
  region  = "eu-north-1"

  repo_subject = "repo:AlpTekinKahveci@72729738/cloud-study-planner@1495088676"

  subjects = {
    plan   = "${local.repo_subject}:pull_request"
    deploy = "${local.repo_subject}:ref:refs/heads/main"
  }

  bucket_arn = "arn:aws:s3:::${data.terraform_remote_state.app.outputs.notes_bucket_name}"
  table_arn  = "arn:aws:dynamodb:${local.region}:${local.account}:table/cloud-study-planner"

  lambda_arns = [
    "arn:aws:lambda:${local.region}:${local.account}:function:cloud-study-backend-api",
    "arn:aws:lambda:${local.region}:${local.account}:function:cloud-study-upload-processor"
  ]

  runtime_roles = [
    "arn:aws:iam::${local.account}:role/cloud-study-backend-api-role",
    "arn:aws:iam::${local.account}:role/cloud-study-upload-processor-role"
  ]

  api_id = split(".", trimprefix(
    data.terraform_remote_state.app.outputs.api_url,
    "https://"
  ))[0]

  api_arn = "arn:aws:apigateway:${local.region}::/apis/${local.api_id}"
}

resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
}

resource "aws_iam_role" "github" {
  for_each = local.subjects

  name                 = "cloud-study-github-${each.key}"
  max_session_duration = 3600

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = "sts:AssumeRoleWithWebIdentity"

      Principal = {
        Federated = aws_iam_openid_connect_provider.github.arn
      }

      Condition = {
        StringEquals = {
          "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
          "token.actions.githubusercontent.com:sub" = each.value
        }
      }
    }]
  })
}

resource "aws_iam_role_policy" "read" {
  for_each = local.subjects

  name = "study-planner-infrastructure-read"
  role = aws_iam_role.github[each.key].id

  policy = jsonencode({
    Version = "2012-10-17"

    Statement = [
      {
        Effect = "Allow"
        Action = [
          "dynamodb:Describe*",
          "dynamodb:ListTagsOfResource"
        ]
        Resource = local.table_arn
      },
      {
        Effect = "Allow"
        Action = [
          "s3:GetBucket*",
          "s3:GetEncryptionConfiguration",
          "s3:GetLifecycleConfiguration",
          "s3:GetReplicationConfiguration",
          "s3:GetAccelerateConfiguration",
          "s3:ListBucket"
        ]
        Resource = local.bucket_arn
      },
      {
        Effect = "Allow"
        Action = [
          "lambda:Get*",
          "lambda:ListTags",
          "lambda:ListVersionsByFunction"
        ]
        Resource = local.lambda_arns
      },
      {
        Effect = "Allow"
        Action = [
          "iam:GetRole",
          "iam:GetRolePolicy",
          "iam:ListRolePolicies",
          "iam:ListAttachedRolePolicies",
          "iam:ListRoleTags",
          "iam:ListInstanceProfilesForRole"
        ]
        Resource = local.runtime_roles
      },
      {
        Effect = "Allow"
        Action = [
          "secretsmanager:DescribeSecret",
          "secretsmanager:GetResourcePolicy",
          "secretsmanager:ListSecretVersionIds"
        ]
        Resource = data.terraform_remote_state.app.outputs.user_key_secret_arn
      },
      {
        Effect = "Allow"
        Action = "apigateway:GET"
        Resource = [
          local.api_arn,
          "${local.api_arn}/*",
          "arn:aws:apigateway:${local.region}::/tags/*"
        ]
      },
      {
        Effect = "Allow"
        Action = [
          "logs:DescribeLogGroups",
          "logs:ListTagsLogGroup",
          "logs:ListTagsForResource",
          "secretsmanager:GetRandomPassword",
          "sts:GetCallerIdentity"
        ]
        Resource = "*"
      }
    ]
  })
}

resource "aws_iam_role_policy" "deploy" {
  name = "study-planner-application-deploy"
  role = aws_iam_role.github["deploy"].id

  policy = jsonencode({
    Version = "2012-10-17"

    Statement = [
      {
        Effect = "Allow"
        Action = [
          "lambda:UpdateFunctionCode",
          "lambda:UpdateFunctionConfiguration",
          "lambda:TagResource",
          "lambda:UntagResource"
        ]
        Resource = local.lambda_arns
      },
      {
        Effect   = "Allow"
        Action   = "iam:PassRole"
        Resource = local.runtime_roles

        Condition = {
          StringEquals = {
            "iam:PassedToService" = "lambda.amazonaws.com"
          }
        }
      }
    ]
  })
}

output "plan_role_arn" {
  value = aws_iam_role.github["plan"].arn
}

output "deploy_role_arn" {
  value = aws_iam_role.github["deploy"].arn
}
