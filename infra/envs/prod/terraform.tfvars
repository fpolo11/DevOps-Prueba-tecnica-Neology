# Valores de prod. Sin secretos: la contraseña de RDS la gestiona AWS Secrets Manager.
project     = "parking"
environment = "prod"
region      = "us-east-1"
azs         = ["us-east-1a", "us-east-1b"]

vpc_cidr              = "10.20.0.0/16"
public_subnet_cidrs   = ["10.20.0.0/24", "10.20.1.0/24"]
private_subnet_cidrs  = ["10.20.10.0/24", "10.20.11.0/24"]
isolated_subnet_cidrs = ["10.20.20.0/24", "10.20.21.0/24"]
single_nat_gateway    = false

db_instance_class        = "db.t4g.small"
db_multi_az              = true
db_backup_retention_days = 14
db_deletion_protection   = true

# Marcador: el despliegue lo sobrescribe con -var image_tag=X.Y.Z.
image_tag               = "sha-0000000"
desired_count           = 2
log_retention_days      = 30
container_insights      = true
alb_deletion_protection = true
