resource "aws_cloudwatch_metric_alarm" "cpu" {
  alarm_name          = "${var.name}-rds-cpu"
  alarm_description   = "CPU de RDS > 80 % durante 15 minutos."
  namespace           = "AWS/RDS"
  metric_name         = "CPUUtilization"
  statistic           = "Average"
  period              = 300
  evaluation_periods  = 3
  comparison_operator = "GreaterThanThreshold"
  threshold           = 80
  alarm_actions       = var.alarm_actions
  ok_actions          = var.alarm_actions

  dimensions = { DBInstanceIdentifier = aws_db_instance.this.identifier }
}

resource "aws_cloudwatch_metric_alarm" "connections" {
  alarm_name          = "${var.name}-rds-connections"
  alarm_description   = "Conexiones a RDS por encima de lo esperado para el número de tareas (fuga o saturación del pool)."
  namespace           = "AWS/RDS"
  metric_name         = "DatabaseConnections"
  statistic           = "Maximum"
  period              = 300
  evaluation_periods  = 2
  comparison_operator = "GreaterThanThreshold"
  threshold           = var.connections_alarm_threshold
  alarm_actions       = var.alarm_actions
  ok_actions          = var.alarm_actions

  dimensions = { DBInstanceIdentifier = aws_db_instance.this.identifier }
}

resource "aws_cloudwatch_metric_alarm" "free_storage" {
  alarm_name          = "${var.name}-rds-free-storage"
  alarm_description   = "Menos de 2 GiB libres en RDS."
  namespace           = "AWS/RDS"
  metric_name         = "FreeStorageSpace"
  statistic           = "Minimum"
  period              = 300
  evaluation_periods  = 1
  comparison_operator = "LessThanThreshold"
  threshold           = 2147483648
  alarm_actions       = var.alarm_actions
  ok_actions          = var.alarm_actions

  dimensions = { DBInstanceIdentifier = aws_db_instance.this.identifier }
}
