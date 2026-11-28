variable "vpc_id" {
  description = "Existing VPC to deploy into. Empty creates a small VPC (two availability zones, one NAT gateway). With an existing VPC the private subnets need outbound internet access."
  type        = string
  default     = ""
}

variable "vpc_cidr" {
  description = "CIDR block of the VPC the module creates (ignored when vpc_id is set)."
  type        = string
  default     = "10.42.0.0/16"
}

variable "private_subnet_ids" {
  description = "Private subnets (at least two availability zones) for tasks, database and cache. Required with vpc_id."
  type        = list(string)
  default     = []
}

variable "public_subnet_ids" {
  description = "Public subnets (at least two availability zones) for the load balancer. Required with vpc_id."
  type        = list(string)
  default     = []
}

variable "dns_zone_id" {
  description = "Route 53 hosted zone of domain. When set the module creates the certificate validation and host records and waits for the certificate; when empty it outputs the records in dns_records for the partner to create."
  type        = string
  default     = ""
}

variable "certificate_validated" {
  description = "Set true on the second apply, after the partner created the dns_records and ACM issued the certificate. Enables the HTTPS listener and the HTTP redirect. Not needed when dns_zone_id is set."
  type        = bool
  default     = false
}

variable "db_instance_class" {
  description = "RDS instance class."
  type        = string
  default     = "db.t4g.small"
}

variable "cache_node_type" {
  description = "ElastiCache node type."
  type        = string
  default     = "cache.t4g.small"
}

variable "engine_count" {
  description = "Engine tasks. Keep 1 for the first deploy (the engine migrates the database on boot), then raise."
  type        = number
  default     = 1
}

variable "console_count" {
  description = "Console tasks."
  type        = number
  default     = 1
}

variable "render_workers" {
  description = "Render worker tasks (4 vCPU, 8 GiB each)."
  type        = number
  default     = 1
}
