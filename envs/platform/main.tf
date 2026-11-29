###############################################################################
# The cluster layer: everything that lives INSIDE the cluster and is part of the
# platform rather than the app.
#
#   Argo CD ............ installed with Helm (values: ../../argocd/values.yaml)
#   Application ........ tells Argo CD to deploy the manifests repo
#   namespace + public . the app's namespace and, optionally, a public address
#
# The app itself (deployment, config, secrets provider) stays in the manifests
# repo. Anything that depends on infrastructure values that must not be public,
# such as your IP address, lives here instead.
###############################################################################

resource "helm_release" "argocd" {
  name             = "argocd"
  namespace        = "argocd"
  create_namespace = true

  repository = "https://argoproj.github.io/argo-helm"
  chart      = "argo-cd"
  version    = var.argocd_chart_version

  values  = [file("${path.module}/../../argocd/values.yaml")]
  timeout = 600
}

# One Application: "deploy apps/shelter from the manifests repo, and keep the
# cluster identical to it". A second release (not kubectl) so Terraform owns it.
resource "helm_release" "apps" {
  name      = "argocd-apps"
  namespace = "argocd"

  repository = "https://argoproj.github.io/argo-helm"
  chart      = "argocd-apps"
  version    = var.apps_chart_version

  values = [yamlencode({
    applications = {
      shelter = {
        namespace = "argocd"
        project   = "default"
        source = {
          repoURL        = var.manifests_repo_url
          targetRevision = var.manifests_revision
          path           = var.manifests_path
        }
        destination = {
          server    = "https://kubernetes.default.svc"
          namespace = var.app_namespace
        }
        syncPolicy = {
          automated   = { prune = true, selfHeal = true }
          syncOptions = ["CreateNamespace=true"]
        }
      }
    }
  })]

  depends_on = [helm_release.argocd]
}

# The namespace is created here (not only by Argo CD) so the public Service
# below can exist before the first sync finishes. Argo CD's CreateNamespace
# option is harmless when it already exists.
resource "kubernetes_namespace_v1" "app" {
  metadata {
    name = var.app_namespace
  }
}

locals {
  public_ips = distinct(concat([var.admin_ip], var.public_allowed_ips))
}

# --- Public address ------------------------------------------------------------
# An Azure standard load balancer with a public IP, and a DNS name Azure gives
# for free: <label>.<location>.cloudapp.azure.com. Plain HTTP, and the firewall
# rule below admits only the listed IPs. It is NOT in the manifests repo because
# that repo is public and your IP is not.
resource "kubernetes_service_v1" "public" {
  count = var.expose == "public_lb" ? 1 : 0

  metadata {
    name      = "shelter-public"
    namespace = kubernetes_namespace_v1.app.metadata[0].name
    annotations = {
      "service.beta.kubernetes.io/azure-dns-label-name" = var.public_dns_label
    }
  }

  spec {
    type                        = "LoadBalancer"
    external_traffic_policy     = "Local" # keeps the real client address
    load_balancer_source_ranges = [for ip in local.public_ips : "${ip}/32"]

    selector = {
      app = "shelter"
    }

    port {
      name        = "http"
      port        = 80
      target_port = 8080
      protocol    = "TCP"
    }
  }

  wait_for_load_balancer = true
}

# --- Internal address for the Application Gateway ---------------------------------
# A private load balancer in the node subnet with a fixed IP. The gateway in
# envs/dev points at this IP; nothing here is reachable from the Internet.
resource "kubernetes_service_v1" "internal" {
  count = var.expose == "appgw" ? 1 : 0

  metadata {
    name      = "shelter-internal"
    namespace = kubernetes_namespace_v1.app.metadata[0].name
    annotations = {
      "service.beta.kubernetes.io/azure-load-balancer-internal" = "true"
    }
  }

  spec {
    type             = "LoadBalancer"
    load_balancer_ip = var.internal_lb_ip

    selector = {
      app = "shelter"
    }

    port {
      name        = "http"
      port        = 80
      target_port = 8080
      protocol    = "TCP"
    }
  }

  wait_for_load_balancer = true
}
