terraform {
  required_version = ">= 1.6.0"

  required_providers {
    docker = {
      source  = "kreuzwerker/docker"
      version = "~> 3.0"
    }
  }
}

provider "docker" {
  host = var.docker_host
}

module "cuelearn" {
  source = "../../modules/docker"

  name                   = var.name
  environment            = var.environment
  region                 = var.region
  domain                 = var.domain
  api_subdomain          = var.api_subdomain
  client_subdomain       = var.client_subdomain
  image_tag              = var.image_tag
  client_image_tag       = var.client_image_tag
  render_image_tag       = var.render_image_tag
  license_key            = var.license_key
  licensing_api_url      = var.licensing_api_url
  secrets                = var.secrets
  postgres               = var.postgres
  redis                  = var.redis
  storage                = var.storage
  datadog_enabled        = var.datadog_enabled
  datadog_site           = var.datadog_site
  static_egress          = var.static_egress
  super_admin_email      = var.super_admin_email
  institution_name       = var.institution_name
  extra_env              = var.extra_env
  tags                   = var.tags
  engine_image           = var.engine_image
  client_image           = var.client_image
  render_image           = var.render_image
  public_ip              = var.public_ip
  acme_email             = var.acme_email
  tls_internal           = var.tls_internal
  http_port              = var.http_port
  https_port             = var.https_port
  render_workers         = var.render_workers
}
