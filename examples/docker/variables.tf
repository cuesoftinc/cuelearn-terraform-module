variable "name" {
  description = "Name prefix for every resource."
  type        = string
  default     = "cuelearn"
  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,19}$", var.name))
    error_message = "name must be 2 to 20 characters: lowercase letters, digits and hyphens, starting with a letter."
  }
}

variable "environment" {
  description = "The engine's APP_ENV: staging or production."
  type        = string
  default     = "production"
  validation {
    condition     = contains(["staging", "production"], var.environment)
    error_message = "environment must be staging or production."
  }
}

variable "region" {
  description = "Cloud region (ignored by docker)."
  type        = string
  default     = ""
}

variable "domain" {
  description = "Base domain the partner owns, for example learn.example.com."
  type        = string
  validation {
    condition     = can(regex("^([a-z0-9]([a-z0-9-]*[a-z0-9])?\\.)+[a-z]{2,}$", var.domain))
    error_message = "domain must be a lowercase DNS name such as learn.example.com."
  }
}

variable "api_subdomain" {
  description = "Host label of the engine API under domain."
  type        = string
  default     = "api"
}

variable "client_subdomain" {
  description = "Host label of the console under domain."
  type        = string
  default     = "app"
}

variable "image_tag" {
  description = "Pinned engine release (cuesoft/cuelearn), never latest."
  type        = string
  default     = "v1.15.0"
  validation {
    condition     = can(regex("^v[0-9]+\\.[0-9]+\\.[0-9]+$", var.image_tag))
    error_message = "image_tag must be a release such as v1.15.0."
  }
}

variable "client_image_tag" {
  description = "Pinned console release (cuesoft/cuelearn-client), never latest."
  type        = string
  default     = "v1.9.0"
  validation {
    condition     = can(regex("^v[0-9]+\\.[0-9]+\\.[0-9]+$", var.client_image_tag))
    error_message = "client_image_tag must be a release such as v1.9.0."
  }
}

variable "render_image_tag" {
  description = "Pinned render worker release (cuesoft/cuelearn-render), never latest."
  type        = string
  default     = "v1.9.0"
  validation {
    condition     = can(regex("^v[0-9]+\\.[0-9]+\\.[0-9]+$", var.render_image_tag))
    error_message = "render_image_tag must be a release such as v1.9.0."
  }
}

variable "license_key" {
  description = "Licence key Cuesoft issued to the partner (LICENSE_KEY)."
  type        = string
  sensitive   = true
  validation {
    condition     = length(var.license_key) > 0
    error_message = "license_key is required: the engine refuses sign-in without a licence."
  }
}

variable "licensing_api_url" {
  description = "Licence authority origin, called home by the engine (LICENSING_API_URL)."
  type        = string
  default     = "https://api.cuesoft.io"
  validation {
    condition     = can(regex("^https://[^/?#]+$", var.licensing_api_url))
    error_message = "licensing_api_url must be an https origin with no path, for example https://api.cuesoft.io."
  }
}

variable "secrets" {
  description = "Partner-held engine settings, ENV_NAME to value (Google or OIDC sign-in, Brevo, WhatsApp, GEMINI_PROXY_KEY, SERVICE_KEY, DD_API_KEY). Stored in the partner's own cloud secret store."
  type        = map(string)
  default     = {}
  sensitive   = true
  validation {
    condition     = alltrue([for k in nonsensitive(keys(var.secrets)) : can(regex("^[A-Z][A-Z0-9_]*$", k))])
    error_message = "secrets keys must be upper-case environment variable names."
  }
  validation {
    condition = alltrue([for k in nonsensitive(keys(var.secrets)) : !contains([
      "JWT_SECRET", "DATABASE_URL", "REDIS_PASSWORD", "SCHEDULER_SHARED_SECRET", "LICENSE_KEY", "POSTGRES_PASSWORD",
    ], k)])
    error_message = "secrets must not set JWT_SECRET, DATABASE_URL, REDIS_PASSWORD, SCHEDULER_SHARED_SECRET, LICENSE_KEY or POSTGRES_PASSWORD: the module owns them."
  }
}

