# Created by Terraform so that retention is set and the group is deleted with the environment.
resource "aws_cloudwatch_log_group" "containers" {
  count             = var.features.fluent_bit ? 1 : 0
  name              = "/aws/eks/${var.name}/containers"
  retention_in_days = var.log_retention_days
}

################################################################################
# Velero backups
################################################################################

resource "aws_s3_bucket" "backup" {
  count         = var.features.velero ? 1 : 0
  bucket        = "${var.name}-velero-${local.account_id}"
  force_destroy = var.profile == "sandbox"
}

resource "aws_s3_bucket_versioning" "backup" {
  count  = var.features.velero ? 1 : 0
  bucket = aws_s3_bucket.backup[0].id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "backup" {
  count  = var.features.velero ? 1 : 0
  bucket = aws_s3_bucket.backup[0].id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "backup" {
  count                   = var.features.velero ? 1 : 0
  bucket                  = aws_s3_bucket.backup[0].id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_lifecycle_configuration" "backup" {
  count  = var.features.velero ? 1 : 0
  bucket = aws_s3_bucket.backup[0].id
  rule {
    id     = "expire"
    status = "Enabled"
    filter {}
    expiration {
      days = var.backup_retention_days
    }
    noncurrent_version_expiration {
      noncurrent_days = 7
    }
    abort_incomplete_multipart_upload {
      days_after_initiation = 3
    }
  }
  depends_on = [aws_s3_bucket_versioning.backup]
}
