variable "subscription_id" {
  description = "Azure subscription to deploy into."
  type        = string
}

variable "domain" {
  description = "Base domain you own, for example learn.example.com."
  type        = string
}

variable "region" {
  description = "Azure location, for example eastus."
  type        = string
  default     = "eastus"
}

variable "license_key" {
  description = "Licence key issued to you for Cuelearn."
  type        = string
  sensitive   = true
}

variable "secrets" {
  description = "Your engine settings, ENV_NAME to value (sign-in, email, GEMINI_PROXY_KEY and so on). Stored in your Key Vault."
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

variable "custom_domains_bound" {
  description = "Set true after the dns_records exist at your DNS host, then apply again."
  type        = bool
  default     = false
}
