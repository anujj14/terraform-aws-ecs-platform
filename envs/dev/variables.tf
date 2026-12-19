variable "aws_region" {
  description = "AWS region"
  type        = string
  default     = "us-east-1"
}

variable "project_name" {
  description = "Project prefix for all resources"
  type        = string
  default     = "ecs-platform"
}

variable "environment" {
  description = "Deployment environment"
  type        = string
  default     = "dev"
}
