output "alb_url" {
  description = "Alamat HTTP ALB layanan API Modul 08"
  value       = "http://${aws_lb.api.dns_name}"
}

output "cluster" {
  description = "Nama cluster ECS Modul 08"
  value       = aws_ecs_cluster.ini.name
}

output "versi" {
  description = "Versi aktif per jalur (stabil dan canary bila ada)"
  value       = { for k, v in local.jalur : k => v.versi }
}

output "bobot_canary" {
  description = "Persentase bobot listener ke target group canary"
  value       = var.bobot_canary
}

output "topik_arn" {
  description = "ARN topik SNS pesanan Modul 08"
  value       = module.pesanan.topik_arn
}

output "bucket_arsip" {
  description = "Nama bucket S3 arsip pesanan Modul 08"
  value       = module.pesanan.bucket
}

output "log_grup" {
  description = "Nama CloudWatch Log Group container API"
  value       = aws_cloudwatch_log_group.api.name
}
