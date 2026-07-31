#!/usr/bin/env bash
set -euo pipefail

ACTION="${1:-all}"
NAMESPACES="ingress frontend backend database hyperledger-fabric"

case "${ACTION}" in
  cluster)
    kubectl cluster-info
    kubectl get nodes
    ;;
  namespaces)
    kubectl get namespaces
    ;;
  policies)
    kubectl get networkpolicies -A
    ;;
  workloads)
    for ns in ${NAMESPACES}; do
      echo "== ${ns} =="
      kubectl get deployments,statefulsets,services -n "${ns}"
    done
    ;;
  all)
    "${0}" cluster
    "${0}" namespaces
    "${0}" policies
    "${0}" workloads
    ;;
  *)
    echo "Usage: $0 [cluster|namespaces|policies|workloads|all]"
    exit 1
    ;;
esac
