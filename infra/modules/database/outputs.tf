output "address" {
  description = "Hostname de RDS (sin puerto)."
  value       = aws_db_instance.this.address
}

output "port" {
  description = "Puerto de PostgreSQL."
  value       = aws_db_instance.this.port
}

output "db_name" {
  description = "Nombre de la base de datos."
  value       = aws_db_instance.this.db_name
}

output "master_user_secret_arn" {
  description = "ARN del secreto gestionado por RDS (no su valor)."
  value       = aws_db_instance.this.master_user_secret[0].secret_arn
}

output "security_group_id" {
  description = "Security group de RDS."
  value       = aws_security_group.this.id
}

output "instance_id" {
  description = "Identificador de la instancia RDS."
  value       = aws_db_instance.this.identifier
}
