resource "aws_ecs_cluster" "main" {
  name = var.name
  tags = local.tags
}

resource "aws_cloudwatch_log_group" "service" {
  for_each          = toset(["engine", "console", "render"])
  name              = "/ecs/${var.name}/${each.key}"
  retention_in_days = 30
  tags              = local.tags
}

locals {
  engine_environment = merge(module.contract.engine_env, {
    SCHEDULER_AUTH_MODE    = "shared-secret"
    RENDER_DISPATCH        = "pull"
    RUN_MIGRATIONS_ON_BOOT = "true"
    STORAGE_DRIVER         = "s3"
    STORAGE_BUCKET         = local.bucket
    STORAGE_S3_REGION      = local.region
    REDIS_HOST             = local.redis_host
    REDIS_PORT             = tostring(local.redis_port)
    REDIS_TLS              = tostring(local.redis_tls)
  })

  console_environment = {
    NEXT_PUBLIC_API_URL = "${module.contract.api_url}/v1"
  }

  render_environment = {
    RENDER_MODE        = "worker"
    ENGINE_URL         = module.contract.api_url
    RENDER_CONCURRENCY = "2"
  }

  engine_secrets = [for k in sort(keys(local.secret_arns)) : { name = k, valueFrom = local.secret_arns[k] }]
  render_secrets = [{ name = "SCHEDULER_SHARED_SECRET", valueFrom = local.secret_arns["SCHEDULER_SHARED_SECRET"] }]

  # The image starts through datadog-init; without Datadog the engine binary is started directly.
  engine_command = { for k, v in { entryPoint = ["/cuelearn"], command = [] } : k => v if !var.datadog_enabled }

  container_defs = {
    engine = merge({
      name         = "engine"
      image        = module.contract.engine_image
      essential    = true
      portMappings = [{ containerPort = 8080, protocol = "tcp" }]
      environment  = [for k in sort(keys(local.engine_environment)) : { name = k, value = local.engine_environment[k] }]
      secrets      = local.engine_secrets
      healthCheck = {
        command     = ["CMD", "/cuelearn", "healthcheck"]
        interval    = 10
        timeout     = 6
        retries     = 6
        startPeriod = 60
      }
    }, local.engine_command)
    console = {
      name         = "console"
      image        = module.contract.client_image
      essential    = true
      portMappings = [{ containerPort = 8080, protocol = "tcp" }]
      environment  = [for k in sort(keys(local.console_environment)) : { name = k, value = local.console_environment[k] }]
    }
    render = {
      name        = "render"
      image       = module.contract.render_image
      essential   = true
      environment = [for k in sort(keys(local.render_environment)) : { name = k, value = local.render_environment[k] }]
      secrets     = local.render_secrets
    }
  }
}

# Fargate sizes: engine 1 vCPU with 2 GiB (the smallest memory Fargate offers at 1 vCPU), console 0.5 vCPU, render 4 vCPU with 8 GiB.
resource "aws_ecs_task_definition" "service" {
  for_each = {
    engine  = { cpu = 1024, memory = 2048, task_role = aws_iam_role.engine.arn }
    console = { cpu = 512, memory = 1024, task_role = null }
    render  = { cpu = 4096, memory = 8192, task_role = aws_iam_role.render.arn }
  }

  family                   = "${var.name}-${each.key}"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = each.value.cpu
  memory                   = each.value.memory
  execution_role_arn       = aws_iam_role.execution[each.key].arn
  task_role_arn            = each.value.task_role
  tags                     = local.tags

  runtime_platform {
    operating_system_family = "LINUX"
    cpu_architecture        = "X86_64"
  }

  container_definitions = jsonencode([merge(local.container_defs[each.key], {
    logConfiguration = {
      logDriver = "awslogs"
      options = {
        "awslogs-group"         = aws_cloudwatch_log_group.service[each.key].name
        "awslogs-region"        = local.region
        "awslogs-stream-prefix" = each.key
      }
    }
  })])

  depends_on = [aws_secretsmanager_secret_version.main]
}

resource "aws_ecs_service" "engine" {
  name                              = "${var.name}-engine"
  cluster                           = aws_ecs_cluster.main.id
  task_definition                   = aws_ecs_task_definition.service["engine"].arn
  desired_count                     = var.engine_count
  launch_type                       = "FARGATE"
  health_check_grace_period_seconds = 300
  tags                              = local.tags

  network_configuration {
    subnets         = local.private_subnets
    security_groups = [aws_security_group.tasks.id]
  }

  load_balancer {
    target_group_arn = aws_lb_target_group.engine.arn
    container_name   = "engine"
    container_port   = 8080
  }

  depends_on = [aws_lb_listener_rule.pre_https_engine, aws_lb_listener_rule.engine, aws_db_instance.main, aws_elasticache_replication_group.main]
}

resource "aws_ecs_service" "console" {
  name                              = "${var.name}-console"
  cluster                           = aws_ecs_cluster.main.id
  task_definition                   = aws_ecs_task_definition.service["console"].arn
  desired_count                     = var.console_count
  launch_type                       = "FARGATE"
  health_check_grace_period_seconds = 60
  tags                              = local.tags

  network_configuration {
    subnets         = local.private_subnets
    security_groups = [aws_security_group.tasks.id]
  }

  load_balancer {
    target_group_arn = aws_lb_target_group.console.arn
    container_name   = "console"
    container_port   = 8080
  }

  depends_on = [aws_lb_listener_rule.pre_https_console, aws_lb_listener_rule.console]
}

resource "aws_ecs_service" "render" {
  name            = "${var.name}-render"
  cluster         = aws_ecs_cluster.main.id
  task_definition = aws_ecs_task_definition.service["render"].arn
  desired_count   = var.render_workers
  launch_type     = "FARGATE"
  tags            = local.tags

  network_configuration {
    subnets         = local.private_subnets
    security_groups = [aws_security_group.tasks.id]
  }
}
