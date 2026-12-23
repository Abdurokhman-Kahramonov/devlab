import {
  to = kubernetes_config_map_v1.kitchen
  id = "tearoom/kitchen"
}

resource "kubernetes_config_map_v1" "kitchen" {
  metadata {
    name      = "kitchen"
    namespace = kubernetes_namespace_v1.tearoom.metadata[0].name
  }
  data = {
    opens = "08:00"
  }
}
