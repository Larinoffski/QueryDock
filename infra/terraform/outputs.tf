output "alb_dns_name" {
  description = "DNS name of the load balancer (point the app host name at it)."
  value       = module.app.alb_dns_name
}

output "ecr_repository_url" {
  description = "URL of the ECR repository to push the app image to."
  value       = module.app.ecr_repository_url
}

output "rds_endpoint" {
  description = "Address and port of the PostgreSQL instance."
  value       = module.data.db_endpoint
}

output "redis_endpoint" {
  description = "Primary endpoint of the Redis (Valkey) replication group."
  value       = module.data.redis_endpoint
}

output "files_bucket_name" {
  description = "Name of the S3 bucket for app files."
  value       = module.data.files_bucket_name
}

output "migrate_task_definition" {
  description = "Task definition family of the one-off migration task (bin/rails db:prepare)."
  value       = module.app.migrate_task_definition_family
}

output "ecs_cluster_name" {
  description = "Name of the ECS cluster."
  value       = module.app.cluster_name
}

output "private_subnet_ids" {
  description = "Private subnet ids (for running the migration task)."
  value       = module.network.private_subnet_ids
}

output "app_security_group_id" {
  description = "Security group of the app tasks (for running the migration task)."
  value       = module.network.app_security_group_id
}
