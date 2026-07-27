#!/usr/bin/env bash
set -euo pipefail

ENV="${ENV:-development}"
PLAN_FILE="${ENV}-plan.tfplan"

if [ ! -f "terraform/${PLAN_FILE}" ]; then
  echo "Plan file not found: terraform/${PLAN_FILE}"
  echo "Run 'scripts/plan.sh' first"
  exit 1
fi

echo "Applying Terraform plan for environment: ${ENV}"
terraform -chdir=terraform apply "${PLAN_FILE}"

echo "Apply complete"
