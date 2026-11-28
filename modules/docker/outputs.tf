output "api_url" {
  description = "Engine API origin."
  value       = module.contract.api_url
}

output "client_url" {
  description = "Console origin."
  value       = module.contract.client_url
}

output "dns_records" {
  description = "Records the partner creates at their DNS host."
  value = [
    { name = module.contract.api_host, type = "A", value = local.dns_target, purpose = "engine API" },
    { name = module.contract.client_host, type = "A", value = local.dns_target, purpose = "console" },
  ]
}

output "ready_url" {
  description = "Engine readiness check: 200 once Postgres and Redis are healthy."
  value       = module.contract.ready_url
}

output "secret_refs" {
  description = "Where each secret lives. Docker has no secret store: values are container environment variables and Terraform state."
  value = merge(
    { for k in ["JWT_SECRET", "SCHEDULER_SHARED_SECRET", "DATABASE_URL", "REDIS_PASSWORD", "LICENSE_KEY"] : k => "env of container ${local.engine_host}" },
    { for k in nonsensitive(keys(var.secrets)) : k => "env of container ${local.engine_host}" },
  )
}

output "db_endpoint" {
  description = "Postgres host and port the engine uses."
  value       = nonsensitive("${local.postgres_host}:${var.postgres.port}")
}
