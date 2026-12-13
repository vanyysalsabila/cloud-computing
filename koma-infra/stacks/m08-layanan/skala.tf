# Auto scaling layanan stabil.

resource "aws_appautoscaling_target" "stabil" {
  max_capacity       = var.skala_maks
  min_capacity       = 1
  resource_id        = "service/${aws_ecs_cluster.ini.name}/${aws_ecs_service.api["stabil"].name}"
  scalable_dimension = "ecs:service:DesiredCount"
  service_namespace  = "ecs"
}

resource "aws_appautoscaling_policy" "cpu" {
  name               = "${local.awalan}-cpu"
  policy_type        = "TargetTrackingScaling"
  resource_id        = aws_appautoscaling_target.stabil.resource_id
  scalable_dimension = aws_appautoscaling_target.stabil.scalable_dimension
  service_namespace  = aws_appautoscaling_target.stabil.service_namespace

  target_tracking_scaling_policy_configuration {
    predefined_metric_specification {
      predefined_metric_type = "ECSServiceAverageCPUUtilization"
    }

    target_value       = var.target_cpu
    scale_out_cooldown = 60
    scale_in_cooldown  = 120
  }
}
