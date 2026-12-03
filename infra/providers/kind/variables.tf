variable "cluster_name" {
  type    = string
  default = "platform-local"
}
variable "db_password" {
  type      = string
  sensitive = true
  default   = "local-dev-only" # local kind only; AWS layer generates and stores in Secrets Manager
}
