terraform {
  required_version = ">= 1.6.0"
}

locals {
  api_host    = "${var.api_subdomain}.${var.domain}"
  client_host = "${var.client_subdomain}.${var.domain}"

  # The engine's five scheduled jobs: each is POST /internal/jobs/<name> on the engine.
  scheduler_jobs = [
    { name = "parent-weekly-report", schedule = "0 17 * * 0", attempt_deadline_seconds = 300 },
    { name = "completion-sweep", schedule = "* * * * *", attempt_deadline_seconds = 300 },
    { name = "revoice", schedule = "* * * * *", attempt_deadline_seconds = 300 },
    { name = "lesson-opens", schedule = "0 7 * * *", attempt_deadline_seconds = 300 },
    { name = "lesson-drafts", schedule = "* * * * *", attempt_deadline_seconds = 300 },
  ]

  datadog_env = var.datadog_enabled ? {
    DD_SERVICE = var.name
    DD_ENV     = var.environment
    DD_SITE    = var.datadog_site
  } : { DD_TRACE_ENABLED = "false" }

  # Settings every target gives the engine; targets add storage, database, cache and scheduler settings.
  engine_env = merge(
    {
      APP_ENV                    = var.environment
      PORT                       = "8080"
      LOG_LEVEL                  = "info"
      WEB_URL                    = "https://${local.client_host}"
      PUBLIC_URL                 = "https://${local.api_host}"
      DATABASE_POOL_MAX          = "10"
      LICENSING_API_URL          = var.licensing_api_url
      LICENSE_OFFLINE_GRACE_DAYS = "7"
      INSTITUTION_NAME           = var.institution_name
    },
    var.super_admin_email == "" ? {} : { SUPER_ADMIN_EMAIL = var.super_admin_email },
    local.datadog_env,
    var.extra_env,
  )
}
