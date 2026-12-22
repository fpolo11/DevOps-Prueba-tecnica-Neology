variable "name" {
  description = "Prefijo de nombres de los recursos (proyecto-ambiente)."
  type        = string
}

variable "vpc_id" {
  description = "ID de la VPC."
  type        = string
}

variable "allowed_security_group_id" {
  description = "Único security group con acceso a PostgreSQL (backend)."
  type        = string
}

variable "subnet_ids" {
  description = "Subredes aisladas para el subnet group de RDS."
  type        = list(string)
}

variable "db_name" {
  description = "Nombre de la base de datos de la aplicación."
  type        = string
  default     = "parking"
}

variable "master_username" {
  description = "Usuario maestro. La contraseña la genera y rota RDS en Secrets Manager."
  type        = string
  default     = "parking"
}

variable "instance_class" {
  description = "Clase de instancia de RDS."
  type        = string
}

variable "allocated_storage" {
  description = "Almacenamiento inicial en GiB."
  type        = number
  default     = 20
}

variable "max_allocated_storage" {
  description = "Límite de autoescalado del almacenamiento en GiB."
  type        = number
  default     = 100
}

variable "multi_az" {
  description = "Réplica en espera en otra zona (prod)."
  type        = bool
}

variable "backup_retention_days" {
  description = "Días de retención de backups automáticos (la spec 005 define RPO/RTO)."
  type        = number
}

variable "deletion_protection" {
  description = "Protección contra borrado y snapshot final al destruir."
  type        = bool
}
