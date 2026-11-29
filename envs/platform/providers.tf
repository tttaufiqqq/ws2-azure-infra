provider "azurerm" {
  subscription_id = var.subscription_id
  features {}
}

# The cluster is built by envs/dev. This root only reads it, then talks to it.
data "azurerm_kubernetes_cluster" "this" {
  name                = var.aks_name
  resource_group_name = var.aks_resource_group
}

locals {
  kube = data.azurerm_kubernetes_cluster.this.kube_config[0]
}

provider "kubernetes" {
  host                   = local.kube.host
  client_certificate     = base64decode(local.kube.client_certificate)
  client_key             = base64decode(local.kube.client_key)
  cluster_ca_certificate = base64decode(local.kube.cluster_ca_certificate)
}

provider "helm" {
  kubernetes = {
    host                   = local.kube.host
    client_certificate     = base64decode(local.kube.client_certificate)
    client_key             = base64decode(local.kube.client_key)
    cluster_ca_certificate = base64decode(local.kube.cluster_ca_certificate)
  }
}
