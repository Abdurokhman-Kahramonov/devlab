# Practice: a tea room, described in code.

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

resource "kubernetes_namespace_v1" "tearoom" {
  metadata {
    name = "tearoom"
  }
}

resource "kubernetes_config_map_v1" "menu" {
  metadata {
    name      = "menu"
    namespace = kubernetes_namespace_v1.tearoom.metadata[0].name
  }
  data = {
    green-tea = "3"
    black-tea = "2"
  }
}
