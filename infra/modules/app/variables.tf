variable "name" {
  description = "Prefijo de nombres de los recursos (proyecto-ambiente)."
  type        = string
}

variable "region" {
  description = "Región AWS (configuración de logs awslogs)."
  type        = string
}

variable "vpc_id" {
  description = "ID de la VPC."
  type        = string
}

variable "public_subnet_ids" {
  description = "Subredes públicas para el ALB."
  type        = list(string)
}

variable "private_subnet_ids" {
  description = "Subredes privadas para las tareas ECS."
  type        = list(string)
}

variable "db_security_group_id" {
  description = "Security group de RDS (destino del egress 5432 del backend)."
  type        = string
}

variable "db_address" {
  description = "Hostname de RDS."
  type        = string
}

variable "db_port" {
  description = "Puerto de PostgreSQL."
  type        = number
}

variable "db_name" {
  description = "Nombre de la base de datos."
  type        = string
}

variable "db_secret_arn" {
  description = "ARN del secreto de RDS con las claves username y password."
  type        = string
}

variable "image_tag" {
  description = "Tag inmutable de las imágenes en ECR (sha-<7> o X.Y.Z)."
  type        = string
}

variable "backend_cpu" {
  description = "CPU de la tarea backend (unidades Fargate)."
  type        = number
  default     = 512
}

variable "backend_memory" {
  description = "Memoria de la tarea backend en MiB."
  type        = number
  default     = 1024
}

variable "frontend_cpu" {
  description = "CPU de la tarea frontend (unidades Fargate)."
  type        = number
  default     = 256
}

variable "frontend_memory" {
  description = "Memoria de la tarea frontend en MiB."
  type        = number
  default     = 512
}

variable "desired_count" {
  description = "Tareas por servicio."
  type        = number
}

variable "log_retention_days" {
  description = "Retención de los logs en CloudWatch."
  type        = number
}

variable "container_insights" {
  description = "Habilita Container Insights en el cluster."
  type        = bool
  default     = false
}

variable "alb_deletion_protection" {
  description = "Protección contra borrado del ALB."
  type        = bool
}

variable "ecr_keep_images" {
  description = "Imágenes que conserva la política de ciclo de vida de ECR."
  type        = number
  default     = 20
}

variable "alarm_actions" {
  description = "ARNs a notificar cuando una alarma cambia de estado (p. ej. un tema SNS). Vacío: solo estado en CloudWatch."
  type        = list(string)
  default     = []
}
