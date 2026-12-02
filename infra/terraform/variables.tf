variable "project" {
  description = "Project name, used as a prefix for resource names."
  type        = string
  default     = "querydock"
}

variable "environment" {
  description = "Environment name (production, staging)."
  type        = string
  default     = "production"
}

variable "region" {
  description = "AWS region."
  type        = string
  default     = "eu-west-1"
}

variable "vpc_cidr" {
  description = "CIDR block of the VPC."
  type        = string
  default     = "10.20.0.0/16"
}

variable "certificate_arn" {
  description = "ARN of an ACM certificate (in the same region) for the HTTPS listener of the load balancer."
  type        = string
}

variable "app_hosts" {
  description = "Value of APP_HOSTS: the host names the app answers to (comma separated)."
  type        = string
  default     = "querydock.example.com"
}

variable "image_tag" {
  description = "Tag of the app image in the ECR repository that the task definitions run."
  type        = string
  default     = "latest"
}

variable "secret_arns" {
  description = "ARNs of Secrets Manager secrets (plain-string secrets) for the app. The secrets are created outside Terraform so that their values never enter code or state."
  type = object({
    secret_key_base       = string
    stripe_api_key        = string
    stripe_webhook_secret = string
  })
}

variable "extra_secret_arns" {
  description = "More secrets for the containers: environment variable name => Secrets Manager ARN."
  type        = map(string)
  default     = {}
}

variable "app_environment" {
  description = "Non-secret environment of the containers (see envs/production.env). APP_HOSTS, DB_*, and REDIS_URL are set by Terraform and override entries here."
  type        = map(string)
  default = {
    DEPLOY_ENV                        = "production"
    RAILS_ENV                         = "production"
    PORT                              = "3000"
    STRIPE_API_BASE                   = "https://api.stripe.com"
    API_RATE_LIMIT                    = "60"
    API_RATE_WINDOW_SECONDS           = "60"
    API_ORG_RATE_LIMIT                = "300"
    API_IP_RATE_LIMIT                 = "600"
    API_IP_RATE_WINDOW_SECONDS        = "60"
    STRIPE_PRICE_PRO_BASE             = "price_replace_me"
    STRIPE_PRICE_PRO_METERED          = "price_replace_me"
    STRIPE_METER_EVENT_NAME           = "querydock_searches"
    STRIPE_PAST_DUE_GRACE_DAYS        = "7"
    SSO_ALLOW_INTERNAL_METADATA_HOSTS = "false"
  }
}

variable "db_name" {
  description = "Name of the PostgreSQL database."
  type        = string
  default     = "querydock_production"
}

variable "db_username" {
  description = "Master user of the PostgreSQL instance (its password is generated and kept in Secrets Manager by RDS)."
  type        = string
  default     = "querydock"
}

variable "db_instance_class" {
  description = "RDS instance class."
  type        = string
  default     = "db.t4g.micro"
}

variable "db_allocated_storage" {
  description = "Initial RDS storage in GiB."
  type        = number
  default     = 20
}

variable "db_multi_az" {
  description = "Run a standby RDS instance in a second availability zone."
  type        = bool
  default     = false
}

variable "deletion_protection" {
  description = "Protect the RDS instance from deletion."
  type        = bool
  default     = true
}

variable "redis_engine" {
  description = "ElastiCache engine: valkey or redis."
  type        = string
  default     = "valkey"

  validation {
    condition     = contains(["valkey", "redis"], var.redis_engine)
    error_message = "redis_engine must be valkey or redis."
  }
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

variable "web_cpu" {
  description = "CPU units of a web task (1024 = 1 vCPU)."
  type        = number
  default     = 512
}

variable "web_memory" {
  description = "Memory of a web task in MiB."
  type        = number
  default     = 1024
}

variable "web_desired_count" {
  description = "Number of web tasks."
  type        = number
  default     = 2
}

variable "web_max_count" {
  description = "Maximum number of web tasks for the CPU target-tracking policy."
  type        = number
  default     = 4
}

variable "worker_cpu" {
  description = "CPU units of a worker task."
  type        = number
  default     = 256
}

variable "worker_memory" {
  description = "Memory of a worker task in MiB."
  type        = number
  default     = 512
}

variable "worker_desired_count" {
  description = "Number of worker (Sidekiq) tasks."
  type        = number
  default     = 1
}

variable "log_retention_days" {
  description = "Retention of CloudWatch log groups in days."
  type        = number
  default     = 30
}
