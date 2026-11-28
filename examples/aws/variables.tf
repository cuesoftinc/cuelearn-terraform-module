variable "region" {
  description = "AWS region, for example us-east-1."
  type        = string
  default     = "us-east-1"
}

variable "domain" {
  description = "Base domain you own, for example learn.example.com."
  type        = string
}

variable "license_key" {
  description = "Licence key issued to you for Cuelearn."
  type        = string
  sensitive   = true
}

variable "secrets" {
  description = "Your engine settings, ENV_NAME to value (sign-in, email, GEMINI_PROXY_KEY and so on). Stored in your Secrets Manager."
  type        = map(string)
  default     = {}
  sensitive   = true
}

variable "super_admin_email" {
  description = "First Owner, created at boot."
  type        = string
  default     = ""
}

variable "institution_name" {
  description = "Institution created at boot."
  type        = string
  default     = "Cuelearn"
}

variable "vpc_id" {
  description = "Existing VPC to deploy into. Empty creates a small one."
  type        = string
  default     = ""
}

variable "private_subnet_ids" {
  description = "Private subnets (two zones) when vpc_id is set."
  type        = list(string)
  default     = []
}

variable "public_subnet_ids" {
  description = "Public subnets (two zones) when vpc_id is set."
  type        = list(string)
  default     = []
}

variable "dns_zone_id" {
  description = "Route 53 hosted zone of domain, to let Terraform manage DNS. Empty outputs dns_records instead."
  type        = string
  default     = ""
}

variable "certificate_validated" {
  description = "Set true on the second apply, after you created the dns_records and the certificate is issued."
  type        = bool
  default     = false
}
