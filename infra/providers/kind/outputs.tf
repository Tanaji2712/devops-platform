# Same names as providers/aws/outputs.tf
output "cluster_name" { value = kind_cluster.this.name }
output "cluster_endpoint" { value = kind_cluster.this.endpoint }
output "kubeconfig_path" { value = kind_cluster.this.kubeconfig_path }
output "postgres_url" {
  value     = "postgres://app:${var.db_password}@postgres-postgresql.data.svc:5432/app"
  sensitive = true
}
output "redis_url" { value = "redis://redis-master.data.svc:6379" }
output "secrets_backend" { value = "kubernetes-secret" }
