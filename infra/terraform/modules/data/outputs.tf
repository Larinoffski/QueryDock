output "db_address" {
  description = "Host name of the PostgreSQL instance."
  value       = aws_db_instance.this.address
}

output "db_port" {
  description = "Port of the PostgreSQL instance."
  value       = aws_db_instance.this.port
}

output "db_endpoint" {
  description = "Host and port of the PostgreSQL instance."
  value       = aws_db_instance.this.endpoint
}

output "db_master_secret_arn" {
  description = "ARN of the Secrets Manager secret RDS manages for the master user (JSON with username and password)."
  value       = aws_db_instance.this.master_user_secret[0].secret_arn
}

output "redis_endpoint" {
  description = "Primary endpoint of the Redis replication group."
  value       = aws_elasticache_replication_group.this.primary_endpoint_address
}

output "redis_port" {
  description = "Port of Redis."
  value       = aws_elasticache_replication_group.this.port
}

output "files_bucket_name" {
  description = "Name of the files bucket."
  value       = aws_s3_bucket.files.bucket
}

output "files_bucket_arn" {
  description = "ARN of the files bucket."
  value       = aws_s3_bucket.files.arn
}
