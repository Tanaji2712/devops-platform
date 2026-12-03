# Provider-layer contract: identical output names in providers/kind.
output "cluster_name" { value = module.eks.cluster_name }
output "cluster_endpoint" { value = module.eks.cluster_endpoint }
output "postgres_secret_id" { value = aws_secretsmanager_secret.db.id }
output "redis_url" { value = "redis://${aws_elasticache_replication_group.redis.primary_endpoint_address}:6379" }
output "secrets_backend" { value = "aws-secretsmanager" }
