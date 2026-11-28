module "cuelearn" {
  source = "../../modules/aws"

  domain                = var.domain
  region                = var.region
  license_key           = var.license_key
  secrets               = var.secrets
  super_admin_email     = var.super_admin_email
  institution_name      = var.institution_name
  vpc_id                = var.vpc_id
  private_subnet_ids    = var.private_subnet_ids
  public_subnet_ids     = var.public_subnet_ids
  dns_zone_id           = var.dns_zone_id
  certificate_validated = var.certificate_validated
}
