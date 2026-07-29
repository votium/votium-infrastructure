#!/usr/bin/env bash
set -euo pipefail

ENV="${ENV:-development}"
CLUSTER_NAME="${CLUSTER_NAME:-votium-${ENV}-eks}"
REGION="${REGION:-us-east-2}"

aws eks update-kubeconfig   --region "${REGION}"   --name "${CLUSTER_NAME}"   --profile "${AWS_PROFILE:-default}"

echo "kubeconfig updated for cluster: ${CLUSTER_NAME}"
