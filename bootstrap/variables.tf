variable "aws_region" {
  description = "AWS region for the Terraform state backend"
  type        = string
  default     = "us-east-1"
}

variable "state_bucket_name" {
  description = "S3 bucket name for storing remote Terraform state"
  type        = string
  default     = "ecs-platform-tfstate"
}
