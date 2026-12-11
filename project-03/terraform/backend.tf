# Bucket is created separately with the AWS CLI before the first init (name redacted)
terraform {
  backend "s3" {
    bucket  = "<your-state-bucket>"
    key     = "project03/terraform.tfstate"
    region  = "us-east-1"
    encrypt = true
  }
}
