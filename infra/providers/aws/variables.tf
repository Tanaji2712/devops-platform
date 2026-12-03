variable "region" { type = string }
variable "env" { type = string }
variable "tenant" {
  type        = string
  description = "'shared' or a dedicated tenant slug"
}
variable "vpc_cidr" {
  type    = string
  default = "10.0.0.0/16"
}
variable "k8s_version" {
  type    = string
  default = "1.31"
}
variable "db_instance_class" {
  type    = string
  default = "db.r6g.large"
}
variable "db_storage_gb" {
  type    = number
  default = 200
}
variable "db_multi_az" {
  type    = bool
  default = true
}
variable "redis_node_type" {
  type    = string
  default = "cache.r6g.large"
}
