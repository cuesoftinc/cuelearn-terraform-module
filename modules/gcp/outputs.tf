output "api_url" {
  description = "Engine API origin."
  value       = module.contract.api_url
}

output "client_url" {
  description = "Console origin."
  value       = module.contract.client_url
}

output "dns_records" {
  description = "Records the partner creates at their DNS host. Empty until the domain mappings exist."
  value = concat(
    [for r in try(google_cloud_run_domain_mapping.api[0].status[0].resource_records, []) : { name = module.contract.api_host, type = r.type, value = r.rrdata, purpose = "engine API" }],
    [for r in try(google_cloud_run_domain_mapping.console[0].status[0].resource_records, []) : { name = module.contract.client_host, type = r.type, value = r.rrdata, purpose = "console" }],
  )
}

output "ready_url" {
  description = "Engine readiness check: 200 once Postgres and Redis are healthy."
  value       = module.contract.ready_url
}

output "secret_refs" {
  description = "Secret Manager secret ids by setting name. Values are never output."
  value       = { for k, s in google_secret_manager_secret.this : k => s.id }
}

output "db_endpoint" {
  description = "Postgres host and port the engine uses."
  value       = nonsensitive("${local.postgres_host}:${var.postgres.port}")
}

output "engine_run_url" {
  description = "The engine's run.app address (the scheduler audience)."
  value       = local.engine_url
}

output "egress_ip" {
  description = "Fixed outbound IP when static_egress is true, else null."
  value       = var.static_egress ? google_compute_address.egress[0].address : null
}
