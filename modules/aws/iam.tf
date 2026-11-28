data "aws_iam_policy_document" "ecs_assume" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["ecs-tasks.amazonaws.com"]
    }
  }
}

# One execution role per service; each may read only the secrets its own task definition references.
locals {
  execution_secret_arns = {
    engine  = values(local.secret_arns)
    console = []
    render  = [local.secret_arns["SCHEDULER_SHARED_SECRET"]]
  }
}

resource "aws_iam_role" "execution" {
  for_each           = local.execution_secret_arns
  name               = "${var.name}-${each.key}-execution"
  assume_role_policy = data.aws_iam_policy_document.ecs_assume.json
  tags               = local.tags
}

resource "aws_iam_role_policy_attachment" "execution" {
  for_each   = local.execution_secret_arns
  role       = aws_iam_role.execution[each.key].name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

data "aws_iam_policy_document" "execution_secrets" {
  for_each = { for k, v in local.execution_secret_arns : k => v if length(v) > 0 }

  statement {
    actions   = ["secretsmanager:GetSecretValue"]
    resources = each.value
  }
}

resource "aws_iam_role_policy" "execution_secrets" {
  for_each = data.aws_iam_policy_document.execution_secrets
  name     = "secrets"
  role     = aws_iam_role.execution[each.key].id
  policy   = each.value.json
}

resource "aws_iam_role" "engine" {
  name               = "${var.name}-engine"
  assume_role_policy = data.aws_iam_policy_document.ecs_assume.json
  tags               = local.tags
}

data "aws_iam_policy_document" "engine_uploads" {
  statement {
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = ["arn:aws:s3:::${local.bucket}/*"]
  }

  statement {
    actions   = ["s3:ListBucket"]
    resources = ["arn:aws:s3:::${local.bucket}"]
  }
}

resource "aws_iam_role_policy" "engine_uploads" {
  name   = "uploads"
  role   = aws_iam_role.engine.id
  policy = data.aws_iam_policy_document.engine_uploads.json
}

# The render worker and console need no AWS API access: their task roles carry no permissions.
resource "aws_iam_role" "render" {
  name               = "${var.name}-render"
  assume_role_policy = data.aws_iam_policy_document.ecs_assume.json
  tags               = local.tags
}
