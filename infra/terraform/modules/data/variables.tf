variable "name" {
  description = "Name prefix for the resources."
  type        = string
}

variable "private_subnet_ids" {
  description = "Private subnets for RDS and ElastiCache."
  type        = list(string)
}

variable "db_security_group_id" {
  description = "Security group of the database."
  type        = string
}

variable "redis_security_group_id" {
  description = "Security group of Redis."
  type        = string
}

variable "db_name" {
  description = "Name of the PostgreSQL database."
  type        = string
}

variable "db_username" {
  description = "Master user of the PostgreSQL instance."
  type        = string
}

variable "db_instance_class" {
  description = "RDS instance class."
  type        = string
  default     = "db.t4g.micro"
}

variable "db_engine_version" {
  description = "PostgreSQL engine version (major version only lets RDS pick the latest minor)."
  type        = string
  default     = "18"
}

variable "db_allocated_storage" {
  description = "Initial storage in GiB."
  type        = number
  default     = 20
}

variable "db_backup_retention_days" {
  description = "Days to keep automated backups."
  type        = number
  default     = 7
}

variable "db_multi_az" {
  description = "Run a standby in a second availability zone."
  type        = bool
  default     = false
}

variable "deletion_protection" {
  description = "Protect the database from deletion."
  type        = bool
  default     = true
}

variable "redis_engine" {
  description = "ElastiCache engine: valkey or redis."
  type        = string
  default     = "valkey"
}

variable "redis_engine_version" {
  description = "ElastiCache engine version."
  type        = string
  default     = "8.0"
}

variable "redis_node_type" {
  description = "ElastiCache node type."
  type        = string
  default     = "cache.t4g.micro"
}

variable "files_bucket_name" {
  description = "Globally unique name of the S3 bucket for app files."
  type        = string
}
