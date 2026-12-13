# Satu alamat untuk dua versi.

resource "aws_security_group" "alb" {
  name        = "${local.awalan}-alb"
  description = "SG ALB Modul 08 dari IP praktikan ke task port 8080"
  vpc_id      = data.aws_vpc.bawaan.id
}

resource "aws_security_group" "task" {
  name        = "${local.awalan}-task"
  description = "SG task ECS Modul 08 hanya menerima port 8080 dari ALB"
  vpc_id      = data.aws_vpc.bawaan.id
}

resource "aws_vpc_security_group_ingress_rule" "alb_http" {
  security_group_id = aws_security_group.alb.id
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
  cidr_ipv4         = var.cidr_saya
}

resource "aws_vpc_security_group_egress_rule" "alb_ke_task" {
  security_group_id            = aws_security_group.alb.id
  ip_protocol                  = "tcp"
  from_port                    = 8080
  to_port                      = 8080
  referenced_security_group_id = aws_security_group.task.id
}

resource "aws_vpc_security_group_ingress_rule" "task_dari_alb" {
  security_group_id            = aws_security_group.task.id
  ip_protocol                  = "tcp"
  from_port                    = 8080
  to_port                      = 8080
  referenced_security_group_id = aws_security_group.alb.id
}

resource "aws_vpc_security_group_egress_rule" "task_keluar" {
  security_group_id = aws_security_group.task.id
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = "0.0.0.0/0"
}

resource "aws_lb" "api" {
  name               = local.awalan
  internal           = false
  load_balancer_type = "application"
  security_groups    = [aws_security_group.alb.id]
  subnets            = data.aws_subnets.bawaan.ids
}

resource "aws_lb_target_group" "api" {
  for_each = local.jalur

  name                 = "${local.awalan}-${each.key}"
  port                 = 8080
  protocol             = "HTTP"
  target_type          = "ip"
  vpc_id               = data.aws_vpc.bawaan.id
  deregistration_delay = 15

  health_check {
    path                = "/health"
    interval            = 15
    timeout             = 5
    healthy_threshold   = 2
    unhealthy_threshold = 3
    matcher             = "200"
  }

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.api.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type = "forward"

    forward {
      dynamic "target_group" {
        for_each = { for k, v in local.jalur : k => v if k == "stabil" || var.bobot_canary > 0 }
        content {
          arn    = aws_lb_target_group.api[target_group.key].arn
          weight = target_group.key == "canary" ? var.bobot_canary : 100 - var.bobot_canary
        }
      }
    }
  }
}
