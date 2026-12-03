# PROVIDER LAYER (local target: kind). Status: intended to be RUN locally.
# Same output contract as providers/aws so the platform layer is unchanged.
# kind creates the cluster; Postgres and Redis run in-cluster (stand-ins for RDS/ElastiCache).

terraform {
  required_version = ">= 1.6"
  required_providers {
    kind = { source = "tehcyx/kind", version = "~> 0.6" }
    helm = { source = "hashicorp/helm", version = "~> 2.14" }
  }
}

resource "kind_cluster" "this" {
  name            = var.cluster_name
  wait_for_ready  = true
  kubeconfig_path = pathexpand("~/.kube/${var.cluster_name}.config")

  kind_config {
    kind        = "Cluster"
    api_version = "kind.x-k8s.io/v1alpha4"

    node {
      role = "control-plane"
      extra_port_mappings {
        container_port = 80
        host_port      = 8080
      }
    }
    node { role = "worker" }
    node { role = "worker" }
    node { role = "worker" }
  }
}

provider "helm" {
  kubernetes {
    config_path = kind_cluster.this.kubeconfig_path
  }
}

# In-cluster stand-ins for managed data services.
resource "helm_release" "postgres" {
  name             = "postgres"
  namespace        = "data"
  create_namespace = true
  repository       = "oci://registry-1.docker.io/bitnamicharts"
  chart            = "postgresql"
  set {
    name  = "auth.username"
    value = "app"
  }
  set {
    name  = "auth.password"
    value = var.db_password
  }
  set {
    name  = "auth.database"
    value = "app"
  }
  depends_on = [kind_cluster.this]
}

resource "helm_release" "redis" {
  name             = "redis"
  namespace        = "data"
  create_namespace = true
  repository       = "oci://registry-1.docker.io/bitnamicharts"
  chart            = "redis"
  set {
    name  = "architecture"
    value = "standalone"
  }
  set {
    name  = "auth.enabled"
    value = "false"
  }
  depends_on = [kind_cluster.this]
}
