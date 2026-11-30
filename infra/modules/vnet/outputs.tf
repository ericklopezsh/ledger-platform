output "id" {
  description = "VNet ID (the peering needs it)"
  value       = azurerm_virtual_network.this.id
}

output "name" {
  value = azurerm_virtual_network.this.name
}

output "subnet_ids" {
  description = "Map role => subnet ID, e.g. subnet_ids[\"app\"]"
  value       = { for k, s in azurerm_subnet.this : k => s.id }
}

output "nsg_ids" {
  description = "Map role => NSG ID, so callers can add their own rules"
  value       = { for k, n in azurerm_network_security_group.this : k => n.id }
}

output "nsg_names" {
  description = "Map role => NSG name (azurerm_network_security_rule takes the name, not the ID)"
  value       = { for k, n in azurerm_network_security_group.this : k => n.name }
}
