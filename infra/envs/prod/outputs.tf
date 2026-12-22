output "app_url" {
  description = "URL pública de la aplicación (HTTP hasta configurar ACM)."
  value       = module.app.app_url
}

output "ecr_repository_urls" {
  description = "Repositorios ECR donde el CD publica las imágenes."
  value       = module.app.ecr_repository_urls
}

output "ecs_cluster_name" {
  description = "Cluster ECS (aws ecs update-service --cluster)."
  value       = module.app.ecs_cluster_name
}

output "ecs_service_names" {
  description = "Servicios ECS por componente."
  value       = module.app.ecs_service_names
}

output "execution_role_arn" {
  description = "Rol de ejecución de ECS (iam:PassRole del CD)."
  value       = module.app.execution_role_arn
}

output "task_role_arns" {
  description = "Roles de tarea por servicio (iam:PassRole del CD)."
  value       = module.app.task_role_arns
}

output "log_group_names" {
  description = "Log groups de CloudWatch por servicio."
  value       = module.app.log_group_names
}

output "db_address" {
  description = "Hostname de RDS."
  value       = module.database.address
}

output "db_instance_id" {
  description = "Identificador de RDS (snapshots y restauración, spec 005)."
  value       = module.database.instance_id
}

output "db_secret_arn" {
  description = "ARN del secreto de RDS (no su valor)."
  value       = module.database.master_user_secret_arn
}

output "vpc_id" {
  description = "ID de la VPC."
  value       = module.network.vpc_id
}

output "private_subnet_ids" {
  description = "Subredes privadas (tareas puntuales de operación)."
  value       = module.network.private_subnet_ids
}
