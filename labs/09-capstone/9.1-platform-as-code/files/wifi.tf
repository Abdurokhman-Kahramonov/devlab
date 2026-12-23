# A value from outside. "sensitive" hides it on the screen.
variable "wifi_password" {
  description = "For the guests of the tea room"
  type        = string
  sensitive   = true
}

resource "kubernetes_secret_v1" "wifi" {
  metadata {
    name      = "wifi"
    namespace = kubernetes_namespace_v1.tearoom.metadata[0].name
  }
  data = {
    password = var.wifi_password
  }
}

# A value for people, or for another program.
output "teas" {
  value = keys(kubernetes_config_map_v1.menu.data)
}
