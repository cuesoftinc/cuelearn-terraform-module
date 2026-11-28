# EventBridge Scheduler cannot call an HTTP endpoint, so each job is an EventBridge rule that invokes an API destination.
# API destinations time out after 5 seconds: a job that runs longer keeps running in the engine but shows as failed in
# EventBridge. No retries: the engine's jobs run every minute or day anyway.
locals {
  # Converts the contract's 5-field UTC cron to AWS's 6-field cron: one of day-of-month and day-of-week must be "?",
  # and AWS numbers weekdays 1 to 7 from Sunday (cron's 0 and 7 are Sunday). Supports "*" and a single number per field.
  scheduler_jobs = { for j in module.contract.scheduler_jobs : j.name => j }
  cron = { for name, j in local.scheduler_jobs : name => format("cron(%s %s %s %s %s *)",
    split(" ", j.schedule)[0],
    split(" ", j.schedule)[1],
    split(" ", j.schedule)[4] == "*" ? split(" ", j.schedule)[2] : "?",
    split(" ", j.schedule)[3],
    split(" ", j.schedule)[4] == "*" ? "?" : tostring((tonumber(split(" ", j.schedule)[4]) % 7) + 1),
  ) }
}

resource "aws_cloudwatch_event_connection" "scheduler" {
  name               = "${var.name}-scheduler"
  authorization_type = "API_KEY"

  auth_parameters {
    api_key {
      key   = "Authorization"
      value = "Bearer ${random_password.scheduler.result}"
    }
  }
}

resource "aws_cloudwatch_event_api_destination" "job" {
  for_each                         = local.scheduler_jobs
  name                             = "${var.name}-${each.key}"
  connection_arn                   = aws_cloudwatch_event_connection.scheduler.arn
  invocation_endpoint              = "${module.contract.api_url}/internal/jobs/${each.key}"
  http_method                      = "POST"
  invocation_rate_limit_per_second = 5
}

data "aws_iam_policy_document" "events_assume" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["events.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "scheduler" {
  name               = "${var.name}-scheduler"
  assume_role_policy = data.aws_iam_policy_document.events_assume.json
  tags               = local.tags
}

data "aws_iam_policy_document" "scheduler_invoke" {
  statement {
    actions   = ["events:InvokeApiDestination"]
    resources = [for d in aws_cloudwatch_event_api_destination.job : d.arn]
  }
}

resource "aws_iam_role_policy" "scheduler" {
  name   = "invoke"
  role   = aws_iam_role.scheduler.id
  policy = data.aws_iam_policy_document.scheduler_invoke.json
}

resource "aws_cloudwatch_event_rule" "job" {
  for_each            = local.scheduler_jobs
  name                = "${var.name}-${each.key}"
  schedule_expression = local.cron[each.key]
  state               = "ENABLED"
  tags                = local.tags
}

resource "aws_cloudwatch_event_target" "job" {
  for_each = local.scheduler_jobs
  rule     = aws_cloudwatch_event_rule.job[each.key].name
  arn      = aws_cloudwatch_event_api_destination.job[each.key].arn
  role_arn = aws_iam_role.scheduler.arn
  input    = "{}"

  retry_policy {
    maximum_retry_attempts       = 0
    maximum_event_age_in_seconds = 60
  }
}
