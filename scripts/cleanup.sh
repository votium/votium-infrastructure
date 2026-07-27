#!/usr/bin/env bash
set -euo pipefail

TF_STATE_BUCKET="${TF_STATE_BUCKET:-votium-terraform-state}"
TF_LOCK_TABLE="${TF_LOCK_TABLE:-votium-terraform-locks}"

echo "WARNING: This will delete the Terraform backend resources."
echo "Only run this after terraform destroy has completed."
read -rp "Are you sure? (yes/no): " CONFIRM

if [ "${CONFIRM}" != "yes" ]; then
  echo "Aborting."
  exit 1
fi

echo "Deleting DynamoDB table: ${TF_LOCK_TABLE}"
aws dynamodb delete-table --table-name "${TF_LOCK_TABLE}" 2>/dev/null || echo "Table not found"

echo "Deleting S3 bucket: ${TF_STATE_BUCKET}"
aws s3 rm "s3://${TF_STATE_BUCKET}" --recursive 2>/dev/null || echo "Bucket empty or not found"
aws s3api delete-bucket --bucket "${TF_STATE_BUCKET}" 2>/dev/null || echo "Bucket not found"

echo "Cleanup complete"
