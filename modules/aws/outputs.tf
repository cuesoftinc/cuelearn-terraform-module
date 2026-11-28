output "api_url" {
  description = "Engine API origin."
  value       = module.contract.api_url
}

output "client_url" {
  description = "Console URL."
  value       = module.contract.client_url
}

output "dns_records" {
  description = "Records the partner creates in its own DNS: certificate validation first, then the host records. Empty when dns_zone_id manages DNS."
  value = local.dns_managed ? [] : concat(
    [for o in aws_acm_certificate.main.domain_validation_options : {
      name    = o.resource_record_name
      type    = o.resource_record_type
      value   = o.resource_record_value
      purpose = "acm-validation"
    }],
    [
      { name = module.contract.api_host, type = "CNAME", value = aws_lb.main.dns_name, purpose = "api" },
      { name = module.contract.client_host, type = "CNAME", value = aws_lb.main.dns_name, purpose = "client" },
    ],
  )
}

output "ready_url" {
  description = "Engine readiness probe."
  value       = module.contract.ready_url
}

output "secret_refs" {
  description = "Environment variable name to Secrets Manager ARN (no values)."
  value       = local.secret_arns
}

output "db_endpoint" {
  description = "PostgreSQL host."
  value       = local.pg_host
}

output "egress_ips" {
  description = "Fixed outbound IP of the engine (NAT gateway); empty with an existing VPC, where your own egress applies."
  value       = aws_eip.nat[*].public_ip
}
