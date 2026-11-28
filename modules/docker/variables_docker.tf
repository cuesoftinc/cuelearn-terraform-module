variable "public_ip" {
  description = "Public IP of the host, shown in dns_records. Empty prints a placeholder."
  type        = string
  default     = ""
}

variable "acme_email" {
  description = "Email Let's Encrypt may use for expiry notices."
  type        = string
  default     = ""
}

variable "tls_internal" {
  description = "Use Caddy's internal CA instead of Let's Encrypt (lab and test hosts without public DNS)."
  type        = bool
  default     = false
}

variable "http_port" {
  description = "Host port Caddy publishes for HTTP."
  type        = number
  default     = 80
}

variable "https_port" {
  description = "Host port Caddy publishes for HTTPS."
  type        = number
  default     = 443
}

variable "render_workers" {
  description = "Render worker containers; each renders one lesson video at a time."
  type        = number
  default     = 1
  validation {
    condition     = var.render_workers >= 1 && var.render_workers <= 8
    error_message = "render_workers must be 1 to 8."
  }
}

variable "postgres_image" {
  type    = string
  default = "docker.io/library/postgres:16-alpine"
}

variable "redis_image" {
  type    = string
  default = "docker.io/valkey/valkey:8-alpine"
}

variable "minio_image" {
  type    = string
  default = "docker.io/minio/minio:RELEASE.2025-04-22T22-12-26Z"
}

variable "mc_image" {
  type    = string
  default = "docker.io/minio/mc:RELEASE.2025-04-16T18-13-26Z"
}

variable "caddy_image" {
  type    = string
  default = "docker.io/library/caddy:2.9-alpine"
}

variable "cron_image" {
  description = "Image with busybox crond and wget."
  type        = string
  default     = "docker.io/library/busybox:1.37"
}
