output "lb" {
  value = {
    dns_name = aws_lb.this.dns_name

    listener = {
      port     = aws_lb_listener.this.port
      protocol = aws_lb_listener.this.protocol
    }

    target_group_arn = aws_lb_target_group.this.arn

    security_group_id = aws_security_group.lb_app.id
  }
}

output "db" {
  value = {
    address  = aws_db_instance.this.address
    port     = aws_db_instance.this.port
    db_name  = aws_db_instance.this.db_name
    username = aws_db_instance.this.username
    password = random_password.db.result
  }
  sensitive = true
}

output "s3bucket" {
  value = {
    bucket     = aws_s3_bucket.this.bucket
    policy_arn = aws_iam_policy.this.arn
  }
}