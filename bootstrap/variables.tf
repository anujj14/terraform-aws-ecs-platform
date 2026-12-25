variable "aws_region" {
  description = "AWS region for the Terraform state backend"
  type        = string
  default     = "ap-south-1"
}

variable "state_bucket_name" {
  description = "S3 bucket name for storing remote Terraform state"
  type        = string
  default     = "anujj14-ecs-platform-tfstate"
}
