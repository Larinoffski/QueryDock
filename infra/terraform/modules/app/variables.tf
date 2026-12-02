variable "name" {
  description = "Name prefix for the resources."
  type        = string
}

variable "region" {
  description = "AWS region (for the log driver)."
  type        = string
}

variable "vpc_id" {
  description = "VPC id."
  type        = string
}

variable "public_subnet_ids" {
  description = "Public subnets for the load balancer."
  type        = list(string)
}

variable "private_subnet_ids" {
  description = "Private subnets for the tasks."
  type        = list(string)
}

variable "alb_security_group_id" {
  description = "Security group of the load balancer."
  type        = string
}

variable "app_security_group_id" {
  description = "Security group of the tasks."
  type        = string
}

variable "certificate_arn" {
  description = "ARN of the ACM certificate for the HTTPS listener."
  type        = string
}

variable "image_tag" {
  description = "Tag of the app image in the ECR repository."
  type        = string
  default     = "latest"
}

variable "environment" {
  description = "Non-secret environment variables of the containers."
  type        = map(string)
}

variable "secrets" {
  description = "Container secrets: environment variable name => Secrets Manager ARN (a JSON key may be appended as arn:key::)."
  type        = map(string)
}

variable "files_bucket_arn" {
  description = "ARN of the S3 bucket the tasks may read and write."
  type        = string
}

variable "container_port" {
  description = "Port Puma listens on."
  type        = number
  default     = 3000
}

variable "cpu_architecture" {
  description = "CPU architecture of the image: X86_64 or ARM64."
  type        = string
  default     = "X86_64"
}

variable "web_cpu" {
  description = "CPU units of a web task."
  type        = number
}

variable "web_memory" {
  description = "Memory of a web task in MiB."
  type        = number
}

variable "web_desired_count" {
  description = "Number of web tasks."
  type        = number
}

variable "web_max_count" {
  description = "Maximum number of web tasks for autoscaling."
  type        = number
}

variable "worker_cpu" {
  description = "CPU units of a worker task."
  type        = number
}

variable "worker_memory" {
  description = "Memory of a worker task in MiB."
  type        = number
}

variable "worker_desired_count" {
  description = "Number of worker tasks."
  type        = number
}

variable "log_retention_days" {
  description = "Retention of the CloudWatch log groups in days."
  type        = number
}
