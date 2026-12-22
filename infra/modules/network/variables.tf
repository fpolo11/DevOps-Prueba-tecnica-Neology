variable "name" {
  description = "Prefijo de nombres de los recursos (proyecto-ambiente)."
  type        = string
}

variable "region" {
  description = "Región AWS; se usa para el nombre del servicio del endpoint S3."
  type        = string
}

variable "vpc_cidr" {
  description = "Bloque CIDR de la VPC."
  type        = string
}

variable "azs" {
  description = "Zonas de disponibilidad (declaradas para planificar sin consultar la API)."
  type        = list(string)

  validation {
    condition     = length(var.azs) >= 2
    error_message = "Se requieren al menos dos zonas de disponibilidad."
  }
}

variable "public_subnet_cidrs" {
  description = "Subredes públicas (solo ALB y NAT), una por zona."
  type        = list(string)
}

variable "private_subnet_cidrs" {
  description = "Subredes privadas (tareas ECS, salida por NAT), una por zona."
  type        = list(string)
}

variable "isolated_subnet_cidrs" {
  description = "Subredes aisladas (RDS, sin ruta a internet), una por zona."
  type        = list(string)
}

variable "single_nat_gateway" {
  description = "true: un NAT compartido (ahorro en dev). false: un NAT por zona (prod)."
  type        = bool
}
