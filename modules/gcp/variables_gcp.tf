variable "project_id" {
  description = "The partner's Google Cloud project id."
  type        = string
}

variable "create_domain_mappings" {
  description = "Create Cloud Run domain mappings for the API and console hosts. Needs the domain verified in Google Search Console first."
  type        = bool
  default     = true
}

variable "database_tier" {
  description = "Cloud SQL machine tier."
  type        = string
  default     = "db-custom-1-3840"
}

variable "engine_min_instances" {
  description = "Engine instances kept warm (0 scales to zero)."
  type        = number
  default     = 0
}

variable "engine_max_instances" {
  description = "Most engine instances. instances x DATABASE_POOL_MAX must stay below the database's max_connections."
  type        = number
  default     = 3
}

variable "engine_cpu" {
  type    = string
  default = "1"
}

variable "engine_memory" {
  type    = string
  default = "1Gi"
}

variable "render_cpu" {
  type    = string
  default = "4"
}

variable "render_memory" {
  type    = string
  default = "8Gi"
}

variable "network_cidr" {
  description = "Subnet range for the engine's private network access."
  type        = string
  default     = "10.10.0.0/24"
}
