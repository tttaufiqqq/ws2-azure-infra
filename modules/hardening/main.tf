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

# Azure fills in a sub-plan for some plans on its own (PerKeyVault, P1). Declaring the value it
# sets keeps `terraform plan` empty; leaving it out made Terraform want to replace the plan
# on every run (found by the idempotency test D1).
locals {
  defender_plans = {
    Containers      = null
    KeyVaults       = "PerKeyVault"
    VirtualMachines = "P1"
  }
}

resource "azurerm_security_center_subscription_pricing" "plan" {
  for_each      = var.enable_defender ? local.defender_plans : {}
  tier          = "Standard"
  resource_type = each.key
  subplan       = each.value
}

# --- Policy definitions (built in), looked up by name ---------------------------------
data "azurerm_policy_definition" "allowed_locations" {
  display_name = "Allowed locations"
}

data "azurerm_policy_definition" "storage_network" {
  display_name = "Storage accounts should restrict network access"
}

# Not included on purpose: "Require a tag on resources". It denies creation of any
# untagged resource, and some resources Terraform creates (a backup policy, for
# example) cannot carry tags, so it could make part of an apply fail.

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

# Audit only: the storage accounts here use a firewall with a default-deny rule,
# so this should report compliant; a new account without one would show up.
resource "azurerm_resource_group_policy_assignment" "storage_network" {
  for_each             = var.resource_group_ids
  name                 = "storage-restrict-network"
  resource_group_id    = each.value
  policy_definition_id = data.azurerm_policy_definition.storage_network.id
  description          = "Storage accounts must not be open to all networks."
}
