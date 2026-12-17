module "vpc" {
  source = "../../modules/vpc"

  project_name = var.project_name
  environment  = var.environment
  vpc_cidr     = "10.1.0.0/16"
  azs          = ["us-east-1a", "us-east-1b"]
}

module "rds" {
  source = "../../modules/rds"

  project_name                = var.project_name
  environment                 = var.environment
  private_subnet_ids          = module.vpc.private_subnet_ids
  rds_security_group_id       = module.vpc.rds_security_group_id
  instance_class              = "db.t4g.small"
  multi_az                    = true
  secret_recovery_window_days = 7
}

module "iam" {
  source = "../../modules/iam"

  project_name  = var.project_name
  environment   = var.environment
  db_secret_arn = module.rds.db_secret_arn
}

module "ecs" {
  source = "../../modules/ecs"

  project_name            = var.project_name
  environment             = var.environment
  aws_region              = var.aws_region
  vpc_id                  = module.vpc.vpc_id
  public_subnet_ids       = module.vpc.public_subnet_ids
  private_subnet_ids      = module.vpc.private_subnet_ids
  alb_security_group_id   = module.vpc.alb_security_group_id
  ecs_security_group_id   = module.vpc.ecs_security_group_id
  task_execution_role_arn = module.iam.ecs_task_execution_role_arn
  task_role_arn           = module.iam.ecs_task_role_arn
  db_secret_arn           = module.rds.db_secret_arn
  container_image         = "localhost/pastebin-api:v1.0.0"
  desired_count           = 2
  cpu                     = 512
  memory                  = 1024
}
