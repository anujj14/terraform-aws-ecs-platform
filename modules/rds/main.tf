locals {
  name_prefix = "${var.project_name}-${var.environment}"
}

resource "random_password" "db" {
  length           = 24
  special          = true
  override_special = "!#$%&*()-_=+[]{}?"
}

resource "aws_db_subnet_group" "this" {
  name       = "${local.name_prefix}-db-subnet-group"
  subnet_ids = var.private_subnet_ids

  tags = {
    Name = "${local.name_prefix}-db-subnet-group"
  }
}

# Managed PostgreSQL instance (private, encrypted, no public IP)
resource "aws_db_instance" "this" {
  identifier              = "${local.name_prefix}-postgres"
  engine                  = "postgres"
  engine_version          = "16.4"
  instance_class          = var.instance_class
  allocated_storage       = 20
  storage_type            = "gp3"
  storage_encrypted       = true
  db_name                 = var.db_name
  username                = var.db_username
  password                = random_password.db.result
  db_subnet_group_name    = aws_db_subnet_group.this.name
  vpc_security_group_ids  = [var.rds_security_group_id]
  publicly_accessible     = false
  multi_az                = var.multi_az
  skip_final_snapshot     = true
  backup_retention_period = var.multi_az ? 7 : 1

  tags = {
    Name = "${local.name_prefix}-postgres"
  }
}

# Secrets Manager container + JSON secret payload
resource "aws_secretsmanager_secret" "db" {
  name                    = "${local.name_prefix}/db-credentials"
  description             = "PostgreSQL credentials for ${local.name_prefix}"
  recovery_window_in_days = var.secret_recovery_window_days
}

resource "aws_secretsmanager_secret_version" "db" {
  secret_id = aws_secretsmanager_secret.db.id

  secret_string = jsonencode({
    username = var.db_username
    password = random_password.db.result
    host     = aws_db_instance.this.address
    port     = aws_db_instance.this.port
    dbname   = var.db_name
  })
}
