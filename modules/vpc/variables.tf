variable "project_name" {
  description = "Project prefix used for resource naming"
  type        = string
}

variable "environment" {
  description = "Environment name (e.g., dev, prod)"
  type        = string
}

variable "vpc_cidr" {
  description = "CIDR block for the VPC"
  type        = string
  default     = "10.0.0.0/16"
}

variable "azs" {
  description = "List of Availability Zones for high availability"
  type        = list(string)
  default     = ["ap-south-1a", "ap-south-1b"]
}
