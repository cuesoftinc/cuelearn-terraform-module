# Apply 1 creates the certificate and an HTTP-only listener. The partner adds the dns_records, then apply 2 with
# certificate_validated = true enables HTTPS and the redirect. With dns_zone_id set one apply does everything.
resource "aws_acm_certificate" "main" {
  domain_name               = module.contract.api_host
  subject_alternative_names = [module.contract.client_host]
  validation_method         = "DNS"
  tags                      = local.tags

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_route53_record" "validation" {
  for_each = local.dns_managed ? {
    for o in aws_acm_certificate.main.domain_validation_options : o.domain_name => o
  } : {}

  zone_id         = var.dns_zone_id
  name            = each.value.resource_record_name
  type            = each.value.resource_record_type
  records         = [each.value.resource_record_value]
  ttl             = 60
  allow_overwrite = true
}

resource "aws_acm_certificate_validation" "main" {
  count                   = local.dns_managed ? 1 : 0
  certificate_arn         = aws_acm_certificate.main.arn
  validation_record_fqdns = [for r in aws_route53_record.validation : r.fqdn]
}

resource "aws_route53_record" "hosts" {
  for_each = local.dns_managed ? toset([module.contract.api_host, module.contract.client_host]) : toset([])

  zone_id = var.dns_zone_id
  name    = each.value
  type    = "A"

  alias {
    name                   = aws_lb.main.dns_name
    zone_id                = aws_lb.main.zone_id
    evaluate_target_health = true
  }
}

resource "aws_lb" "main" {
  name                       = var.name
  load_balancer_type         = "application"
  internal                   = false
  subnets                    = local.public_subnets
  security_groups            = [aws_security_group.alb.id]
  idle_timeout               = 120
  drop_invalid_header_fields = true
  enable_deletion_protection = var.environment == "production"
  tags                       = local.tags
}

resource "aws_lb_target_group" "engine" {
  name                 = "${var.name}-engine"
  vpc_id               = local.vpc_id
  port                 = 8080
  protocol             = "HTTP"
  target_type          = "ip"
  deregistration_delay = 30
  tags                 = local.tags

  health_check {
    path                = "/ready"
    matcher             = "200"
    interval            = 30
    timeout             = 10
    healthy_threshold   = 2
    unhealthy_threshold = 5
  }
}

resource "aws_lb_target_group" "console" {
  name                 = "${var.name}-console"
  vpc_id               = local.vpc_id
  port                 = 8080
  protocol             = "HTTP"
  target_type          = "ip"
  deregistration_delay = 30
  tags                 = local.tags

  health_check {
    path                = "/"
    matcher             = "200-399"
    interval            = 30
    timeout             = 10
    healthy_threshold   = 2
    unhealthy_threshold = 5
  }
}

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.main.arn
  port              = 80
  protocol          = "HTTP"
  tags              = local.tags

  dynamic "default_action" {
    for_each = local.https_enabled ? [] : [1]

    content {
      type = "fixed-response"

      fixed_response {
        content_type = "text/plain"
        message_body = "Waiting for DNS validation of the certificate."
        status_code  = "200"
      }
    }
  }

  dynamic "default_action" {
    for_each = local.https_enabled ? [1] : []

    content {
      type = "redirect"

      redirect {
        port        = "443"
        protocol    = "HTTPS"
        status_code = "HTTP_301"
      }
    }
  }
}

# Until HTTPS is on, the target groups still need a listener rule so ECS can register tasks; these rules expose only
# the engine health endpoints and the console landing page over HTTP.
resource "aws_lb_listener_rule" "pre_https_engine" {
  count        = local.https_enabled ? 0 : 1
  listener_arn = aws_lb_listener.http.arn
  priority     = 10

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.engine.arn
  }

  condition {
    host_header {
      values = [module.contract.api_host]
    }
  }

  condition {
    path_pattern {
      values = ["/health", "/ready"]
    }
  }
}

resource "aws_lb_listener_rule" "pre_https_console" {
  count        = local.https_enabled ? 0 : 1
  listener_arn = aws_lb_listener.http.arn
  priority     = 20

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.console.arn
  }

  condition {
    host_header {
      values = [module.contract.client_host]
    }
  }

  condition {
    path_pattern {
      values = ["/"]
    }
  }
}

resource "aws_lb_listener" "https" {
  count             = local.https_enabled ? 1 : 0
  load_balancer_arn = aws_lb.main.arn
  port              = 443
  protocol          = "HTTPS"
  ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-2021-06"
  certificate_arn   = local.certificate_arn
  tags              = local.tags

  default_action {
    type = "fixed-response"

    fixed_response {
      content_type = "text/plain"
      message_body = "Not found."
      status_code  = "404"
    }
  }
}

resource "aws_lb_listener_rule" "engine" {
  count        = local.https_enabled ? 1 : 0
  listener_arn = aws_lb_listener.https[0].arn
  priority     = 10

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.engine.arn
  }

  condition {
    host_header {
      values = [module.contract.api_host]
    }
  }
}

resource "aws_lb_listener_rule" "console" {
  count        = local.https_enabled ? 1 : 0
  listener_arn = aws_lb_listener.https[0].arn
  priority     = 20

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.console.arn
  }

  condition {
    host_header {
      values = [module.contract.client_host]
    }
  }
}
