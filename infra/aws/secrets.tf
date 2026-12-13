ephemeral "aws_secretsmanager_random_password" "user_key" {
  password_length     = 64
  exclude_punctuation = true
}

resource "aws_secretsmanager_secret" "user_key" {
  name_prefix             = "cloud-study-planner/user-key-"
  description             = "HMAC key for pseudonymous user identifiers"
  recovery_window_in_days = 7
}

resource "aws_secretsmanager_secret_version" "user_key" {
  secret_id                = aws_secretsmanager_secret.user_key.id
  secret_string_wo         = ephemeral.aws_secretsmanager_random_password.user_key.random_password
  secret_string_wo_version = 1
}

output "user_key_secret_arn" {
  value = aws_secretsmanager_secret.user_key.arn
}
