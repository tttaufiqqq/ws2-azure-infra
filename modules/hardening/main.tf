###############################################################################
# Hardening: Microsoft Defender for Cloud plans and a few Azure Policy rules.
#
# Defender plans are billed per resource and apply to the whole subscription, so
# they are switched off again by terraform destroy (the pricing tier goes back to
# Free). Policies are scoped to this project's resource groups only, so they
# cannot affect other projects in the same subscription.
#
# Untested on a free-trial subscription: if Azure refuses a Defender plan, set
# enable_defender = false and apply again.
###############################################################################

resource "azurerm_security_center_subscription_pricing" "plan" {
  for_each      = var.enable_defender ? toset(["Containers", "KeyVaults", "VirtualMachines"]) : toset([])
  tier          = "Standard"
  resource_type = each.key
  subplan       = each.key == "VirtualMachines" ? "P1" : null
}

# --- Policy definitions (built in), looked up by name ---------------------------------
data "azurerm_policy_definition" "allowed_locations" {
  display_name = "Allowed locations"
}

data "azurerm_policy_definition" "require_tag" {
  display_name = "Require a tag on resources"
}

data "azurerm_policy_definition" "storage_network" {
  display_name = "Storage accounts should restrict network access"
}

# --- Assignments, one set per resource group --------------------------------------------
resource "azurerm_resource_group_policy_assignment" "allowed_locations" {
  for_each             = var.resource_group_ids
  name                 = "allowed-locations"
  resource_group_id    = each.value
  policy_definition_id = data.azurerm_policy_definition.allowed_locations.id
  description          = "Everything in this project stays in ${var.location}."

  parameters = jsonencode({
    listOfAllowedLocations = { value = [var.location] }
  })
}

resource "azurerm_resource_group_policy_assignment" "require_tag" {
  for_each             = var.resource_group_ids
  name                 = "require-project-tag"
  resource_group_id    = each.value
  policy_definition_id = data.azurerm_policy_definition.require_tag.id
  description          = "Every resource must carry the project tag, so cost can be traced."

  parameters = jsonencode({
    tagName = { value = "project" }
  })
}

# Audit only: the storage accounts here use a firewall with a default-deny rule,
# so this should report compliant; a new account without one would show up.
resource "azurerm_resource_group_policy_assignment" "storage_network" {
  for_each             = var.resource_group_ids
  name                 = "storage-restrict-network"
  resource_group_id    = each.value
  policy_definition_id = data.azurerm_policy_definition.storage_network.id
  description          = "Storage accounts must not be open to all networks."
}
