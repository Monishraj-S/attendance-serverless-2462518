terraform {
  required_version = ">= 1.5.0"
  required_providers {
    aws = { source = "hashicorp/aws", version = "~> 6.0" }
    google = { source = "hashicorp/google", version = "~> 7.0" }
    archive = { source = "hashicorp/archive", version = "~> 2.0" }
  }
}
variable "gcp_project" { type = string }
variable "register_number" {
  type = string
  default = "2462518"
}
variable "suffix" {
  type = string
  default = ""
}
variable "force_destroy" {
  type = bool
  default = false
}
variable "deploy_aws_function" {
  type = bool
  default = false
}
provider "aws" { region = "ap-south-1" }
provider "google" {
  project = var.gcp_project
  region = "asia-south1"
}
locals {
  names = { for kind in ["in", "out"] : kind => "attendance-${kind}-${var.register_number}${var.suffix}" }
  function_name = "attendance-${var.register_number}${var.suffix}"
}
resource "aws_s3_bucket" "attendance" {
  for_each = local.names
  bucket = "${each.value}-aws"
  force_destroy = var.force_destroy
}
resource "aws_s3_bucket_public_access_block" "private" {
  for_each = aws_s3_bucket.attendance
  bucket = each.value.id
  block_public_acls = true
  block_public_policy = true
  ignore_public_acls = true
  restrict_public_buckets = true
}
resource "aws_s3_bucket_versioning" "output" {
  bucket = aws_s3_bucket.attendance["out"].id
  versioning_configuration { status = "Enabled" }
}
resource "aws_s3_bucket_lifecycle_configuration" "input" {
  bucket = aws_s3_bucket.attendance["in"].id
  rule {
    id = "expire-input-after-seven-days"
    status = "Enabled"
    filter {}
    expiration { days = 7 }
  }
}
resource "google_storage_bucket" "attendance" {
  for_each = local.names
  name = "${each.value}-gcp"
  location = "asia-south1"
  uniform_bucket_level_access = true
  public_access_prevention = "enforced"
  force_destroy = var.force_destroy
  versioning { enabled = each.key == "out" }
  soft_delete_policy { retention_duration_seconds = 0 }
  dynamic "lifecycle_rule" {
    for_each = each.key == "in" ? [1] : []
    content {
      action { type = "Delete" }
      condition { age = 7 }
    }
  }
}
output "aws_input" { value = aws_s3_bucket.attendance["in"].id }
output "aws_output" { value = aws_s3_bucket.attendance["out"].id }
output "gcp_input" { value = google_storage_bucket.attendance["in"].name }
output "gcp_output" { value = google_storage_bucket.attendance["out"].name }
output "function_name" { value = local.function_name }
