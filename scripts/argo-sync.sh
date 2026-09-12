#!/usr/bin/env bash
set -euo pipefail

ENV="${ENV:-development}"
NS="argocd"
APP="${1:-all}"

# Trigger implicit: con 'operation.sync' pedimos a Argo CD que reconcilie la
# Application (equivalente a 'argocd app sync') usando solo kubectl, sin el CLI.
trigger_sync() {
  local app="$1"
  echo "== Syncing ${app} =="
  kubectl -n "${NS}" patch application "${app}" --type merge -p \
    '{"operation":{"sync":{"revision":"","prune":true}}}'
}

wait_sync() {
  local app="$1"
  local i=0
  while true; do
    i=$((i + 1))
    local sync health
    sync="$(kubectl -n "${NS}" get application "${app}" -o jsonpath='{.status.sync.status}' 2>/dev/null || echo '')"
    health="$(kubectl -n "${NS}" get application "${app}" -o jsonpath='{.status.health.status}' 2>/dev/null || echo '')"
    if [ "${sync}" = "Synced" ] && [ "${health}" = "Healthy" ]; then
      echo "    ${app}: Synced / Healthy"
      return 0
    fi
    if [ "${sync}" = "OutOfSync" ]; then
      trigger_sync "${app}"
    fi
    echo "    ${app}: sync=${sync} health=${health} (esperando... ${i})"
    [ "${i}" -ge 60 ] && { echo "    TIMEOUT esperando a ${app}"; return 1; }
    sleep 5
  done
}

if [ "${APP}" = "all" ]; then
  APPS=$(kubectl -n "${NS}" get applications -o jsonpath='{.items[*].metadata.name}')
  for app in ${APPS}; do
    trigger_sync "${app}"
    wait_sync "${app}"
  done
else
  trigger_sync "${APP}"
  wait_sync "${APP}"
fi

echo "Sync complete for environment: ${ENV}"