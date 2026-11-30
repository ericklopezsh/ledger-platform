variable "name" {
  description = "VNet name, e.g. vnet-a"
  type        = string
}

variable "resource_group_name" {
  description = "Existing resource group, created by the caller"
  type        = string
}

variable "location" {
  type = string
}

variable "address_space" {
  description = "VNet CIDRs, e.g. [\"10.20.0.0/16\"]"
  type        = list(string)
}

variable "subnets" {
  description = "Map key = role (app, data...). Creates snet-<key> (or name) and, unless nsg = false, one NSG"
  type = map(object({
    address_prefix = string
    name           = optional(string)     # override for fixed names like GatewaySubnet
    nsg            = optional(bool, true) # Azure rejects an NSG on GatewaySubnet
  }))
}

variable "tags" {
  type    = map(string)
  default = {}
}
