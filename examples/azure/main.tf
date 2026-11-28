module "cuelearn" {
  source = "../../modules/azure"

  domain               = var.domain
  region               = var.region
  license_key          = var.license_key
  secrets              = var.secrets
  super_admin_email    = var.super_admin_email
  institution_name     = var.institution_name
  custom_domains_bound = var.custom_domains_bound
}
