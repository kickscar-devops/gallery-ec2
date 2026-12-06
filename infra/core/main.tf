module "workload" {
  source    = "./modules/workload"
  namespace = local.namespace

  vpc_id = module.network.vpc.id

  asg_vpc_zone_identifier = [module.network.subnet["private-a"].id, module.network.subnet["private-b"].id]
  asg_target_group_arns   = [module.platform.lb.target_group_arn]
  asg_deploy_version      = local.infra.asg.deploy_version
  asg_max_size            = local.infra.asg.max_size
  asg_min_size            = local.infra.asg.min_size
  asg_desired_capacity    = local.infra.asg.desired_capacity

  lt_user_data_db_host     = module.platform.db.address
  lt_user_data_db_port     = module.platform.db.port
  lt_user_data_db_name     = module.platform.db.db_name
  lt_user_data_db_username = module.platform.db.username
  lt_user_data_db_password = module.platform.db.password

  lt_service_port                    = local.infra.lt.service_port
  lt_instance_type                   = local.infra.lt.instance_type
  lt_user_data_s3_bucket             = module.platform.s3bucket.bucket
  lt_allow_access_security_group_ids = [module.platform.lb.security_group_id]

  iamrole_policy_arns = [module.platform.s3bucket.policy_arn]
}

module "platform" {
  source    = "./modules/platform"
  namespace = local.namespace

  vpc_id = module.network.vpc.id

  lb_subnets           = [module.network.subnet["public-a"].id, module.network.subnet["public-b"].id]
  lb_listener_port     = local.infra.lb.listener_port
  lb_target_group_port = local.infra.lt.service_port

  db_subnet_ids               = [module.network.subnet["private-c"].id, module.network.subnet["private-d"].id]
  db_allow_access_cidr_blocks = [module.network.subnet["private-a"].cidr_block, module.network.subnet["private-b"].cidr_block]
}

module "network" {
  source    = "./modules/network"
  namespace = local.namespace
}

