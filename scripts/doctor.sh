#!/usr/bin/env bash
# Verifica herramientas, configuración y acceso al clúster del ambiente activo.
# Uso: VOTIUM_ENV=dev scripts/doctor.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

FAILS=0
fail() { echo "${C_RED}FAIL${C_RESET}  $*"; FAILS=$((FAILS + 1)); }

check_tool() {
  local name="$1" required="$2"
  if command -v "$name" >/dev/null 2>&1; then
    ok "$name"
  elif [[ "$required" == "required" ]]; then
    fail "$name no está instalado"
  else
    warn "$name no está instalado (opcional)"
  fi
}

log "Configuración"
print_config
echo

log "Herramientas"
check_tool kubectl required
check_tool helm required
if is_kind; then
  check_tool kind optional
  check_tool docker optional
else
  check_tool aws required
fi
check_tool node optional
check_tool k6 optional
echo

if is_prod; then
  log "Datos de infraestructura (cluster.env)"
  if [[ -f "$CLUSTER_ENV_FILE" ]]; then
    ok "$CLUSTER_ENV_FILE"
  else
    fail "falta $CLUSTER_ENV_FILE (ejecuta sync-cluster-env)"
  fi
  for v in AWS_REGION CLUSTER_NAME VPC_ID NLB_NAME NLB_SECURITY_GROUP_ID KMS_KEY_ARN ECR_REGISTRY; do
    if [[ -n "${!v:-}" ]]; then ok "$v definida"; else fail "$v sin definir"; fi
  done
  echo
fi

log "Versiones definidas"
for v in CERT_MANAGER_VERSION KPS_CHART_VERSION LBC_CHART_VERSION TRAEFIK_CHART_VERSION EXTERNAL_SECRETS_VERSION; do
  if [[ -n "${!v:-}" ]]; then ok "$v=${!v}"; else fail "$v sin definir"; fi
done
echo

log "Archivos del repo"
for f in kubernetes/namespaces/namespaces.yaml \
         kubernetes/helm/versions.env \
         kubernetes/helm/kube-prometheus-stack/values.yaml \
         kubernetes/monitoring/dashboards/kustomization.yaml; do
  if [[ -f "$ROOT_DIR/$f" ]]; then ok "$f"; else fail "falta $f"; fi
done
echo

log "Clúster"
CTX="$(kubectl config current-context 2>/dev/null || true)"
if [[ -z "$CTX" ]]; then
  fail "kubectl sin contexto activo"
else
  # shellcheck disable=SC2254
  case "$CTX" in
    $KUBE_CONTEXT_PATTERN) ok "contexto '$CTX' coincide con el ambiente $VOTIUM_ENV" ;;
    *) fail "contexto '$CTX' NO coincide con '$KUBE_CONTEXT_PATTERN'" ;;
  esac
  if kubectl get ns >/dev/null 2>&1; then
    ok "el API server responde"
    if kubectl get storageclass "$STORAGE_CLASS" >/dev/null 2>&1; then
      ok "StorageClass '$STORAGE_CLASS' existe"
    else
      warn "StorageClass '$STORAGE_CLASS' no existe todavía (la crea la etapa de bootstrap en prod)"
    fi
  else
    fail "no se pudo consultar el clúster"
  fi
fi
echo

if [[ "$FAILS" -eq 0 ]]; then
  ok "Todo listo para el ambiente '$VOTIUM_ENV'"
else
  die "$FAILS comprobación(es) fallaron"
fi