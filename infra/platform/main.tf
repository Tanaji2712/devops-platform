# PLATFORM LAYER: cloud-agnostic. Consumes only a kubeconfig; knows nothing about AWS or kind.
# Installs: Argo CD (GitOps pull), Argo Rollouts (canary), KEDA (queue-depth scaling),
# kube-prometheus-stack (metrics for rollout gates + SLOs), PgBouncer is per-app in the Helm chart.

terraform {
  required_version = ">= 1.6"
  required_providers {
    helm = { source = "hashicorp/helm", version = "~> 2.14" }
  }
}

variable "kubeconfig_path" { type = string }

provider "helm" {
  kubernetes {
    config_path = var.kubeconfig_path
  }
}

locals {
  releases = {
    argocd = {
      ns = "argocd", repo = "https://argoproj.github.io/argo-helm", chart = "argo-cd"
    }
    rollouts = {
      ns = "argo-rollouts", repo = "https://argoproj.github.io/argo-helm", chart = "argo-rollouts"
    }
    keda = {
      ns = "keda", repo = "https://kedacore.github.io/charts", chart = "keda"
    }
    monitoring = {
      ns = "monitoring", repo = "https://prometheus-community.github.io/helm-charts", chart = "kube-prometheus-stack"
    }
  }
}

resource "helm_release" "this" {
  for_each         = local.releases
  name             = each.key
  namespace        = each.value.ns
  create_namespace = true
  repository       = each.value.repo
  chart            = each.value.chart
  timeout          = 900

  # Let Prometheus pick up ServiceMonitors from any namespace (per-tenant scraping).
  dynamic "set" {
    for_each = each.key == "monitoring" ? {
      "prometheus.prometheusSpec.serviceMonitorSelectorNilUsesHelmValues" = "false"
      "prometheus.prometheusSpec.podMonitorSelectorNilUsesHelmValues"     = "false"
    } : {}
    content {
      name  = set.key
      value = set.value
    }
  }
}
