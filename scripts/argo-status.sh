#!/usr/bin/env bash
set -euo pipefail

ENV="${ENV:-development}"
NS="argocd"
APP="${1:-all}"

echo "Argo CD Applications (${ENV}):"
echo ""

if [ "${APP}" = "all" ]; then
  kubectl -n "${NS}" get applications
else
  kubectl -n "${NS}" get application "${APP}" -o wide
fi

echo ""
echo "Status complete for environment: ${ENV}"