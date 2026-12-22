# Valores de dev. Sin secretos: la contraseña de RDS la gestiona AWS Secrets Manager.
project     = "parking"
environment = "dev"
region      = "us-east-1"
azs         = ["us-east-1a", "us-east-1b"]

vpc_cidr              = "10.10.0.0/16"
public_subnet_cidrs   = ["10.10.0.0/24", "10.10.1.0/24"]
private_subnet_cidrs  = ["10.10.10.0/24", "10.10.11.0/24"]
isolated_subnet_cidrs = ["10.10.20.0/24", "10.10.21.0/24"]
single_nat_gateway    = true

db_instance_class        = "db.t4g.micro"
db_multi_az              = false
db_backup_retention_days = 7
db_deletion_protection   = false

# Marcador: el despliegue lo sobrescribe con -var image_tag=sha-<7>.
image_tag               = "sha-0000000"
desired_count           = 1
log_retention_days      = 7
container_insights      = false
alb_deletion_protection = false
