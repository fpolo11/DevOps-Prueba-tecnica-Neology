variable "project" {
  description = "Nombre del proyecto (prefijo y tag Project)."
  type        = string
}

variable "environment" {
  description = "Ambiente (dev o prod)."
  type        = string

  validation {
    condition     = contains(["dev", "prod"], var.environment)
    error_message = "environment debe ser dev o prod."
  }
}

variable "region" {
  description = "Región AWS."
  type        = string
}

variable "azs" {
  description = "Zonas de disponibilidad."
  type        = list(string)
}

variable "vpc_cidr" {
  description = "CIDR de la VPC."
  type        = string
}

variable "public_subnet_cidrs" {
  description = "Subredes públicas (ALB y NAT)."
  type        = list(string)
}

variable "private_subnet_cidrs" {
  description = "Subredes privadas (tareas ECS)."
  type        = list(string)
}

variable "isolated_subnet_cidrs" {
  description = "Subredes aisladas (RDS)."
  type        = list(string)
}

variable "single_nat_gateway" {
  description = "Un NAT compartido (dev) o uno por zona (prod)."
  type        = bool
}

variable "db_instance_class" {
  description = "Clase de instancia de RDS."
  type        = string
}

variable "db_multi_az" {
  description = "RDS Multi-AZ."
  type        = bool
}

variable "db_backup_retention_days" {
  description = "Retención de backups automáticos de RDS."
  type        = number
}

variable "db_deletion_protection" {
  description = "Protección contra borrado y snapshot final de RDS."
  type        = bool
}

variable "image_tag" {
  description = "Tag inmutable de las imágenes (sha-<7> o X.Y.Z); el despliegue lo sobrescribe con -var."
  type        = string
}

variable "desired_count" {
  description = "Tareas por servicio ECS."
  type        = number
}

variable "log_retention_days" {
  description = "Retención de logs en CloudWatch."
  type        = number
}

variable "container_insights" {
  description = "Container Insights en el cluster ECS."
  type        = bool
}

variable "alb_deletion_protection" {
  description = "Protección contra borrado del ALB."
  type        = bool
}

variable "alarm_actions" {
  description = "ARNs a notificar desde las alarmas (p. ej. un tema SNS). Vacío: solo estado en CloudWatch."
  type        = list(string)
  default     = []
}
