terraform {
  required_version = ">= 1.6.0"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 6.0"
    }
  }

  # Bucket name and prefix are passed by deploy.sh with -backend-config.
  backend "gcs" {}
}

provider "google" {
  project = var.project_id
  region  = var.region != "" ? var.region : "us-central1"
}

module "cuelearn" {
  source = "../../modules/gcp"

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
  project_id             = var.project_id
  create_domain_mappings = var.create_domain_mappings
}
