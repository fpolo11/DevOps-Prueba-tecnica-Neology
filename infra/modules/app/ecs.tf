resource "aws_cloudwatch_log_group" "this" {
  for_each = local.services

  name              = "/ecs/${var.name}/${each.key}"
  retention_in_days = var.log_retention_days
}

resource "aws_ecs_cluster" "this" {
  name = var.name

  setting {
    name  = "containerInsights"
    value = var.container_insights ? "enabled" : "disabled"
  }
}

# Service Connect resuelve el nombre "backend" que usa nginx.conf, igual que en Compose.
resource "aws_service_discovery_http_namespace" "this" {
  name = "${var.name}.local"
}

locals {
  # Fargate no admite tmpfs: /tmp es un volumen efímero y la raíz del contenedor es de solo lectura.
  common_container = {
    essential              = true
    readonlyRootFilesystem = true
    stopTimeout            = 30
    mountPoints            = [{ sourceVolume = "tmp", containerPath = "/tmp", readOnly = false }]
  }

  log_configuration = {
    for svc in local.services : svc => {
      logDriver = "awslogs"
      options = {
        awslogs-group         = aws_cloudwatch_log_group.this[svc].name
        awslogs-region        = var.region
        awslogs-stream-prefix = svc
      }
    }
  }
}

resource "aws_ecs_task_definition" "backend" {
  family                   = "${var.name}-backend"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = var.backend_cpu
  memory                   = var.backend_memory
  execution_role_arn       = aws_iam_role.execution.arn
  task_role_arn            = aws_iam_role.task["backend"].arn

  runtime_platform {
    operating_system_family = "LINUX"
    cpu_architecture        = "X86_64"
  }

  volume {
    name = "tmp"
  }

  container_definitions = jsonencode([merge(local.common_container, {
    name         = "backend"
    image        = "${aws_ecr_repository.this["backend"].repository_url}:${var.image_tag}"
    portMappings = [{ name = "backend", containerPort = 8080, protocol = "tcp", appProtocol = "http" }]
    environment = [
      { name = "SPRING_PROFILES_ACTIVE", value = "postgres" },
      { name = "DB_URL", value = "jdbc:postgresql://${var.db_address}:${var.db_port}/${var.db_name}?sslmode=require" },
      { name = "FRONTEND_URL", value = "http://${aws_lb.this.dns_name}" },
    ]
    # Credenciales desde el secreto gestionado por RDS; nunca en environment.
    secrets = [
      { name = "DB_USERNAME", valueFrom = "${var.db_secret_arn}:username::" },
      { name = "DB_PASSWORD", valueFrom = "${var.db_secret_arn}:password::" },
    ]
    healthCheck = {
      command     = ["CMD", "wget", "-q", "--spider", "http://127.0.0.1:8080/actuator/health/readiness"]
      interval    = 15
      timeout     = 5
      retries     = 5
      startPeriod = 60
    }
    logConfiguration = local.log_configuration["backend"]
  })])
}

resource "aws_ecs_task_definition" "frontend" {
  family                   = "${var.name}-frontend"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = var.frontend_cpu
  memory                   = var.frontend_memory
  execution_role_arn       = aws_iam_role.execution.arn
  task_role_arn            = aws_iam_role.task["frontend"].arn

  runtime_platform {
    operating_system_family = "LINUX"
    cpu_architecture        = "X86_64"
  }

  volume {
    name = "tmp"
  }

  container_definitions = jsonencode([merge(local.common_container, {
    name         = "frontend"
    image        = "${aws_ecr_repository.this["frontend"].repository_url}:${var.image_tag}"
    portMappings = [{ name = "frontend", containerPort = 8080, protocol = "tcp", appProtocol = "http" }]
    healthCheck = {
      command     = ["CMD-SHELL", "wget -q -O /dev/null http://127.0.0.1:8080/ || exit 1"]
      interval    = 15
      timeout     = 5
      retries     = 3
      startPeriod = 15
    }
    logConfiguration = local.log_configuration["frontend"]
  })])
}

resource "aws_ecs_service" "backend" {
  name            = "backend"
  cluster         = aws_ecs_cluster.this.id
  task_definition = aws_ecs_task_definition.backend.arn
  desired_count   = var.desired_count
  launch_type     = "FARGATE"
  propagate_tags  = "SERVICE"

  network_configuration {
    subnets          = var.private_subnet_ids
    security_groups  = [aws_security_group.backend.id]
    assign_public_ip = false
  }

  deployment_circuit_breaker {
    enable   = true
    rollback = true
  }

  # El circuit breaker solo revierte si las tareas no quedan sanas. Estas alarmas revierten
  # también un despliegue con tareas sanas que devuelve 5xx o latencia alta (docs/runbook.md).
  alarms {
    enable      = true
    rollback    = true
    alarm_names = local.deployment_alarm_names
  }

  service_connect_configuration {
    enabled   = true
    namespace = aws_service_discovery_http_namespace.this.arn

    log_configuration {
      log_driver = "awslogs"
      options = {
        awslogs-group         = aws_cloudwatch_log_group.this["backend"].name
        awslogs-region        = var.region
        awslogs-stream-prefix = "service-connect"
      }
    }

    service {
      port_name      = "backend"
      discovery_name = "backend"

      client_alias {
        port     = 8080
        dns_name = "backend"
      }
    }
  }
}

resource "aws_ecs_service" "frontend" {
  name                              = "frontend"
  cluster                           = aws_ecs_cluster.this.id
  task_definition                   = aws_ecs_task_definition.frontend.arn
  desired_count                     = var.desired_count
  launch_type                       = "FARGATE"
  propagate_tags                    = "SERVICE"
  health_check_grace_period_seconds = 30

  network_configuration {
    subnets          = var.private_subnet_ids
    security_groups  = [aws_security_group.frontend.id]
    assign_public_ip = false
  }

  load_balancer {
    target_group_arn = aws_lb_target_group.frontend.arn
    container_name   = "frontend"
    container_port   = 8080
  }

  deployment_circuit_breaker {
    enable   = true
    rollback = true
  }

  # El circuit breaker solo revierte si las tareas no quedan sanas. Estas alarmas revierten
  # también un despliegue con tareas sanas que devuelve 5xx o latencia alta (docs/runbook.md).
  alarms {
    enable      = true
    rollback    = true
    alarm_names = local.deployment_alarm_names
  }

  # Solo cliente: consume el alias backend:8080.
  service_connect_configuration {
    enabled   = true
    namespace = aws_service_discovery_http_namespace.this.arn

    log_configuration {
      log_driver = "awslogs"
      options = {
        awslogs-group         = aws_cloudwatch_log_group.this["frontend"].name
        awslogs-region        = var.region
        awslogs-stream-prefix = "service-connect"
      }
    }
  }

  # nginx resuelve "backend" al arrancar: el servicio backend se crea antes.
  depends_on = [aws_lb_listener.http, aws_ecs_service.backend]
}
