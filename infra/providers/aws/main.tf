# PROVIDER LAYER (AWS target). Status: VALIDATE-ONLY (not applied; no AWS account used).
#
# Contract exposed to upper layers (same outputs as providers/kind):
#   kubeconfig_path / cluster_endpoint, postgres_url, redis_url, secrets_backend
# Anything above this layer must not import aws_* resources.

terraform {
  required_version = ">= 1.6"
  required_providers {
    aws    = { source = "hashicorp/aws", version = "~> 5.60" }
    random = { source = "hashicorp/random", version = "~> 3.6" }
  }
  # Remote state: bucket + lock table are created by scripts/bootstrap.sh (chicken-and-egg).
  backend "s3" {}
}

provider "aws" {
  region = var.region
  default_tags {
    tags = { project = "platform", env = var.env, tenant = var.tenant, managed_by = "terraform" }
  }
}

data "aws_availability_zones" "az" {}

module "vpc" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "~> 5.13"

  name = "${var.tenant}-${var.env}"
  cidr = var.vpc_cidr
  azs  = slice(data.aws_availability_zones.az.names, 0, 3)

  private_subnets  = [for i in range(3) : cidrsubnet(var.vpc_cidr, 4, i)]
  public_subnets   = [for i in range(3) : cidrsubnet(var.vpc_cidr, 8, 200 + i)]
  database_subnets = [for i in range(3) : cidrsubnet(var.vpc_cidr, 8, 220 + i)]

  enable_nat_gateway     = true
  single_nat_gateway     = var.env != "prod" # cost: one NAT outside prod
  one_nat_gateway_per_az = var.env == "prod"
}

module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "~> 20.24"

  cluster_name    = "${var.tenant}-${var.env}"
  cluster_version = var.k8s_version
  vpc_id          = module.vpc.vpc_id
  subnet_ids      = module.vpc.private_subnets

  # Small fixed node group for system pods + Karpenter controller; workload nodes come from Karpenter.
  eks_managed_node_groups = {
    system = {
      instance_types = ["m6i.large"]
      min_size       = 2
      max_size       = 3
      desired_size   = 2
    }
  }
  enable_cluster_creator_admin_permissions = true
}

resource "aws_security_group" "data" {
  name_prefix = "${var.tenant}-${var.env}-data-"
  vpc_id      = module.vpc.vpc_id
  ingress {
    description     = "postgres from nodes"
    from_port       = 5432
    to_port         = 5432
    protocol        = "tcp"
    security_groups = [module.eks.node_security_group_id]
  }
  ingress {
    description     = "redis from nodes"
    from_port       = 6379
    to_port         = 6379
    protocol        = "tcp"
    security_groups = [module.eks.node_security_group_id]
  }
}

resource "random_password" "db" {
  length  = 32
  special = false
}

resource "aws_db_subnet_group" "this" {
  name       = "${var.tenant}-${var.env}"
  subnet_ids = module.vpc.database_subnets
}

resource "aws_db_instance" "pg" {
  identifier                 = "${var.tenant}-${var.env}"
  engine                     = "postgres"
  engine_version             = "16"
  instance_class             = var.db_instance_class
  allocated_storage          = var.db_storage_gb
  max_allocated_storage      = var.db_storage_gb * 4
  storage_encrypted          = true
  multi_az                   = var.db_multi_az
  db_subnet_group_name       = aws_db_subnet_group.this.name
  vpc_security_group_ids     = [aws_security_group.data.id]
  username                   = "app"
  password                   = random_password.db.result
  backup_retention_period    = var.env == "prod" ? 14 : 3
  deletion_protection        = var.env == "prod"
  skip_final_snapshot        = var.env != "prod"
  auto_minor_version_upgrade = true
}

resource "aws_elasticache_subnet_group" "this" {
  name       = "${var.tenant}-${var.env}"
  subnet_ids = module.vpc.database_subnets
}

resource "aws_elasticache_replication_group" "redis" {
  replication_group_id       = "${var.tenant}-${var.env}"
  description                = "queue + cache"
  engine                     = "redis"
  node_type                  = var.redis_node_type
  num_cache_clusters         = var.env == "prod" ? 2 : 1
  automatic_failover_enabled = var.env == "prod"
  subnet_group_name          = aws_elasticache_subnet_group.this.name
  security_group_ids         = [aws_security_group.data.id]
  at_rest_encryption_enabled = true
  transit_encryption_enabled = false # app contract is plain redis://; see risks in architecture doc
}

resource "aws_secretsmanager_secret" "db" {
  name = "${var.tenant}/${var.env}/postgres"
}

resource "aws_secretsmanager_secret_version" "db" {
  secret_id     = aws_secretsmanager_secret.db.id
  secret_string = jsonencode({ url = "postgres://app:${random_password.db.result}@${aws_db_instance.pg.address}:5432/app" })
}
