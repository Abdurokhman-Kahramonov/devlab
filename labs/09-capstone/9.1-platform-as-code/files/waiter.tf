# Who: a login for a program.
resource "kubernetes_service_account_v1" "waiter" {
  metadata {
    name      = "waiter"
    namespace = kubernetes_namespace_v1.tearoom.metadata[0].name
  }
}

# What: one "rule" block for every group of rights.
resource "kubernetes_role_v1" "waiter" {
  metadata {
    name      = "waiter"
    namespace = kubernetes_namespace_v1.tearoom.metadata[0].name
  }
  rule {
    api_groups = [""]
    resources  = ["configmaps"]
    verbs      = ["get", "list"]
  }
  rule {
    api_groups = ["apps"]
    resources  = ["deployments"]
    verbs      = ["get", "list", "patch"]
  }
}

# Who may do what: it joins the two.
resource "kubernetes_role_binding_v1" "waiter" {
  metadata {
    name      = "waiter"
    namespace = kubernetes_namespace_v1.tearoom.metadata[0].name
  }
  role_ref {
    api_group = "rbac.authorization.k8s.io"
    kind      = "Role"
    name      = kubernetes_role_v1.waiter.metadata[0].name
  }
  subject {
    kind      = "ServiceAccount"
    name      = kubernetes_service_account_v1.waiter.metadata[0].name
    namespace = kubernetes_namespace_v1.tearoom.metadata[0].name
  }
}
