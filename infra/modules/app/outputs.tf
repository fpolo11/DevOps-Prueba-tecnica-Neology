output "alb_dns_name" {
  description = "DNS público del ALB."
  value       = aws_lb.this.dns_name
}

output "app_url" {
  description = "URL de la aplicación (HTTP hasta configurar ACM)."
  value       = "http://${aws_lb.this.dns_name}"
}

output "ecr_repository_urls" {
  description = "URLs de los repositorios ECR por servicio."
  value       = { for svc, repo in aws_ecr_repository.this : svc => repo.repository_url }
}

output "ecs_cluster_name" {
  description = "Nombre del cluster ECS."
  value       = aws_ecs_cluster.this.name
}

output "ecs_service_names" {
  description = "Servicios ECS por componente."
  value       = { backend = aws_ecs_service.backend.name, frontend = aws_ecs_service.frontend.name }
}

output "execution_role_arn" {
  description = "Rol de ejecución de ECS (iam:PassRole del CD)."
  value       = aws_iam_role.execution.arn
}

output "task_role_arns" {
  description = "Roles de tarea por servicio (iam:PassRole del CD)."
  value       = { for svc, role in aws_iam_role.task : svc => role.arn }
}

output "log_group_names" {
  description = "Log groups de CloudWatch por servicio."
  value       = { for svc, group in aws_cloudwatch_log_group.this : svc => group.name }
}

output "backend_security_group_id" {
  description = "Security group del backend (origen permitido en RDS)."
  value       = aws_security_group.backend.id
}
