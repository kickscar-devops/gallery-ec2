resource "aws_s3_bucket" "this" {
  bucket        = local.s3bucket.bucket
  force_destroy = local.s3bucket.force_destroy

  tags = {
    Name = "${local.namespace}-s3bucket-${local.s3bucket.name}"
  }
}

resource "aws_s3_bucket_public_access_block" "this" {
  bucket = aws_s3_bucket.this.id

  block_public_acls       = local.s3bucket.public_access_block.block_public_acls
  block_public_policy     = local.s3bucket.public_access_block.block_public_policy
  ignore_public_acls      = local.s3bucket.public_access_block.ignore_public_acls
  restrict_public_buckets = local.s3bucket.public_access_block.restrict_public_buckets
}

resource "aws_s3_bucket_policy" "this" {
  bucket = aws_s3_bucket.this.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "PublicReadImages"
      Effect    = "Allow"
      Principal = "*"
      Action    = ["s3:GetObject"]
      Resource  = ["arn:aws:s3:::${local.s3bucket.bucket}/images/*"]
    }]
  })

  depends_on = [aws_s3_bucket_public_access_block.this]
}

resource "aws_iam_policy" "this" {
  name = "${local.namespace}-iampolicy-s3bucket-readwrite"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["s3:ListBucket"]
      Resource = ["arn:aws:s3:::${local.s3bucket.bucket}"]
      }, {
      Effect   = "Allow"
      Action   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
      Resource = ["arn:aws:s3:::${local.s3bucket.bucket}/*"]
    }]
  })
}
