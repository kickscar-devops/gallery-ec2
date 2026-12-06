data "aws_ami" "amazon_linux" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-2023.*-x86_64"]
  }
}

data "aws_iam_policy_document" "ec2_assume_role" {
  statement {
    actions = ["sts:AssumeRole"]
    effect  = "Allow"

    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

data "aws_iam_policy" "ssm_instance_core" {
  name = "AmazonSSMManagedInstanceCore"
}

# data "aws_iam_policy_document" "s3_bucket_readwrite" {
#   statement {
#     actions   = ["s3:PutObject", "s3:GetObject", "s3:ListBucket", "s3:DeleteObject"]
#     effect    = "Allow"
#     resources = ["arn:aws:s3:::tf-core-gallery-bucket", "arn:aws:s3:::tf-core-gallery-bucket/*"]
#   }
# }

