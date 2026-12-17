module "vpc" {
  source = "../../modules/vpc"

  project_name = var.project_name
  environment  = var.environment
  vpc_cidr     = "10.0.0.0/16"
  azs          = ["us-east-1a", "us-east-1b"]
}

module "rds" {
  source = "../../modules/rds"

  project_name                = var.project_name
  environment                 = var.environment
  private_subnet_ids          = module.vpc.private_subnet_ids
  rds_security_group_id       = module.vpc.rds_security_group_id
  instance_class              = "db.t4g.micro"
  multi_az                    = false
  secret_recovery_window_days = 0
}

module "iam" {
  source = "../../modules/iam"

  project_name  = var.project_name
  environment   = var.environment
  db_secret_arn = module.rds.db_secret_arn
}
