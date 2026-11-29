data "azurerm_client_config" "current" {}

resource "random_string" "suffix" {
  length  = 6
  upper   = false
  special = false
}

resource "random_password" "jwt" {
  length  = 48
  special = false
}

resource "random_password" "scheduler" {
  length  = 48
  special = false
}

resource "random_password" "db" {
  length  = 32
  special = false
}

locals {
  location      = var.region == "" ? "eastus" : var.region
  suffix        = random_string.suffix.result
  short         = substr(var.name, 0, 10)
  flat          = replace(var.name, "-", "")
  rg_name       = var.resource_group_name == "" ? "${var.name}-rg" : var.resource_group_name
  create_rg     = var.resource_group_name == ""
  api_host      = module.contract.api_host
  client_host   = module.contract.client_host
  hosts         = { api = local.api_host, client = local.client_host }
  engine_fqdn   = azurerm_container_app.engine.ingress[0].fqdn
  client_fqdn   = azurerm_container_app.client.ingress[0].fqdn
  callback_url  = var.custom_domains_bound ? module.contract.api_url : "https://${local.engine_fqdn}"
  jobs          = { for j in module.contract.scheduler_jobs : j.name => j }
  partner_keys  = toset(nonsensitive(keys(var.secrets)))
  uploads_name  = var.storage.bucket == "" ? "uploads" : nonsensitive(var.storage.bucket)
  create_pg     = nonsensitive(var.postgres.create)
  create_redis  = nonsensitive(var.redis.create)
  create_store  = nonsensitive(var.storage.create)
  pg_host       = local.create_pg ? azurerm_postgresql_flexible_server.this[0].fqdn : nonsensitive(var.postgres.host)
  pg_port       = local.create_pg ? 5432 : nonsensitive(var.postgres.port)
  pg_db         = nonsensitive(var.postgres.database)
  pg_user       = nonsensitive(var.postgres.username)
  pg_password   = local.create_pg ? random_password.db.result : var.postgres.password
  redis_host    = local.create_redis ? azurerm_managed_redis.this[0].hostname : nonsensitive(var.redis.host)
  redis_port    = local.create_redis ? 10000 : nonsensitive(var.redis.port)
  redis_tls     = local.create_redis ? true : nonsensitive(var.redis.tls)
  redis_pass    = local.create_redis ? azurerm_managed_redis.this[0].default_database[0].primary_access_key : var.redis.password
  has_redis_pw  = local.create_redis || nonsensitive(var.redis.password != "")
  store_account = local.create_store ? azurerm_storage_account.this[0].name : nonsensitive(var.storage.endpoint)
  store_key     = local.create_store ? azurerm_storage_account.this[0].primary_access_key : var.storage.secret_key
  has_store_key = local.create_store || nonsensitive(var.storage.secret_key != "")

  # Postgres Flexible Server accepts only these storage sizes.
  pg_tiers_mb = [32768, 65536, 131072, 262144, 524288, 1048576, 2097152, 4194304, 8388608, 16777216, 33553408]
  pg_storage  = [for t in local.pg_tiers_mb : t if t >= nonsensitive(var.postgres.disk_gb) * 1024][0]

  secret_keys = toset(concat(
    ["JWT_SECRET", "SCHEDULER_SHARED_SECRET", "DATABASE_URL", "LICENSE_KEY"],
    local.has_redis_pw ? ["REDIS_PASSWORD"] : [],
    local.has_store_key ? ["AZURE_STORAGE_KEY"] : [],
  ))
  secret_values = merge(
    {
      JWT_SECRET              = random_password.jwt.result
      SCHEDULER_SHARED_SECRET = random_password.scheduler.result
      DATABASE_URL            = "postgres://${urlencode(local.pg_user)}:${urlencode(local.pg_password)}@${local.pg_host}:${local.pg_port}/${local.pg_db}?sslmode=require"
      LICENSE_KEY             = var.license_key
    },
    local.has_redis_pw ? { REDIS_PASSWORD = local.redis_pass } : {},
    local.has_store_key ? { AZURE_STORAGE_KEY = local.store_key } : {},
  )
  all_secret_keys = setunion(local.secret_keys, local.partner_keys)
  kv_secret_name  = { for k in local.all_secret_keys : k => lower(replace(k, "_", "-")) }
  kv_secret_ids   = { for k, s in azurerm_key_vault_secret.this : k => s.versionless_id }

  engine_plain_env = merge(
    module.contract.engine_env,
    {
      SCHEDULER_AUTH_MODE            = "shared-secret"
      RENDER_DISPATCH                = "pull"
      RUN_MIGRATIONS_ON_BOOT         = "true"
      STORAGE_DRIVER                 = "azblob"
      STORAGE_BUCKET                 = local.create_store ? azurerm_storage_container.uploads[0].name : local.uploads_name
      STORAGE_AZURE_ACCOUNT          = local.store_account
      AZURE_CLIENT_ID                = azurerm_user_assigned_identity.engine.client_id
      REDIS_HOST                     = local.redis_host
      REDIS_PORT                     = tostring(local.redis_port)
      REDIS_TLS                      = tostring(local.redis_tls)
      DATABASE_STARTUP_RETRY_SECONDS = "60"
    },
  )
}

resource "azurerm_resource_group" "this" {
  count    = local.create_rg ? 1 : 0
  name     = local.rg_name
  location = local.location
  tags     = var.tags
}

resource "azurerm_log_analytics_workspace" "this" {
  name                = "${var.name}-logs"
  resource_group_name = local.rg_name
  location            = local.location
  sku                 = "PerGB2018"
  retention_in_days   = 30
  tags                = var.tags
  depends_on          = [azurerm_resource_group.this]
}

resource "azurerm_container_app_environment" "this" {
  name                       = "${var.name}-env"
  resource_group_name        = local.rg_name
  location                   = local.location
  log_analytics_workspace_id = azurerm_log_analytics_workspace.this.id
  infrastructure_subnet_id   = azurerm_subnet.apps.id
  tags                       = var.tags

  # The Consumption profile allows up to 4 vCPU and 8Gi per replica, which the render worker uses.
  workload_profile {
    name                  = "Consumption"
    workload_profile_type = "Consumption"
  }
}

resource "azurerm_user_assigned_identity" "engine" {
  name                = "${var.name}-engine"
  resource_group_name = local.rg_name
  location            = local.location
  tags                = var.tags
  depends_on          = [azurerm_resource_group.this]
}

resource "azurerm_user_assigned_identity" "render" {
  name                = "${var.name}-render"
  resource_group_name = local.rg_name
  location            = local.location
  tags                = var.tags
  depends_on          = [azurerm_resource_group.this]
}

resource "azurerm_user_assigned_identity" "jobs" {
  name                = "${var.name}-jobs"
  resource_group_name = local.rg_name
  location            = local.location
  tags                = var.tags
  depends_on          = [azurerm_resource_group.this]
}
