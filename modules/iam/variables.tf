variable "project_name" {
  description = "Project prefix used for IAM role naming"
  type        = string
}

variable "environment" {
  description = "Environment name (e.g., dev, prod)"
  type        = string
}

variable "db_secret_arn" {
  description = "ARN of the Secrets Manager secret storing RDS credentials"
  type        = string

  validation {
    condition     = can(regex("^arn:aws:secretsmanager:", var.db_secret_arn))
    error_message = "db_secret_arn must be a specific AWS Secrets Manager ARN, not a wildcard."
  }
}
