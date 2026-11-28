output "api_url" {
  description = "Engine API origin."
  value       = module.contract.api_url
}

output "client_url" {
  description = "Console origin."
  value       = module.contract.client_url
}

output "dns_records" {
  description = "Records the partner creates at the DNS host: a CNAME and an asuid TXT record per hostname."
  value = flatten([
    for k, h in local.hosts : [
      {
        name    = h
        type    = "CNAME"
        value   = k == "api" ? local.engine_fqdn : local.client_fqdn
        purpose = "Routes ${h} to the ${k == "api" ? "engine" : "console"} container app."
      },
      {
        name    = "asuid.${h}"
        type    = "TXT"
        value   = azurerm_container_app_environment.this.custom_domain_verification_id
        purpose = "Proves ownership of ${h} for the managed certificate."
      },
    ]
  ])
}

output "ready_url" {
  description = "Readiness endpoint to poll after apply."
  value       = module.contract.ready_url
}

output "secret_refs" {
  description = "Engine setting name to Key Vault secret id (no values)."
  value       = local.kv_secret_ids
}

output "db_endpoint" {
  description = "Postgres host and port."
  value       = "${local.pg_host}:${local.pg_port}"
}

output "egress_ips" {
  description = "Outbound IPs of the engine, stable per environment. Dedicated fixed egress needs a VNet-integrated environment with a NAT gateway, which this module does not build."
  value       = azurerm_container_app.engine.outbound_ip_addresses
}
