#!/usr/bin/env bash
set -euo pipefail

ENV="${ENV:-development}"
BACKEND_CONFIG="${BACKEND_CONFIG:-../templates/backend.hcl.example}"

echo "Initializing Terraform for environment: ${ENV}"
terraform -chdir=terraform init \
  -backend-config="${BACKEND_CONFIG}" \
  -backend-config="key=environments/${ENV}/terraform.tfstate" \
  -reconfigure

echo "Init complete"
