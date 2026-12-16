resource "aws_s3_bucket" "documents" {
  bucket_prefix = "claimdesk-documents-"

  tags = {
    purpose = "claim documents"
  }
}

output "documents_bucket" {
  description = "Name of the bucket for claim documents"
  value       = aws_s3_bucket.documents.bucket
}
