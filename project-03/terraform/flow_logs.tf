# Destination for VPC flow logs
resource "aws_s3_bucket" "flow_logs" {
  bucket_prefix = "project03-flowlogs-"
  force_destroy = true   # lab only: lets destroy remove a non-empty bucket
}

resource "aws_s3_bucket_public_access_block" "flow_logs" {
  bucket                  = aws_s3_bucket.flow_logs.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Log all accepted and rejected traffic for the whole VPC
resource "aws_flow_log" "vpc" {
  vpc_id                   = aws_vpc.main.id
  traffic_type             = "ALL"
  log_destination_type     = "s3"
  log_destination          = aws_s3_bucket.flow_logs.arn
  max_aggregation_interval = 60
  tags                     = { Name = "project03-flow-log" }

  depends_on = [aws_s3_bucket_public_access_block.flow_logs]
}
