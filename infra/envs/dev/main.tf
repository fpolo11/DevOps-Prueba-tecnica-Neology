locals {
  name = "${var.project}-${var.environment}"
  # Pool Hikari de 10 conexiones por tarea, x2 durante un despliegue rolling al 200 %.
  db_connections_alarm_threshold = var.desired_count * 10 * 2
}

module "network" {
  source = "../../modules/network"

  name                  = local.name
  region                = var.region
  vpc_cidr              = var.vpc_cidr
  azs                   = var.azs
  public_subnet_cidrs   = var.public_subnet_cidrs
  private_subnet_cidrs  = var.private_subnet_cidrs
  isolated_subnet_cidrs = var.isolated_subnet_cidrs
  single_nat_gateway    = var.single_nat_gateway
}

module "database" {
  source = "../../modules/database"

  name                      = local.name
  vpc_id                    = module.network.vpc_id
  subnet_ids                = module.network.isolated_subnet_ids
  allowed_security_group_id = module.app.backend_security_group_id
  instance_class            = var.db_instance_class
  multi_az                  = var.db_multi_az
  backup_retention_days     = var.db_backup_retention_days
  deletion_protection       = var.db_deletion_protection

  connections_alarm_threshold = local.db_connections_alarm_threshold
  alarm_actions               = var.alarm_actions
}

module "app" {
  source = "../../modules/app"

  name                    = local.name
  region                  = var.region
  vpc_id                  = module.network.vpc_id
  public_subnet_ids       = module.network.public_subnet_ids
  private_subnet_ids      = module.network.private_subnet_ids
  db_security_group_id    = module.database.security_group_id
  db_address              = module.database.address
  db_port                 = module.database.port
  db_name                 = module.database.db_name
  db_secret_arn           = module.database.master_user_secret_arn
  image_tag               = var.image_tag
  desired_count           = var.desired_count
  log_retention_days      = var.log_retention_days
  container_insights      = var.container_insights
  alb_deletion_protection = var.alb_deletion_protection
  alarm_actions           = var.alarm_actions
}
