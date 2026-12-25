variable "project_name" {
  description = "Project prefix for all resources"
  type        = string
  default     = "ecs-platform"
}

variable "environment" {
  description = "Deployment environment"
  type        = string
  default     = "prod"
}

variable "aws_region" {
  description = "AWS region"
  type        = string
  default     = "ap-south-1"
}

variable "container_image" {
  description = "Container image URI in Amazon ECR"
  type        = string
}
