#!/usr/bin/env bash
# kube-prometheus-stack (Prometheus + Grafana) y dashboards propios.
# Uso: scripts/monitoring.sh <install|dashboards|status|password|grafana|delete>
source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

require_cmd kubectl
require_cmd helm
check_context

NS_MON="${NS_MONITORING:-monitoring}"
RELEASE="monitoring"
KPS_DIR="$HELM_DIR/kube-prometheus-stack"
DASHBOARDS_DIR="$K8S_DIR/monitoring/dashboards"
SECRET_NAME="grafana-admin"
GRAFANA_PORT="${GRAFANA_PORT:-3100}"

usage() {
  cat <<'EOF'
Uso: monitoring.sh <comando>

  install      Namespace, secret de Grafana, kube-prometheus-stack y dashboards
  dashboards   Aplica solo los dashboards propios (el sidecar los recarga en ~1 min)
  status       Pods, PVC y dashboards cargados
  password     Muestra usuario y contraseña de Grafana
  grafana      Port-forward a Grafana (GRAFANA_PORT, por defecto 3100)
  delete       Desinstala y elimina los volúmenes (en prod libera el EBS)

Variables
  GRAFANA_ADMIN_PASSWORD   Contraseña inicial (solo si el secret aún no existe)
  GRAFANA_PORT             Puerto local del port-forward
EOF
}

ensure_namespace() {
  kubectl apply -f "$K8S_DIR/namespaces/namespaces.yaml" >/dev/null
}

# La contraseña solo se fija si el secret no existe o si defines GRAFANA_ADMIN_PASSWORD
ensure_grafana_secret() {
  if [[ -z "${GRAFANA_ADMIN_PASSWORD:-}" ]] && kubectl -n "$NS_MON" get secret "$SECRET_NAME" >/dev/null 2>&1; then
    ok "secret $SECRET_NAME ya existe (se conserva)"
    return 0
  fi
  local pass="${GRAFANA_ADMIN_PASSWORD:-}"
  if [[ -z "$pass" ]]; then
    if is_kind; then
      pass="admin-kind"
    else
      pass="$(head -c 24 /dev/urandom | base64 | tr -d '/+=')"
    fi
  fi
  kubectl -n "$NS_MON" create secret generic "$SECRET_NAME" \
    --from-literal=admin-user=admin --from-literal=admin-password="$pass" \
    --dry-run=client -o yaml | kubectl apply -f - >/dev/null
  ok "secret $SECRET_NAME creado (consúltalo con: monitoring.sh password)"
}

cmd_dashboards() {
  [[ -f "$DASHBOARDS_DIR/kustomization.yaml" ]] || die "Falta $DASHBOARDS_DIR/kustomization.yaml"
  ensure_namespace
  kubectl apply -k "$DASHBOARDS_DIR"
  kubectl -n "$NS_MON" get configmap -l grafana_dashboard=1
}

cmd_install() {
  require_vars KPS_CHART_VERSION
  local values_args=(--values "$KPS_DIR/values.yaml")

  if [[ -n "${MONITORING_VALUES_OVERLAY:-}" ]]; then
    [[ -f "$KPS_DIR/$MONITORING_VALUES_OVERLAY" ]] || die "Falta $KPS_DIR/$MONITORING_VALUES_OVERLAY"
    values_args+=(--values "$KPS_DIR/$MONITORING_VALUES_OVERLAY")
  fi

  kubectl get storageclass "$STORAGE_CLASS" >/dev/null 2>&1 \
    || die "Falta la StorageClass '$STORAGE_CLASS'. En prod ejecuta: bootstrap.sh storage"

  confirm_prod "instalar kube-prometheus-stack $KPS_CHART_VERSION"

  log "Namespace y secret"
  ensure_namespace
  ensure_grafana_secret

  log "kube-prometheus-stack $KPS_CHART_VERSION"
  helm repo add prometheus-community https://prometheus-community.github.io/helm-charts --force-update >/dev/null
  helm repo update prometheus-community >/dev/null
  helm upgrade --install "$RELEASE" prometheus-community/kube-prometheus-stack \
    --namespace "$NS_MON" --version "$KPS_CHART_VERSION" \
    "${values_args[@]}" --wait --timeout 15m

  log "Dashboards"
  cmd_dashboards

  echo
  cmd_status
}

cmd_status() {
  kubectl get ns "$NS_MON" >/dev/null 2>&1 || die "No existe el namespace '$NS_MON'. Ejecuta: monitoring.sh install"
  log "Pods y PVC ($NS_MON)"
  kubectl -n "$NS_MON" get pods,pvc
  echo
  log "Dashboards propios"
  kubectl -n "$NS_MON" get configmap -l grafana_dashboard=1 2>/dev/null || true
  echo
  log "Release"
  helm -n "$NS_MON" list
}

cmd_password() {
  kubectl -n "$NS_MON" get secret "$SECRET_NAME" >/dev/null 2>&1 \
    || die "No existe el secret $SECRET_NAME. Ejecuta: monitoring.sh install"
  echo "Usuario:    $(kubectl -n "$NS_MON" get secret "$SECRET_NAME" -o jsonpath='{.data.admin-user}' | base64 -d)"
  echo "Contraseña: $(kubectl -n "$NS_MON" get secret "$SECRET_NAME" -o jsonpath='{.data.admin-password}' | base64 -d)"
}

cmd_grafana() {
  kubectl -n "$NS_MON" get svc monitoring-grafana >/dev/null 2>&1 \
    || die "No existe el servicio monitoring-grafana. Ejecuta: monitoring.sh install"
  echo "Grafana en http://localhost:$GRAFANA_PORT (Ctrl+C para cerrar)"
  if is_prod; then
    echo "Estás en el Bastion: usa un túnel (SSM port forwarding) hacia el puerto $GRAFANA_PORT para abrirlo desde tu PC."
  fi
  kubectl -n "$NS_MON" port-forward svc/monitoring-grafana "$GRAFANA_PORT:80"
}

# gp3 tiene reclaimPolicy Retain: sin este paso el volumen EBS queda huérfano y cobrando
cmd_delete() {
  confirm_prod "DESINSTALAR el monitoreo y BORRAR sus volúmenes (se pierde el historial)"
  helm uninstall "$RELEASE" --namespace "$NS_MON" --wait 2>/dev/null || true
  kubectl delete -k "$DASHBOARDS_DIR" --ignore-not-found >/dev/null 2>&1 || true

  local pvs pv
  pvs="$(kubectl get pv -o jsonpath='{range .items[?(@.spec.claimRef.namespace=="'"$NS_MON"'")]}{.metadata.name}{"\n"}{end}')"
  for pv in $pvs; do
    kubectl patch pv "$pv" -p '{"spec":{"persistentVolumeReclaimPolicy":"Delete"}}'
  done
  kubectl -n "$NS_MON" delete pvc --all --wait --ignore-not-found
  for pv in $pvs; do
    kubectl wait --for=delete "pv/$pv" --timeout=180s || warn "El PV $pv sigue existiendo: revisa y bórralo en AWS si es necesario."
  done
  kubectl delete namespace "$NS_MON" --ignore-not-found
  ok "Monitoreo eliminado (los CRDs del operador se conservan)"
}

case "${1:-help}" in
  help|-h|--help) usage ;;
  install)    cmd_install ;;
  dashboards) cmd_dashboards ;;
  status)     cmd_status ;;
  password)   cmd_password ;;
  grafana)    cmd_grafana ;;
  delete)     cmd_delete ;;
  *) echo "Comando desconocido: $1" >&2; echo >&2; usage >&2; exit 1 ;;
esac
