#!/usr/bin/env bash
set -euo pipefail

echo "Running Terraform format check..."
terraform -chdir=terraform fmt -check -recursive

echo "Lint passed"
