output "public_url" {
  description = "Where the app is reachable."
  value = (
    var.expose == "public_lb" ? "http://${var.public_dns_label}.${var.location}.cloudapp.azure.com (plain HTTP)" :
    var.expose == "appgw" ? "see the app_url output of envs/dev (HTTPS through the Application Gateway)" :
    "disabled: use kubectl port-forward"
  )
}

output "public_ip" {
  value = var.expose == "public_lb" ? try(kubernetes_service_v1.public[0].status[0].load_balancer[0].ingress[0].ip, "pending") : null
}

output "internal_ip" {
  description = "Private IP the Application Gateway sends traffic to."
  value       = var.expose == "appgw" ? try(kubernetes_service_v1.internal[0].status[0].load_balancer[0].ingress[0].ip, "pending") : null
}

output "allowed_ips" {
  value = var.expose == "public_lb" ? local.public_ips : []
}

output "argocd_ui" {
  value = "kubectl port-forward svc/argocd-server -n argocd 8080:80   then http://localhost:8080"
}
