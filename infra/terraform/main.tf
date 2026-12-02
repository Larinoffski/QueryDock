locals {
  name = "${var.project}-${var.environment}"

  # Secrets Manager entries injected into the containers as secrets (name in the container => ARN).
  # DB_PASSWORD points at the "password" key of the secret RDS manages for the master user.
  app_secrets = merge(
    {
      SECRET_KEY_BASE       = var.secret_arns.secret_key_base
      STRIPE_API_KEY        = var.secret_arns.stripe_api_key
      STRIPE_WEBHOOK_SECRET = var.secret_arns.stripe_webhook_secret
      DB_PASSWORD           = "${module.data.db_master_secret_arn}:password::"
    },
    var.extra_secret_arns,
  )

  # Non-secret configuration: the names and defaults come from envs/production.env.
  app_environment = merge(
    var.app_environment,
    {
      APP_HOSTS = var.app_hosts
      DB_HOST   = module.data.db_address
      DB_PORT   = tostring(module.data.db_port)
      DB_NAME   = var.db_name
      DB_USER   = var.db_username
      REDIS_URL = "rediss://${module.data.redis_endpoint}:${module.data.redis_port}/0"
    },
  )
}

module "network" {
  source = "./modules/network"

  name     = local.name
  vpc_cidr = var.vpc_cidr
}

module "data" {
  source = "./modules/data"

  name                    = local.name
  private_subnet_ids      = module.network.private_subnet_ids
  db_security_group_id    = module.network.db_security_group_id
  redis_security_group_id = module.network.redis_security_group_id
  db_name                 = var.db_name
  db_username             = var.db_username
  db_instance_class       = var.db_instance_class
  db_allocated_storage    = var.db_allocated_storage
  db_multi_az             = var.db_multi_az
  deletion_protection     = var.deletion_protection
  redis_engine            = var.redis_engine
  redis_node_type         = var.redis_node_type
  files_bucket_name       = var.files_bucket_name
}

module "app" {
  source = "./modules/app"

  name                  = local.name
  region                = var.region
  vpc_id                = module.network.vpc_id
  public_subnet_ids     = module.network.public_subnet_ids
  private_subnet_ids    = module.network.private_subnet_ids
  alb_security_group_id = module.network.alb_security_group_id
  app_security_group_id = module.network.app_security_group_id
  certificate_arn       = var.certificate_arn
  image_tag             = var.image_tag
  environment           = local.app_environment
  secrets               = local.app_secrets
  files_bucket_arn      = module.data.files_bucket_arn
  web_cpu               = var.web_cpu
  web_memory            = var.web_memory
  web_desired_count     = var.web_desired_count
  web_max_count         = var.web_max_count
  worker_cpu            = var.worker_cpu
  worker_memory         = var.worker_memory
  worker_desired_count  = var.worker_desired_count
  log_retention_days    = var.log_retention_days
}
