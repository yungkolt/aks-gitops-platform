# ---------------------------------------------------------------------------
# One NSG per subnet. Azure's default rules already allow VNet-to-VNet traffic
# (which includes peered VNets) and deny inbound from the internet; the rules
# below tighten the places where that default is too broad.
# ---------------------------------------------------------------------------
resource "azurerm_network_security_group" "this" {
  for_each = local.subnets

  name                = "nsg-${each.value.vnet}-${replace(each.value.name, "_", "-")}-${var.name_suffix}"
  resource_group_name = var.resource_group_name
  location            = var.location
  tags                = var.tags
}

resource "azurerm_subnet_network_security_group_association" "this" {
  for_each = local.subnets

  subnet_id                 = azurerm_subnet.this[each.key].id
  network_security_group_id = azurerm_network_security_group.this[each.key].id
}

# --- private endpoints: only the cluster and the jump VM, only on 443 ------

resource "azurerm_network_security_rule" "pe_allow_https" {
  name                        = "allow-https-from-clients"
  priority                    = 100
  direction                   = "Inbound"
  access                      = "Allow"
  protocol                    = "Tcp"
  source_port_range           = "*"
  destination_port_range      = "443"
  source_address_prefixes     = compact(local.private_endpoint_clients)
  destination_address_prefix  = var.spoke_subnets["private_endpoints"]
  resource_group_name         = var.resource_group_name
  network_security_group_name = azurerm_network_security_group.this["spoke-private_endpoints"].name
}

resource "azurerm_network_security_rule" "pe_deny_vnet" {
  name                        = "deny-vnet-inbound"
  priority                    = 4000
  direction                   = "Inbound"
  access                      = "Deny"
  protocol                    = "*"
  source_port_range           = "*"
  destination_port_range      = "*"
  source_address_prefix       = "VirtualNetwork"
  destination_address_prefix  = "*"
  resource_group_name         = var.resource_group_name
  network_security_group_name = azurerm_network_security_group.this["spoke-private_endpoints"].name
}

# --- jump box: no inbound management ports at all ---------------------------
# Tailscale connects outbound to its coordination servers and punches through
# NAT, so the VM needs no inbound rule from the internet. SSH is reached over
# the tailnet. The explicit deny documents intent and guards against a later
# rule that opens 22 to "*".

resource "azurerm_network_security_rule" "jumpbox_deny_internet" {
  count = contains(keys(var.hub_subnets), "jumpbox") ? 1 : 0

  name                        = "deny-internet-inbound"
  priority                    = 4000
  direction                   = "Inbound"
  access                      = "Deny"
  protocol                    = "*"
  source_port_range           = "*"
  destination_port_range      = "*"
  source_address_prefix       = "Internet"
  destination_address_prefix  = "*"
  resource_group_name         = var.resource_group_name
  network_security_group_name = azurerm_network_security_group.this["hub-jumpbox"].name
}
