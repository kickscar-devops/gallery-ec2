resource "aws_db_subnet_group" "this" {
  name       = "${local.namespace}-dbsubnet-${local.db.name}"
  subnet_ids = local.db.subnet_ids

  tags = {
    Name = "${local.namespace}-dbsubnet-${local.db.name}"
  }
}

resource "aws_security_group" "db_app" {
  name = "${local.namespace}-sg-db-${local.db.name}"

  vpc_id = local.vpc_id

  ingress {
    from_port   = local.db.port
    to_port     = local.db.port
    protocol    = "tcp"
    cidr_blocks = local.db.allow_access.cidr_blocks
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "${local.namespace}-sg-db-${local.db.name}"
  }
}

resource "aws_db_instance" "this" {
  identifier = "${local.namespace}-db-${local.db.name}"

  engine            = local.db.engine
  engine_version    = local.db.engine_version
  instance_class    = local.db.instance_class
  allocated_storage = local.db.allocated_storage
  storage_type      = local.db.storage_type

  db_name  = local.db.db_name
  username = local.db.username
  password = random_password.db.result
  port     = local.db.port

  db_subnet_group_name   = aws_db_subnet_group.this.name
  vpc_security_group_ids = [aws_security_group.db_app.id]
  publicly_accessible    = local.db.publicly_accessible

  skip_final_snapshot     = true
  backup_retention_period = 0
  deletion_protection     = false

  tags = {
    Name = "${local.namespace}-db-${local.db.name}"
  }
}

resource "random_password" "db" {
  length           = local.db.gen_password_rule.length
  special          = local.db.gen_password_rule.special
  override_special = local.db.gen_password_rule.override_special
}

resource "aws_secretsmanager_secret" "db" {
  name                    = "${local.namespace}-secret-db-${local.db.name}"
  recovery_window_in_days = local.db.secret.recovery_window_in_days

  tags = {
    Name = "${local.namespace}-secret-db-${local.db.name}"
  }
}

resource "aws_secretsmanager_secret_version" "db" {
  secret_id = aws_secretsmanager_secret.db.id

  secret_string = jsonencode({
    host     = aws_db_instance.this.address
    port     = aws_db_instance.this.port
    db_name  = aws_db_instance.this.db_name
    username = aws_db_instance.this.username
    password = random_password.db.result
  })
}
