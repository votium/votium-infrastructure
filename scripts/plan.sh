#!/usr/bin/env bash
set -euo pipefail

ENV="${ENV:-development}"

echo "Planning Terraform for environment: ${ENV}"
terraform -chdir=terraform plan \
  -var-file="environment/${ENV}/terraform.tfvars" \
  -out="${ENV}-plan.tfplan"

echo "Plan saved to: ${ENV}-plan.tfplan"
