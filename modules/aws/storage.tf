resource "aws_s3_bucket" "uploads" {
  count  = local.storage_create ? 1 : 0
  bucket = "${var.name}-uploads-${data.aws_caller_identity.current.account_id}"
  tags   = local.tags
}

resource "aws_s3_bucket_public_access_block" "uploads" {
  count                   = local.storage_create ? 1 : 0
  bucket                  = aws_s3_bucket.uploads[0].id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_versioning" "uploads" {
  count  = local.storage_create ? 1 : 0
  bucket = aws_s3_bucket.uploads[0].id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "uploads" {
  count  = local.storage_create ? 1 : 0
  bucket = aws_s3_bucket.uploads[0].id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

# Deleted uploads stay recoverable for storage.soft_delete_days as noncurrent versions.
resource "aws_s3_bucket_lifecycle_configuration" "uploads" {
  count  = local.storage_create ? 1 : 0
  bucket = aws_s3_bucket.uploads[0].id

  rule {
    id     = "soft-delete"
    status = "Enabled"

    filter {}

    noncurrent_version_expiration {
      noncurrent_days = max(1, local.storage_days)
    }
  }

  depends_on = [aws_s3_bucket_versioning.uploads]
}
