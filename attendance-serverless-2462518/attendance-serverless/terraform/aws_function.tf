data "aws_caller_identity" "current" {}
resource "aws_cloudwatch_log_group" "attendance" {
  count = var.deploy_aws_function ? 1 : 0
  name = "/aws/lambda/${local.function_name}"
  retention_in_days = 7
}
resource "aws_iam_role" "lambda" {
  count = var.deploy_aws_function ? 1 : 0
  name = "${local.function_name}-lambda-role"
  assume_role_policy = jsonencode({ Version = "2012-10-17", Statement = [{ Effect = "Allow", Principal = { Service = "lambda.amazonaws.com" }, Action = "sts:AssumeRole" }] })
}
resource "aws_iam_role_policy" "least_privilege" {
  count = var.deploy_aws_function ? 1 : 0
  name = "attendance-least-privilege"
  role = aws_iam_role.lambda[0].id
  policy = jsonencode({ Version = "2012-10-17", Statement = [
    { Effect = "Allow", Action = ["s3:GetObject"], Resource = "${aws_s3_bucket.attendance["in"].arn}/*" },
    { Effect = "Allow", Action = ["s3:PutObject"], Resource = "${aws_s3_bucket.attendance["out"].arn}/*" },
    { Effect = "Allow", Action = ["logs:CreateLogStream", "logs:PutLogEvents"], Resource = "${aws_cloudwatch_log_group.attendance[0].arn}:*" }
  ] })
}
data "archive_file" "lambda" {
  count = var.deploy_aws_function ? 1 : 0
  type = "zip"
  source_dir = "${path.module}/../aws"
  output_path = "${path.module}/lambda.zip"
  excludes = ["__pycache__"]
}
resource "aws_lambda_function" "attendance" {
  count = var.deploy_aws_function ? 1 : 0
  function_name = local.function_name
  role = aws_iam_role.lambda[0].arn
  filename = data.archive_file.lambda[0].output_path
  source_code_hash = data.archive_file.lambda[0].output_base64sha256
  handler = "lambda_function.lambda_handler"
  runtime = "python3.12"
  memory_size = 128
  timeout = 30
  environment {
    variables = { INPUT_BUCKET = aws_s3_bucket.attendance["in"].id, OUTPUT_BUCKET = aws_s3_bucket.attendance["out"].id }
  }
  depends_on = [aws_iam_role_policy.least_privilege]
}
resource "aws_lambda_permission" "storage" {
  count = var.deploy_aws_function ? 1 : 0
  statement_id = "AllowS3Invocation"
  action = "lambda:InvokeFunction"
  function_name = aws_lambda_function.attendance[0].function_name
  principal = "s3.amazonaws.com"
  source_arn = aws_s3_bucket.attendance["in"].arn
  source_account = data.aws_caller_identity.current.account_id
}
resource "aws_s3_bucket_notification" "input" {
  count = var.deploy_aws_function ? 1 : 0
  bucket = aws_s3_bucket.attendance["in"].id
  lambda_function {
    lambda_function_arn = aws_lambda_function.attendance[0].arn
    events = ["s3:ObjectCreated:*"]
  }
  depends_on = [aws_lambda_permission.storage]
}
