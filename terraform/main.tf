variable "topic_name" {
  description = "Existing SNS topic that emails the approver"
  type        = string
  default     = "pulse-alerts"
}

data "aws_sns_topic" "alerts" {
  name = var.topic_name
}

# The thing being changed: a service with no servers, so it never runs and never bills
resource "aws_ecs_cluster" "demo" {
  name = "${var.name}-demo"
}

resource "aws_ecs_task_definition" "demo" {
  family                   = "${var.name}-demo"
  requires_compatibilities = ["EC2"]
  container_definitions    = jsonencode([{ name = "app", image = "public.ecr.aws/docker/library/busybox:stable", memory = 64, essential = true }])
}

resource "aws_ecs_service" "demo" {
  name            = "${var.name}-demo"
  cluster         = aws_ecs_cluster.demo.id
  task_definition = aws_ecs_task_definition.demo.arn
  desired_count   = 1
  launch_type     = "EC2"

  lifecycle {
    ignore_changes = [desired_count]
  }
}

locals {
  account = data.aws_caller_identity.current.account_id
  machine = "arn:aws:states:${var.region}:${local.account}:stateMachine:${var.name}"
  functions = {
    request = { statements = [{ Effect = "Allow", Action = "states:StartExecution", Resource = local.machine }] }
    notify  = { statements = [{ Effect = "Allow", Action = "sns:Publish", Resource = data.aws_sns_topic.alerts.arn }] }
    decide  = { statements = [{ Effect = "Allow", Action = ["states:SendTaskSuccess", "states:SendTaskFailure"], Resource = local.machine }] }
  }
}

resource "aws_cloudwatch_log_group" "logs" {
  for_each          = local.functions
  name              = "/aws/lambda/${var.name}-${each.key}"
  retention_in_days = 14
}

resource "aws_iam_role" "lambda" {
  for_each           = local.functions
  name               = "${var.name}-${each.key}"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume.json
}

resource "aws_iam_role_policy" "lambda" {
  for_each = local.functions
  name     = "work"
  role     = aws_iam_role.lambda[each.key].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = concat(each.value.statements, [
      { Effect = "Allow", Action = ["logs:CreateLogStream", "logs:PutLogEvents"], Resource = "${aws_cloudwatch_log_group.logs[each.key].arn}:*" },
    ])
  })
}

resource "aws_lambda_function" "decide" {
  function_name    = "${var.name}-decide"
  role             = aws_iam_role.lambda["decide"].arn
  runtime          = "nodejs24.x"
  architectures    = ["arm64"]
  handler          = "decide.handler"
  filename         = data.archive_file.code.output_path
  source_code_hash = data.archive_file.code.output_base64sha256
  depends_on       = [aws_cloudwatch_log_group.logs]
}

resource "aws_lambda_function_url" "decide" {
  function_name      = aws_lambda_function.decide.function_name
  authorization_type = "NONE"
}

resource "aws_lambda_permission" "url" {
  statement_id           = "url"
  action                 = "lambda:InvokeFunctionUrl"
  function_name          = aws_lambda_function.decide.function_name
  principal              = "*"
  function_url_auth_type = "NONE"
}

resource "aws_lambda_permission" "invoke" {
  statement_id             = "invoke-via-url"
  action                   = "lambda:InvokeFunction"
  function_name            = aws_lambda_function.decide.function_name
  principal                = "*"
  invoked_via_function_url = true
}

resource "aws_lambda_function" "notify" {
  function_name    = "${var.name}-notify"
  role             = aws_iam_role.lambda["notify"].arn
  runtime          = "nodejs24.x"
  architectures    = ["arm64"]
  handler          = "notify.handler"
  filename         = data.archive_file.code.output_path
  source_code_hash = data.archive_file.code.output_base64sha256
  environment {
    variables = { TOPIC_ARN = data.aws_sns_topic.alerts.arn, APPROVAL_URL = aws_lambda_function_url.decide.function_url }
  }
  depends_on = [aws_cloudwatch_log_group.logs]
}

resource "aws_lambda_function" "request" {
  function_name    = "${var.name}-request"
  role             = aws_iam_role.lambda["request"].arn
  runtime          = "nodejs24.x"
  architectures    = ["arm64"]
  handler          = "request.handler"
  filename         = data.archive_file.code.output_path
  source_code_hash = data.archive_file.code.output_base64sha256
  environment {
    variables = { STATE_MACHINE_ARN = local.machine }
  }
  depends_on = [aws_cloudwatch_log_group.logs]
}

resource "aws_sfn_state_machine" "approval" {
  name     = var.name
  role_arn = aws_iam_role.states.arn
  definition = jsonencode({
    StartAt = "WaitForApproval"
    States = {
      # The execution pauses here, at no cost, until someone decides
      WaitForApproval = {
        Type           = "Task"
        Resource       = "arn:aws:states:::lambda:invoke.waitForTaskToken"
        TimeoutSeconds = 900
        Parameters     = { FunctionName = aws_lambda_function.notify.arn, Payload = { "token.$" = "$$.Task.Token", "count.$" = "$.count", "reason.$" = "$.reason" } }
        ResultPath     = null
        Next           = "Apply"
      }
      Apply = {
        Type       = "Task"
        Resource   = "arn:aws:states:::aws-sdk:ecs:updateService"
        Parameters = { Cluster = aws_ecs_cluster.demo.name, Service = aws_ecs_service.demo.name, "DesiredCount.$" = "$.count" }
        ResultPath = null
        End        = true
      }
    }
  })
}

resource "aws_iam_role" "states" {
  name = "${var.name}-states"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Action = "sts:AssumeRole", Principal = { Service = "states.amazonaws.com" } }]
  })
}

resource "aws_iam_role_policy" "states" {
  name = "apply"
  role = aws_iam_role.states.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      { Effect = "Allow", Action = "lambda:InvokeFunction", Resource = aws_lambda_function.notify.arn },
      { Effect = "Allow", Action = "ecs:UpdateService", Resource = aws_ecs_service.demo.id },
    ]
  })
}

locals {
  github_statements = [{ Effect = "Allow", Action = ["lambda:UpdateFunctionCode", "lambda:GetFunctionConfiguration"], Resource = [aws_lambda_function.request.arn, aws_lambda_function.notify.arn, aws_lambda_function.decide.arn] }]
}

output "state_machine_arn" {
  value = aws_sfn_state_machine.approval.arn
}