variable "postgres" {
  description = "Postgres 16: create one (default) or use an existing server (create = false with host and password)."
  type = object({
    create            = optional(bool, true)
    host              = optional(string, "")
    port              = optional(number, 5432)
    database          = optional(string, "cuelearn")
    username          = optional(string, "cuelearn")
    password          = optional(string, "")
    disk_gb           = optional(number, 20)
    high_availability = optional(bool, false)
  })
  default   = {}
  sensitive = true
  validation {
    condition     = nonsensitive(var.postgres.create || (var.postgres.host != "" && var.postgres.password != ""))
    error_message = "postgres.host and postgres.password are required when postgres.create is false."
  }
}

variable "redis" {
  description = "Redis or Valkey: create one (default) or use an existing server (create = false with host)."
  type = object({
    create            = optional(bool, true)
    host              = optional(string, "")
    port              = optional(number, 6379)
    password          = optional(string, "")
    tls               = optional(bool, false)
    memory_gb         = optional(number, 1)
    high_availability = optional(bool, false)
  })
  default   = {}
  sensitive = true
  validation {
    condition     = nonsensitive(var.redis.create || var.redis.host != "")
    error_message = "redis.host is required when redis.create is false."
  }
}

variable "storage" {
  description = "Uploads bucket: create one (default) or use an existing one. endpoint, region, access_key and secret_key apply to an existing S3-compatible bucket (docker); soft_delete_days applies where the cloud supports it."
  type = object({
    create           = optional(bool, true)
    bucket           = optional(string, "")
    endpoint         = optional(string, "")
    region           = optional(string, "")
    access_key       = optional(string, "")
    secret_key       = optional(string, "")
    soft_delete_days = optional(number, 7)
  })
  default   = {}
  sensitive = true
  validation {
    condition     = nonsensitive(var.storage.create || var.storage.bucket != "")
    error_message = "storage.bucket is required when storage.create is false."
  }
}

variable "datadog_enabled" {
  description = "Start the engine through datadog-init and send DD_* settings. Put DD_API_KEY in secrets."
  type        = bool
  default     = false
}

variable "datadog_site" {
  description = "Datadog site (DD_SITE) when datadog_enabled."
  type        = string
  default     = "datadoghq.com"
}

variable "static_egress" {
  description = "Fixed outbound IP for the engine, for partners whose payment or bank APIs allowlist a source address."
  type        = bool
  default     = false
}

variable "super_admin_email" {
  description = "First Owner, created at boot (SUPER_ADMIN_EMAIL)."
  type        = string
  default     = ""
}

variable "institution_name" {
  description = "Institution created at boot (INSTITUTION_NAME)."
  type        = string
  default     = "Cuelearn"
}

variable "extra_env" {
  description = "Extra non-secret engine settings, ENV_NAME to value."
  type        = map(string)
  default     = {}
}

variable "tags" {
  description = "Labels or tags put on every resource that takes them."
  type        = map(string)
  default     = {}
}

variable "engine_image" {
  description = "Engine image repository (public on Docker Hub)."
  type        = string
  default     = "docker.io/cuesoft/cuelearn"
}

variable "client_image" {
  description = "Console image repository (public on Docker Hub)."
  type        = string
  default     = "docker.io/cuesoft/cuelearn-client"
}

variable "render_image" {
  description = "Render worker image repository (public on Docker Hub)."
  type        = string
  default     = "docker.io/cuesoft/cuelearn-render"
}

variable "docker_host" {
  description = "Docker daemon to deploy to, for example unix:///var/run/docker.sock or ssh://user@host."
  type        = string
  default     = "unix:///var/run/docker.sock"
}

variable "public_ip" {
  description = "Public IP of the host, shown in dns_records."
  type        = string
  default     = ""
}

variable "acme_email" {
  description = "Email Let's Encrypt may use for expiry notices."
  type        = string
  default     = ""
}

variable "tls_internal" {
  description = "Use Caddy's internal CA instead of Let's Encrypt (hosts without public DNS)."
  type        = bool
  default     = false
}

variable "http_port" {
  type    = number
  default = 80
}

variable "https_port" {
  type    = number
  default = 443
}

variable "render_workers" {
  description = "Render worker containers; each renders one lesson video at a time."
  type        = number
  default     = 1
}
