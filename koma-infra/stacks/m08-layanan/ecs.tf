# Cluster, identitas task, dan layanan stabil/canary.

resource "aws_ecs_cluster" "ini" {
  name = local.awalan

  setting {
    name  = "containerInsights"
    value = "disabled"
  }
}

resource "aws_cloudwatch_log_group" "api" {
  name              = local.log_grup
  retention_in_days = 1
}

resource "aws_iam_role" "eksekusi" {
  name = "${local.awalan}-eksekusi"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect    = "Allow"
        Principal = { Service = "ecs-tasks.amazonaws.com" }
        Action    = "sts:AssumeRole"
      }
    ]
  })
}

resource "aws_iam_role_policy" "eksekusi" {
  name = "${local.awalan}-eksekusi"
  role = aws_iam_role.eksekusi.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "TokenRegistri"
        Effect   = "Allow"
        Action   = ["ecr:GetAuthorizationToken"]
        Resource = "*"
      },
      {
        Sid    = "TarikImage"
        Effect = "Allow"
        Action = [
          "ecr:BatchCheckLayerAvailability",
          "ecr:GetDownloadUrlForLayer",
          "ecr:BatchGetImage",
        ]
        Resource = data.aws_ecr_repository.api.arn
      },
      {
        Sid    = "TulisLog"
        Effect = "Allow"
        Action = [
          "logs:CreateLogStream",
          "logs:PutLogEvents",
        ]
        Resource = "${aws_cloudwatch_log_group.api.arn}:*"
      },
    ]
  })
}

resource "aws_iam_role" "api" {
  name = "${local.awalan}-api"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect    = "Allow"
        Principal = { Service = "ecs-tasks.amazonaws.com" }
        Action    = "sts:AssumeRole"
      }
    ]
  })
}

resource "aws_iam_role_policy" "api" {
  name = "${local.awalan}-api"
  role = aws_iam_role.api.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "TerbitPesanan"
        Effect   = "Allow"
        Action   = ["sns:Publish"]
        Resource = module.pesanan.topik_arn
      }
    ]
  })
}

locals {
  jalur = merge(
    {
      stabil = {
        versi  = var.versi_stabil
        digest = data.aws_ecr_image.stabil.image_digest
      }
    },
    local.canary ? {
      canary = {
        versi  = var.versi_canary
        digest = data.aws_ecr_image.canary[0].image_digest
      }
    } : {}
  )
}

resource "aws_ecs_task_definition" "api" {
  for_each = local.jalur

  family                   = "${local.awalan}-${each.key}"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = tostring(local.preset[var.ukuran].cpu)
  memory                   = tostring(local.preset[var.ukuran].memori)
  execution_role_arn       = aws_iam_role.eksekusi.arn
  task_role_arn            = aws_iam_role.api.arn

  runtime_platform {
    operating_system_family = "LINUX"
    cpu_architecture        = "X86_64"
  }

  container_definitions = jsonencode([
    {
      name                   = "api"
      image                  = "${data.aws_ecr_repository.api.repository_url}:${each.value.versi}"
      essential              = true
      readonlyRootFilesystem = true
      portMappings = [
        {
          containerPort = 8080
          protocol      = "tcp"
        }
      ]
      environment = [
        { name = "KOMA_TOPIK_ARN", value = module.pesanan.topik_arn },
        { name = "KOMA_PERAN", value = each.key },
      ]
      logConfiguration = {
        logDriver = "awslogs"
        options = {
          "awslogs-group"         = aws_cloudwatch_log_group.api.name
          "awslogs-region"        = local.region
          "awslogs-stream-prefix" = each.key
        }
      }
    }
  ])
}

resource "aws_ecs_service" "api" {
  for_each = local.jalur

  name            = "${local.awalan}-${each.key}"
  cluster         = aws_ecs_cluster.ini.id
  task_definition = aws_ecs_task_definition.api[each.key].arn
  desired_count   = 1
  launch_type     = "FARGATE"

  deployment_circuit_breaker {
    enable   = true
    rollback = true
  }

  network_configuration {
    subnets          = data.aws_subnets.bawaan.ids
    security_groups  = [aws_security_group.task.id]
    assign_public_ip = true
  }

  load_balancer {
    target_group_arn = aws_lb_target_group.api[each.key].arn
    container_name   = "api"
    container_port   = 8080
  }

  lifecycle {
    ignore_changes = [desired_count]
  }

  depends_on = [aws_lb_listener.http]
}
