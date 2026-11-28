locals {
  job_names = {
    for k, j in local.jobs : k => trimsuffix(substr("${local.short}-${k}", 0, 32), "-")
  }
}

resource "azurerm_container_app" "engine" {
  name                         = "${var.name}-engine"
  resource_group_name          = local.rg_name
  container_app_environment_id = azurerm_container_app_environment.this.id
  revision_mode                = "Single"
  tags                         = var.tags

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.engine.id]
  }

  dynamic "secret" {
    for_each = local.kv_secret_name
    content {
      name                = secret.value
      key_vault_secret_id = local.kv_secret_ids[secret.key]
      identity            = azurerm_user_assigned_identity.engine.id
    }
  }

  ingress {
    external_enabled           = true
    target_port                = 8080
    transport                  = "http"
    allow_insecure_connections = false
    traffic_weight {
      latest_revision = true
      percentage      = 100
    }
  }

  template {
    min_replicas = 1
    max_replicas = var.engine_max_replicas

    container {
      name    = "engine"
      image   = module.contract.engine_image
      cpu     = 1
      memory  = "2Gi"
      command = var.datadog_enabled ? null : ["/cuelearn"]

      dynamic "env" {
        for_each = local.engine_plain_env
        content {
          name  = env.key
          value = env.value
        }
      }

      dynamic "env" {
        for_each = local.kv_secret_name
        content {
          name        = env.key
          secret_name = env.value
        }
      }

      startup_probe {
        transport               = "HTTP"
        port                    = 8080
        path                    = "/health"
        interval_seconds        = 15
        failure_count_threshold = 10
      }
      liveness_probe {
        transport = "HTTP"
        port      = 8080
        path      = "/health"
      }
      readiness_probe {
        transport = "HTTP"
        port      = 8080
        path      = "/ready"
      }
    }
  }

  depends_on = [
    azurerm_role_assignment.engine_secrets,
    azurerm_role_assignment.engine_blob,
    azurerm_postgresql_flexible_server_database.this,
    azurerm_private_endpoint.redis,
    azurerm_private_endpoint.blob,
  ]
}

resource "azurerm_container_app" "client" {
  name                         = "${var.name}-console"
  resource_group_name          = local.rg_name
  container_app_environment_id = azurerm_container_app_environment.this.id
  revision_mode                = "Single"
  tags                         = var.tags

  ingress {
    external_enabled           = true
    target_port                = 8080
    transport                  = "http"
    allow_insecure_connections = false
    traffic_weight {
      latest_revision = true
      percentage      = 100
    }
  }

  template {
    min_replicas = 1
    max_replicas = 2

    container {
      name   = "console"
      image  = module.contract.client_image
      cpu    = 0.5
      memory = "1Gi"

      env {
        name  = "NEXT_PUBLIC_API_URL"
        value = "${module.contract.api_url}/v1"
      }
    }
  }
}

resource "azurerm_container_app" "render" {
  name                         = "${var.name}-render"
  resource_group_name          = local.rg_name
  container_app_environment_id = azurerm_container_app_environment.this.id
  revision_mode                = "Single"
  tags                         = var.tags

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.render.id]
  }

  secret {
    name                = local.kv_secret_name["SCHEDULER_SHARED_SECRET"]
    key_vault_secret_id = local.kv_secret_ids["SCHEDULER_SHARED_SECRET"]
    identity            = azurerm_user_assigned_identity.render.id
  }

  template {
    min_replicas = var.render_workers
    max_replicas = var.render_workers

    container {
      name   = "render"
      image  = module.contract.render_image
      cpu    = 4
      memory = "8Gi"

      env {
        name  = "RENDER_MODE"
        value = "worker"
      }
      env {
        name  = "ENGINE_URL"
        value = local.callback_url
      }
      env {
        name  = "RENDER_CONCURRENCY"
        value = "2"
      }
      env {
        name        = "SCHEDULER_SHARED_SECRET"
        secret_name = local.kv_secret_name["SCHEDULER_SHARED_SECRET"]
      }
    }
  }

  depends_on = [azurerm_role_assignment.render_secret]
}

resource "azurerm_container_app_job" "scheduler" {
  for_each                     = local.jobs
  name                         = local.job_names[each.key]
  resource_group_name          = local.rg_name
  location                     = local.location
  container_app_environment_id = azurerm_container_app_environment.this.id
  replica_timeout_in_seconds   = each.value.attempt_deadline_seconds
  replica_retry_limit          = 0
  tags                         = var.tags

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.jobs.id]
  }

  secret {
    name                = local.kv_secret_name["SCHEDULER_SHARED_SECRET"]
    key_vault_secret_id = local.kv_secret_ids["SCHEDULER_SHARED_SECRET"]
    identity            = azurerm_user_assigned_identity.jobs.id
  }

  schedule_trigger_config {
    cron_expression          = each.value.schedule
    parallelism              = 1
    replica_completion_count = 1
  }

  template {
    container {
      name    = "call"
      image   = "docker.io/curlimages/curl:8.11.1"
      cpu     = 0.25
      memory  = "0.5Gi"
      command = ["/bin/sh", "-c"]
      args    = ["curl -fsS -m ${each.value.attempt_deadline_seconds - 10} -X POST -H \"Authorization: Bearer $SCHEDULER_SHARED_SECRET\" ${local.callback_url}/internal/jobs/${each.key}"]

      env {
        name        = "SCHEDULER_SHARED_SECRET"
        secret_name = local.kv_secret_name["SCHEDULER_SHARED_SECRET"]
      }
    }
  }

  depends_on = [azurerm_role_assignment.jobs_secret]
}

resource "azurerm_container_app_environment_managed_certificate" "this" {
  for_each                     = var.custom_domains_bound ? local.hosts : {}
  name                         = "${var.name}-${each.key}"
  container_app_environment_id = azurerm_container_app_environment.this.id
  subject_name                 = each.value
  domain_control_validation    = "CNAME"
}

resource "azurerm_container_app_custom_domain" "this" {
  for_each                                 = var.custom_domains_bound ? local.hosts : {}
  name                                     = each.value
  container_app_id                         = each.key == "api" ? azurerm_container_app.engine.id : azurerm_container_app.client.id
  container_app_environment_certificate_id = azurerm_container_app_environment_managed_certificate.this[each.key].id
  certificate_binding_type                 = "SniEnabled"
}
