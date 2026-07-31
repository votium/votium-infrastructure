#!/usr/bin/env bash
set -euo pipefail

KUBE_DIR="${KUBE_DIR:-kubernetes}"

echo "WARNING: This will delete the base Kubernetes structure (namespaces included)"
read -rp "Type 'yes' to confirm: " CONFIRM

if [ "${CONFIRM}" != "yes" ]; then
  echo "Confirmation failed. Aborting."
  exit 1
fi

delete_dir() {
  local dir="${KUBE_DIR}/$1"
  if [ -d "${dir}" ] && compgen -G "${dir}/*.yaml" >/dev/null; then
    echo "Deleting ${1}..."
    kubectl delete -f "${dir}/*.yaml"
  fi
}

delete_dir hyperledger-fabric
delete_dir database
delete_dir backend
delete_dir frontend
delete_dir ingress
delete_dir rbac
delete_dir network-policies
delete_dir limit-ranges
delete_dir resource-quotas
delete_dir namespaces

echo "Kubernetes base structure deleted"
