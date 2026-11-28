resource "azurerm_key_vault" "this" {
  name                       = "${local.short}-kv-${local.suffix}"
  resource_group_name        = local.rg_name
  location                   = local.location
  tenant_id                  = data.azurerm_client_config.current.tenant_id
  sku_name                   = "standard"
  rbac_authorization_enabled = true
  soft_delete_retention_days = 7
  purge_protection_enabled   = false
  tags                       = var.tags
  depends_on                 = [azurerm_resource_group.this]
}

resource "azurerm_role_assignment" "deployer_secrets" {
  scope                = azurerm_key_vault.this.id
  role_definition_name = "Key Vault Secrets Officer"
  principal_id         = data.azurerm_client_config.current.object_id
}

resource "azurerm_role_assignment" "apps_secrets" {
  scope                = azurerm_key_vault.this.id
  role_definition_name = "Key Vault Secrets User"
  principal_id         = azurerm_user_assigned_identity.apps.principal_id
}

resource "azurerm_key_vault_secret" "this" {
  for_each     = local.all_secret_keys
  name         = local.kv_secret_name[each.key]
  key_vault_id = azurerm_key_vault.this.id
  value        = contains(local.secret_keys, each.key) ? local.secret_values[each.key] : var.secrets[each.key]
  tags         = var.tags
  depends_on   = [azurerm_role_assignment.deployer_secrets]
}

resource "azurerm_postgresql_flexible_server" "this" {
  count                         = local.create_pg ? 1 : 0
  name                          = "${var.name}-pg-${local.suffix}"
  resource_group_name           = local.rg_name
  location                      = local.location
  version                       = "16"
  administrator_login           = local.pg_user
  administrator_password        = random_password.db.result
  sku_name                      = var.postgres_sku_name
  storage_mb                    = local.pg_storage
  public_network_access_enabled = true
  tags                          = var.tags

  dynamic "high_availability" {
    for_each = nonsensitive(var.postgres.high_availability) ? [1] : []
    content {
      mode = "ZoneRedundant"
    }
  }

  lifecycle {
    ignore_changes = [zone, high_availability[0].standby_availability_zone]
  }
  depends_on = [azurerm_resource_group.this]
}

resource "azurerm_postgresql_flexible_server_firewall_rule" "azure_services" {
  count            = local.create_pg ? 1 : 0
  name             = "allow-azure-services"
  server_id        = azurerm_postgresql_flexible_server.this[0].id
  start_ip_address = "0.0.0.0"
  end_ip_address   = "0.0.0.0"
}

resource "azurerm_postgresql_flexible_server_database" "this" {
  count     = local.create_pg ? 1 : 0
  name      = local.pg_db
  server_id = azurerm_postgresql_flexible_server.this[0].id
  charset   = "UTF8"
  collation = "en_US.utf8"
}

resource "azurerm_managed_redis" "this" {
  count                     = local.create_redis ? 1 : 0
  name                      = "${var.name}-redis-${local.suffix}"
  resource_group_name       = local.rg_name
  location                  = local.location
  sku_name                  = var.redis_sku_name
  high_availability_enabled = nonsensitive(var.redis.high_availability)
  public_network_access     = "Enabled"
  tags                      = var.tags

  default_database {
    access_keys_authentication_enabled = true
    client_protocol                    = "Encrypted"
    clustering_policy                  = "EnterpriseCluster"
    eviction_policy                    = "NoEviction"
  }
  depends_on = [azurerm_resource_group.this]
}

resource "azurerm_storage_account" "this" {
  count                           = local.create_store ? 1 : 0
  name                            = "${substr(local.flat, 0, 18)}${local.suffix}"
  resource_group_name             = local.rg_name
  location                        = local.location
  account_tier                    = "Standard"
  account_replication_type        = "LRS"
  min_tls_version                 = "TLS1_2"
  allow_nested_items_to_be_public = false
  tags                            = var.tags

  blob_properties {
    dynamic "delete_retention_policy" {
      for_each = nonsensitive(var.storage.soft_delete_days) > 0 ? [1] : []
      content {
        days = nonsensitive(var.storage.soft_delete_days)
      }
    }
  }
  depends_on = [azurerm_resource_group.this]
}

resource "azurerm_storage_container" "uploads" {
  count                 = local.create_store ? 1 : 0
  name                  = local.uploads_name
  storage_account_id    = azurerm_storage_account.this[0].id
  container_access_type = "private"
}

resource "azurerm_role_assignment" "apps_blob" {
  count                = local.create_store ? 1 : 0
  scope                = azurerm_storage_account.this[0].id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = azurerm_user_assigned_identity.apps.principal_id
}
