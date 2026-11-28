variable "resource_group_name" {
  description = "Existing resource group to use; empty creates one named after name."
  type        = string
  default     = ""
}

variable "postgres_sku_name" {
  description = "PostgreSQL Flexible Server SKU."
  type        = string
  default     = "B_Standard_B1ms"
}

variable "redis_sku_name" {
  description = "Azure Managed Redis SKU."
  type        = string
  default     = "Balanced_B0"
}

variable "engine_max_replicas" {
  description = "Engine max replicas; keep 1 for the first deploy so one replica runs the boot migration."
  type        = number
  default     = 1
}

variable "render_workers" {
  description = "Always-on render worker replicas."
  type        = number
  default     = 1
}

variable "custom_domains_bound" {
  description = "Bind the api and console hostnames with managed certificates. Apply once, create the dns_records output at the DNS host, set true, apply again."
  type        = bool
  default     = false
}

variable "vnet_cidr" {
  description = "Address space of the virtual network the apps, Postgres and private endpoints share (split into three /24 subnets)."
  type        = string
  default     = "10.20.0.0/16"
}
