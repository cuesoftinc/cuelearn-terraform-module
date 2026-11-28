# Estate-owned secrets are generated here; partner secrets (var.secrets) are copied into the partner's own Secrets Manager.
resource "random_password" "jwt" {
  length  = 64
  special = false
}

resource "random_password" "scheduler" {
  length  = 48
  special = false
}

resource "random_password" "db" {
  count   = local.pg_create ? 1 : 0
  length  = 32
  special = false
}

resource "random_password" "cache" {
  count   = local.redis_create ? 1 : 0
  length  = 32
  special = false
}

locals {
  secret_names = toset(concat(
    ["JWT_SECRET", "SCHEDULER_SHARED_SECRET", "DATABASE_URL", "LICENSE_KEY"],
    local.redis_password_set ? ["REDIS_PASSWORD"] : [],
    nonsensitive(keys(var.secrets)),
  ))

  secret_values = merge(
    var.secrets,
    local.redis_password_set ? { REDIS_PASSWORD = local.redis_password } : {},
    {
      JWT_SECRET              = random_password.jwt.result
      SCHEDULER_SHARED_SECRET = random_password.scheduler.result
      LICENSE_KEY             = var.license_key
      DATABASE_URL            = "postgres://${urlencode(local.pg_username)}:${urlencode(local.pg_password)}@${local.pg_host}:${local.pg_port}/${local.pg_database}?sslmode=require"
    },
  )
}

resource "aws_secretsmanager_secret" "main" {
  for_each                = local.secret_names
  name                    = "${var.name}/${each.key}"
  recovery_window_in_days = var.environment == "production" ? 7 : 0
  tags                    = local.tags
}

resource "aws_secretsmanager_secret_version" "main" {
  for_each      = local.secret_names
  secret_id     = aws_secretsmanager_secret.main[each.key].id
  secret_string = local.secret_values[each.key]
}

locals {
  secret_arns = { for k, s in aws_secretsmanager_secret.main : k => s.arn }
}
