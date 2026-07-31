#!/usr/bin/env bash
set -euo pipefail

KUBE_DIR="${KUBE_DIR:-kubernetes}"

validate_dir() {
  local dir="${KUBE_DIR}/$1"
  if [ -d "${dir}" ] && compgen -G "${dir}/*.yaml" >/dev/null; then
    echo "Validating ${1}..."
    kubectl apply --dry-run=client -f "${dir}/*.yaml"
  fi
}

validate_dir namespaces
validate_dir resource-quotas
validate_dir limit-ranges
validate_dir network-policies
validate_dir rbac
validate_dir ingress
validate_dir frontend
validate_dir backend
validate_dir database
validate_dir hyperledger-fabric

echo "All Kubernetes manifests valid"
