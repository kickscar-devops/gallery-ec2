locals {
  namespace = var.namespace

  vpc_id = var.vpc_id

  lb = {
    name               = "app"
    internal           = false
    load_balancer_type = "application"
    subnets            = var.lb_subnets

    listener = {
      port        = var.lb_listener_port
      protocol    = "HTTP"
      cidr_blocks = ["0.0.0.0/0"]
    }

    target_group = {
      port        = var.lb_target_group_port
      protocol    = "HTTP"
      target_type = "instance"

      health_check = {
        enabled             = true
        port                = var.lb_target_group_port
        protocol            = "HTTP"
        path                = "/actuator/health/liveness"
        healthy_threshold   = 2
        unhealthy_threshold = 5
        timeout             = 5
        interval            = 30
      }
    }
  }

  db = {
    name = "app"

    engine            = "mariadb"
    engine_version    = "11.4"
    instance_class    = "db.t4g.micro"
    allocated_storage = 20
    storage_type      = "gp3"

    db_name  = "gallery"
    username = "gallery"
    port     = 3306

    subnet_ids          = var.db_subnet_ids
    publicly_accessible = false

    allow_access = {
      cidr_blocks = var.db_allow_access_cidr_blocks
    }

    gen_password_rule = {
      length           = 20
      special          = true
      override_special = "!#$%^&*()-_=+"
    }

    secret = {
      # 실습용: destroy 즉시 삭제한다. 기본값(30일)이면 같은 이름으로 다시 생성할 수 없다
      recovery_window_in_days = 0
    }
  }

  s3bucket = {
    name = "app"

    # bucket = "${local.namespace}-app-{UNIQUE-S3BUCKET-PREFIX}"
    bucket = "${local.namespace}-app-kickscar-devops"

    force_destroy = true

    public_access_block = {
      block_public_acls       = false
      block_public_policy     = false
      ignore_public_acls      = false
      restrict_public_buckets = false
    }
  }
}