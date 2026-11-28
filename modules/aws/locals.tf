data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

locals {
  region = data.aws_region.current.region
  tags   = merge(var.tags, { Project = var.name, Environment = var.environment })

  pg_create   = nonsensitive(var.postgres.create)
  pg_port     = nonsensitive(var.postgres.port)
  pg_database = nonsensitive(var.postgres.database)
  pg_username = nonsensitive(var.postgres.username)
  pg_disk_gb  = nonsensitive(var.postgres.disk_gb)
  pg_ha       = nonsensitive(var.postgres.high_availability)
  pg_host     = local.pg_create ? aws_db_instance.main[0].address : nonsensitive(var.postgres.host)
  pg_password = local.pg_create ? random_password.db[0].result : var.postgres.password

  redis_create       = nonsensitive(var.redis.create)
  redis_port         = nonsensitive(var.redis.port)
  redis_ha           = nonsensitive(var.redis.high_availability)
  redis_tls          = local.redis_create ? true : nonsensitive(var.redis.tls)
  redis_host         = local.redis_create ? aws_elasticache_replication_group.main[0].primary_endpoint_address : nonsensitive(var.redis.host)
  redis_password     = local.redis_create ? random_password.cache[0].result : var.redis.password
  redis_password_set = local.redis_create || nonsensitive(var.redis.password != "")

  storage_create = nonsensitive(var.storage.create)
  storage_days   = nonsensitive(var.storage.soft_delete_days)
  bucket         = local.storage_create ? aws_s3_bucket.uploads[0].bucket : nonsensitive(var.storage.bucket)

  create_vpc      = var.vpc_id == ""
  vpc_id          = local.create_vpc ? aws_vpc.main[0].id : var.vpc_id
  public_subnets  = local.create_vpc ? aws_subnet.public[*].id : var.public_subnet_ids
  private_subnets = local.create_vpc ? aws_subnet.private[*].id : var.private_subnet_ids

  dns_managed     = var.dns_zone_id != ""
  https_enabled   = local.dns_managed || var.certificate_validated
  certificate_arn = local.dns_managed ? aws_acm_certificate_validation.main[0].certificate_arn : aws_acm_certificate.main.arn
}

check "network" {
  assert {
    condition     = local.create_vpc || (length(var.private_subnet_ids) >= 2 && length(var.public_subnet_ids) >= 2)
    error_message = "vpc_id needs at least two private_subnet_ids and two public_subnet_ids."
  }
}
