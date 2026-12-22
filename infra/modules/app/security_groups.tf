# Cadena de acceso: internet → ALB:80 → frontend:8080 → backend:8080 → RDS:5432 (regla en el
# módulo database). Las reglas internas referencian security groups, no CIDR.

resource "aws_security_group" "alb" {
  name        = "${var.name}-alb"
  description = "ALB publico"
  vpc_id      = var.vpc_id

  tags = { Name = "${var.name}-alb" }
}

resource "aws_security_group" "frontend" {
  name        = "${var.name}-frontend"
  description = "Tareas frontend (nginx)"
  vpc_id      = var.vpc_id

  tags = { Name = "${var.name}-frontend" }
}

resource "aws_security_group" "backend" {
  name        = "${var.name}-backend"
  description = "Tareas backend (Spring Boot)"
  vpc_id      = var.vpc_id

  tags = { Name = "${var.name}-backend" }
}

# Punto de entrada público de la aplicación. HTTPS (ACM) es requisito antes de prod.
resource "aws_vpc_security_group_ingress_rule" "alb_http" {
  security_group_id = aws_security_group.alb.id
  description       = "HTTP desde internet"
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
  cidr_ipv4         = "0.0.0.0/0"
}

resource "aws_vpc_security_group_egress_rule" "alb_to_frontend" {
  security_group_id            = aws_security_group.alb.id
  description                  = "Hacia las tareas frontend"
  ip_protocol                  = "tcp"
  from_port                    = 8080
  to_port                      = 8080
  referenced_security_group_id = aws_security_group.frontend.id
}

resource "aws_vpc_security_group_ingress_rule" "frontend_from_alb" {
  security_group_id            = aws_security_group.frontend.id
  description                  = "Desde el ALB"
  ip_protocol                  = "tcp"
  from_port                    = 8080
  to_port                      = 8080
  referenced_security_group_id = aws_security_group.alb.id
}

resource "aws_vpc_security_group_egress_rule" "frontend_to_backend" {
  security_group_id            = aws_security_group.frontend.id
  description                  = "Hacia el backend (Service Connect)"
  ip_protocol                  = "tcp"
  from_port                    = 8080
  to_port                      = 8080
  referenced_security_group_id = aws_security_group.backend.id
}

resource "aws_vpc_security_group_ingress_rule" "backend_from_frontend" {
  security_group_id            = aws_security_group.backend.id
  description                  = "Desde el frontend"
  ip_protocol                  = "tcp"
  from_port                    = 8080
  to_port                      = 8080
  referenced_security_group_id = aws_security_group.frontend.id
}

resource "aws_vpc_security_group_egress_rule" "backend_to_db" {
  security_group_id            = aws_security_group.backend.id
  description                  = "Hacia PostgreSQL"
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
  referenced_security_group_id = var.db_security_group_id
}

# Salida 443 por NAT hacia ECR, CloudWatch Logs y Secrets Manager (APIs públicas de AWS).
# Endurecimiento de prod documentado: VPC interface endpoints y egress solo a sus prefijos.
#trivy:ignore:AWS-0104
resource "aws_vpc_security_group_egress_rule" "tasks_https" {
  for_each = {
    frontend = aws_security_group.frontend.id
    backend  = aws_security_group.backend.id
  }

  security_group_id = each.value
  description       = "HTTPS hacia APIs de AWS"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = "0.0.0.0/0"
}
