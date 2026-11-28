# Postgres, Redis and Storage have no public endpoint: the Container Apps environment reaches them over this VNet.
# Key Vault stays on its public endpoint and is protected by RBAC only.
resource "azurerm_virtual_network" "this" {
  name                = "${var.name}-vnet"
  resource_group_name = local.rg_name
  location            = local.location
  address_space       = [var.vnet_cidr]
  tags                = var.tags
  depends_on          = [azurerm_resource_group.this]
}

resource "azurerm_subnet" "apps" {
  name                 = "apps"
  resource_group_name  = local.rg_name
  virtual_network_name = azurerm_virtual_network.this.name
  address_prefixes     = [cidrsubnet(var.vnet_cidr, 8, 0)]

  delegation {
    name = "container-apps"
    service_delegation {
      name    = "Microsoft.App/environments"
      actions = ["Microsoft.Network/virtualNetworks/subnets/join/action"]
    }
  }
}

resource "azurerm_subnet" "postgres" {
  name                 = "postgres"
  resource_group_name  = local.rg_name
  virtual_network_name = azurerm_virtual_network.this.name
  address_prefixes     = [cidrsubnet(var.vnet_cidr, 8, 1)]

  delegation {
    name = "postgres"
    service_delegation {
      name    = "Microsoft.DBforPostgreSQL/flexibleServers"
      actions = ["Microsoft.Network/virtualNetworks/subnets/join/action"]
    }
  }
}

resource "azurerm_subnet" "endpoints" {
  name                 = "endpoints"
  resource_group_name  = local.rg_name
  virtual_network_name = azurerm_virtual_network.this.name
  address_prefixes     = [cidrsubnet(var.vnet_cidr, 8, 2)]
}

resource "azurerm_private_dns_zone" "postgres" {
  count               = local.create_pg ? 1 : 0
  name                = "${var.name}.private.postgres.database.azure.com"
  resource_group_name = local.rg_name
  tags                = var.tags
  depends_on          = [azurerm_resource_group.this]
}

resource "azurerm_private_dns_zone_virtual_network_link" "postgres" {
  count                 = local.create_pg ? 1 : 0
  name                  = "${var.name}-postgres"
  resource_group_name   = local.rg_name
  private_dns_zone_name = azurerm_private_dns_zone.postgres[0].name
  virtual_network_id    = azurerm_virtual_network.this.id
  registration_enabled  = false
  tags                  = var.tags
}

resource "azurerm_private_dns_zone" "redis" {
  count               = local.create_redis ? 1 : 0
  name                = "privatelink.redis.azure.net"
  resource_group_name = local.rg_name
  tags                = var.tags
  depends_on          = [azurerm_resource_group.this]
}

resource "azurerm_private_dns_zone_virtual_network_link" "redis" {
  count                 = local.create_redis ? 1 : 0
  name                  = "${var.name}-redis"
  resource_group_name   = local.rg_name
  private_dns_zone_name = azurerm_private_dns_zone.redis[0].name
  virtual_network_id    = azurerm_virtual_network.this.id
  registration_enabled  = false
  tags                  = var.tags
}

resource "azurerm_private_endpoint" "redis" {
  count               = local.create_redis ? 1 : 0
  name                = "${var.name}-redis-pe"
  resource_group_name = local.rg_name
  location            = local.location
  subnet_id           = azurerm_subnet.endpoints.id
  tags                = var.tags

  private_service_connection {
    name                           = "redis"
    private_connection_resource_id = azurerm_managed_redis.this[0].id
    subresource_names              = ["redisEnterprise"]
    is_manual_connection           = false
  }

  private_dns_zone_group {
    name                 = "redis"
    private_dns_zone_ids = [azurerm_private_dns_zone.redis[0].id]
  }
  depends_on = [azurerm_private_dns_zone_virtual_network_link.redis]
}

resource "azurerm_private_dns_zone" "blob" {
  count               = local.create_store ? 1 : 0
  name                = "privatelink.blob.core.windows.net"
  resource_group_name = local.rg_name
  tags                = var.tags
  depends_on          = [azurerm_resource_group.this]
}

resource "azurerm_private_dns_zone_virtual_network_link" "blob" {
  count                 = local.create_store ? 1 : 0
  name                  = "${var.name}-blob"
  resource_group_name   = local.rg_name
  private_dns_zone_name = azurerm_private_dns_zone.blob[0].name
  virtual_network_id    = azurerm_virtual_network.this.id
  registration_enabled  = false
  tags                  = var.tags
}

resource "azurerm_private_endpoint" "blob" {
  count               = local.create_store ? 1 : 0
  name                = "${var.name}-blob-pe"
  resource_group_name = local.rg_name
  location            = local.location
  subnet_id           = azurerm_subnet.endpoints.id
  tags                = var.tags

  private_service_connection {
    name                           = "blob"
    private_connection_resource_id = azurerm_storage_account.this[0].id
    subresource_names              = ["blob"]
    is_manual_connection           = false
  }

  private_dns_zone_group {
    name                 = "blob"
    private_dns_zone_ids = [azurerm_private_dns_zone.blob[0].id]
  }
  depends_on = [azurerm_private_dns_zone_virtual_network_link.blob]
}
