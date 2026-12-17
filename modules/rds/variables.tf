variable "project_name" {
  description = "Project prefix for naming"
  type        = string
}

variable "environment" {
  description = "Environment name (dev, prod)"
  type        = string
}

variable "private_subnet_ids" {
  description = "Private subnet IDs for the RDS DB Subnet Group"
  type        = list(string)
}

variable "rds_security_group_id" {
  description = "Security group ID allowing PostgreSQL ingress only from ECS"
  type        = string
}

variable "db_name" {
  description = "Initial PostgreSQL database name"
  type        = string
  default     = "appdb"
}

variable "db_username" {
  description = "Master database username"
  type        = string
  default     = "appadmin"
}

variable "instance_class" {
  description = "RDS instance size"
  type        = string
  default     = "db.t4g.micro"
}

variable "multi_az" {
  description = "Deploy a standby replica in a second AZ (true in prod, false in dev)"
  type        = bool
  default     = false
}

variable "secret_recovery_window_days" {
  description = "Days before deleted secret is permanently purged (0 allows clean destroy in dev)"
  type        = number
  default     = 0
}
