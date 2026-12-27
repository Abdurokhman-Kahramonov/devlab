# Practice: a bakery, described in code.

terraform {
  required_providers {
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "3.6.0"
    }
  }
}

provider "kubernetes" {
  config_path = "~/.kube/config"
}

resource "kubernetes_namespace_v1" "bakery" {
  metadata {
    name = "bakery"
  }
}

resource "kubernetes_config_map_v1" "recipes" {
  metadata {
    name      = "recipes"
    namespace = kubernetes_namespace_v1.bakery.metadata[0].name
  }
  data = {
    bread = "flour, water, salt, time"
  }
}
