resource "aws_elasticache_subnet_group" "main" {
  count      = local.redis_create ? 1 : 0
  name       = var.name
  subnet_ids = local.private_subnets
  tags       = local.tags
}

resource "aws_elasticache_replication_group" "main" {
  count                      = local.redis_create ? 1 : 0
  replication_group_id       = var.name
  description                = "${var.name} cache"
  engine                     = "valkey"
  engine_version             = "8.0"
  parameter_group_name       = "default.valkey8"
  node_type                  = var.cache_node_type
  port                       = local.redis_port
  num_cache_clusters         = local.redis_ha ? 2 : 1
  automatic_failover_enabled = local.redis_ha
  multi_az_enabled           = local.redis_ha
  at_rest_encryption_enabled = true
  transit_encryption_enabled = true
  auth_token                 = random_password.cache[0].result
  subnet_group_name          = aws_elasticache_subnet_group.main[0].name
  security_group_ids         = [aws_security_group.cache[0].id]
  tags                       = local.tags
}
