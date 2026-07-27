#!/usr/bin/env bash
set -euo pipefail

ENV="${ENV:-development}"

echo "WARNING: This will destroy all resources for environment: ${ENV}"
read -rp "Type the environment name to confirm: " CONFIRM

if [ "${CONFIRM}" != "${ENV}" ]; then
  echo "Confirmation failed. Aborting."
  exit 1
fi

terraform -chdir=terraform destroy \
  -var-file="environment/${ENV}/terraform.tfvars"

echo "Destroy complete"
