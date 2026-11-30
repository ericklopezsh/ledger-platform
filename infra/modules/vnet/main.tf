locals {
  # vnet-a -> a. Prefixes NSG names, because NSGs live in the resource group:
  # two VNets with an "app" subnet in the same RG would both want "nsg-app".
  short_name = trimprefix(var.name, "vnet-")

  # Only the subnets that want an NSG (all of them unless nsg = false)
  nsg_subnets = { for k, s in var.subnets : k => s if s.nsg }
}

resource "azurerm_virtual_network" "this" {
  name                = var.name
  location            = var.location
  resource_group_name = var.resource_group_name
  address_space       = var.address_space
  tags                = var.tags
}

resource "azurerm_subnet" "this" {
  for_each             = var.subnets
  name                 = coalesce(each.value.name, "snet-${each.key}")
  resource_group_name  = var.resource_group_name
  virtual_network_name = azurerm_virtual_network.this.name
  address_prefixes     = [each.value.address_prefix]
}

# --- NSGs: one per subnet, except the ones with nsg = false ---

resource "azurerm_network_security_group" "this" {
  for_each            = local.nsg_subnets
  name                = "nsg-${local.short_name}-${each.key}"
  location            = var.location
  resource_group_name = var.resource_group_name
  tags                = var.tags
}

resource "azurerm_subnet_network_security_group_association" "this" {
  for_each                  = local.nsg_subnets
  subnet_id                 = azurerm_subnet.this[each.key].id
  network_security_group_id = azurerm_network_security_group.this[each.key].id
}
