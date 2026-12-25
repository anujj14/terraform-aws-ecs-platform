variable "project_name" {
  description = "Project prefix for naming"
  type        = string
}

variable "environment" {
  description = "Environment name (dev, prod)"
  type        = string
}

variable "aws_region" {
  description = "AWS region for CloudWatch log configuration"
  type        = string
  default     = "ap-south-1"
}

variable "vpc_id" {
  description = "VPC ID for the ALB target group"
  type        = string
}

variable "public_subnet_ids" {
  description = "Public subnet IDs where the ALB is placed"
  type        = list(string)
}

variable "private_subnet_ids" {
  description = "Private subnet IDs where ECS tasks run"
  type        = list(string)
}

variable "alb_security_group_id" {
  description = "Security group ID attached to the ALB"
  type        = string
}

variable "ecs_security_group_id" {
  description = "Security group ID attached to ECS tasks"
  type        = string
}

variable "task_execution_role_arn" {
  description = "IAM role ARN used by ECS to pull images, push logs, and fetch secrets"
  type        = string
}

variable "task_role_arn" {
  description = "IAM role ARN assumed by the running application container"
  type        = string
}

variable "db_secret_arn" {
  description = "Secrets Manager ARN injected into the container as DB_CREDENTIALS"
  type        = string
}

variable "container_image" {
  description = "Container image URI to run in the ECS task"
  type        = string
}

variable "container_port" {
  description = "Port exposed by the application container"
  type        = number
  default     = 8080
}

variable "desired_count" {
  description = "Number of ECS task replicas to keep running"
  type        = number
  default     = 1
}

variable "cpu" {
  description = "Fargate task CPU units (256 = 0.25 vCPU)"
  type        = number
  default     = 256
}

variable "memory" {
  description = "Fargate task memory in MiB"
  type        = number
  default     = 512
}
