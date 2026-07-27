#!/usr/bin/env bash
set -euo pipefail

TF_STATE_BUCKET="${TF_STATE_BUCKET:-votium-terraform-state-dev}"
TF_LOCK_TABLE="${TF_LOCK_TABLE:-votium-terraform-locks-dev}"
REGION="${REGION:-us-east-2}"

echo "Creating S3 bucket for Terraform state: ${TF_STATE_BUCKET}"
aws s3api create-bucket \
  --bucket "${TF_STATE_BUCKET}" \
  --region "${REGION}" \
  --create-bucket-configuration LocationConstraint="${REGION}" 2>/dev/null || echo "Bucket already exists"

aws s3api put-bucket-versioning \
  --bucket "${TF_STATE_BUCKET}" \
  --versioning-configuration Status=Enabled

aws s3api put-bucket-encryption \
  --bucket "${TF_STATE_BUCKET}" \
  --server-side-encryption-configuration '{
    "Rules": [
      {
        "ApplyServerSideEncryptionByDefault": {
          "SSEAlgorithm": "AES256"
        }
      }
    ]
  }'

aws s3api put-public-access-block \
  --bucket "${TF_STATE_BUCKET}" \
  --public-access-block-configuration '{
    "BlockPublicAcls": true,
    "IgnorePublicAcls": true,
    "BlockPublicPolicy": true,
    "RestrictPublicBuckets": true
  }'

echo "Creating DynamoDB table for state locking: ${TF_LOCK_TABLE}"
aws dynamodb create-table \
  --table-name "${TF_LOCK_TABLE}" \
  --attribute-definitions AttributeName=LockID,AttributeType=S \
  --key-schema AttributeName=LockID,KeyType=HASH \
  --billing-mode PAY_PER_REQUEST \
  --region "${REGION}" 2>/dev/null || echo "Table already exists"

echo "Bootstrap complete"
