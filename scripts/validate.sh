#!/usr/bin/env bash
set -euo pipefail

echo "Validating Terraform configuration..."
terraform -chdir=terraform validate

echo "Checking format..."
terraform -chdir=terraform fmt -check -recursive

echo "Validation passed"
