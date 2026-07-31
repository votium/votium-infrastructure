#!/usr/bin/env bash
set -euo pipefail

KUBE_DIR="${KUBE_DIR:-kubernetes}"

apply_dir() {
  local dir="${KUBE_DIR}/$1"
  if [ -d "${dir}" ] && compgen -G "${dir}/*.yaml" >/dev/null; then
    echo "Applying ${1}..."
    kubectl apply -f "${dir}/*.yaml"
  fi
}

apply_dir namespaces
apply_dir resource-quotas
apply_dir limit-ranges
apply_dir network-policies
apply_dir rbac
apply_dir ingress
apply_dir frontend
apply_dir backend
apply_dir database
apply_dir hyperledger-fabric

echo "Kubernetes base structure applied"
