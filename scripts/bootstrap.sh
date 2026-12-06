#!/usr/bin/env bash
# Bootstrap del clúster por etapas o completo.
# Uso: scripts/bootstrap.sh <list|versions|all|etapa>
source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

require_cmd kubectl
require_cmd helm
check_context

# Namespaces de cada release (deben existir en namespaces.yaml)
NS_LBC="${NS_LBC:-kube-system}"
NS_CERT_MANAGER="${NS_CERT_MANAGER:-cert-manager}"
NS_EXTERNAL_SECRETS="${NS_EXTERNAL_SECRETS:-external-secrets}"
NS_TRAEFIK="${NS_TRAEFIK:-traefik}"

STAGES="namespaces storage lbc cert-manager external-secrets traefik"

usage() {
  cat <<'EOF'
Uso: bootstrap.sh <comando>

  list               Etapas y si aplican al ambiente activo
  versions           Verifica que las versiones de chart existen en sus repos
  all                Ejecuta todas las etapas en orden
  namespaces         Aplica kubernetes/namespaces/namespaces.yaml
  storage            StorageClass gp3 (solo prod)
  lbc                AWS Load Balancer Controller (solo prod)
  cert-manager       cert-manager y ClusterIssuers
  external-secrets   Operador External Secrets (los manifiestos van en external-secrets.sh)
  traefik            Traefik (solo prod)

Ejemplos
  VOTIUM_ENV=dev  bootstrap.sh namespaces
  VOTIUM_ENV=prod bootstrap.sh all
  VOTIUM_ENV=prod YES=1 bootstrap.sh lbc
EOF
}

add_repo() {
  helm repo add "$1" "$2" --force-update >/dev/null
  helm repo update "$1" >/dev/null
}

# helm_deploy <release> <chart> <namespace> <version> [args extra...]
helm_deploy() {
  local release="$1" chart="$2" namespace="$3" version="$4"
  shift 4
  [[ -n "$version" ]] || die "Versión sin definir para $release (revisa kubernetes/helm/versions.env)"
    helm upgrade --install "$release" "$chart" \
    --namespace "$namespace" --create-namespace --version "$version" \
    "$@" --wait --timeout 10m
}

# Devuelve 0 (y avisa) si la etapa no aplica a kind
skip_in_kind() {
  if is_kind; then
    warn "Etapa '$1' no aplica en $VOTIUM_ENV (kind). Se omite."
    return 0
  fi
  return 1
}

# ------------------------------------------------------------------
# Etapas
# ------------------------------------------------------------------
stage_namespaces() {
  log "Namespaces"
  confirm_prod "aplicar namespaces"
  kubectl apply -f "$K8S_DIR/namespaces/namespaces.yaml"
}

stage_storage() {
  skip_in_kind storage && return 0
  log "StorageClass"
  require_vars KMS_KEY_ARN

  local rendered
  rendered="$(mktemp)"
  trap 'rm -f "$rendered"' RETURN
  render_template "$K8S_DIR/storage/storageclass.yaml" "$rendered" KMS_KEY_ARN

  confirm_prod "aplicar la StorageClass"
  kubectl apply -f "$rendered"
  kubectl get storageclass
}

stage_lbc() {
  skip_in_kind lbc && return 0
  log "AWS Load Balancer Controller ${LBC_CHART_VERSION:-}"
  require_vars CLUSTER_NAME VPC_ID AWS_REGION

  local rendered
  rendered="$(mktemp)"
  trap 'rm -f "$rendered"' RETURN
  render_template "$HELM_DIR/aws-load-balancer-controller/values.yaml" "$rendered" CLUSTER_NAME AWS_REGION VPC_ID

  confirm_prod "instalar el AWS Load Balancer Controller"
  add_repo eks https://aws.github.io/eks-charts

  helm_deploy aws-load-balancer-controller eks/aws-load-balancer-controller \
    "$NS_LBC" "${LBC_CHART_VERSION:-}" \
    --values "$rendered"
}

stage_cert_manager() {
  log "cert-manager ${CERT_MANAGER_VERSION:-}"
  confirm_prod "instalar cert-manager y los ClusterIssuers"
  add_repo jetstack https://charts.jetstack.io

  helm_deploy cert-manager jetstack/cert-manager \
    "$NS_CERT_MANAGER" "${CERT_MANAGER_VERSION:-}" \
    --values "$HELM_DIR/cert-manager/values.yaml"

  kubectl get crd clusterissuers.cert-manager.io >/dev/null 2>&1 \
    || die "Faltan los CRDs de cert-manager. Revisa que values.yaml tenga crds.enabled=true."

  log "ClusterIssuers (el webhook puede tardar unos segundos)"
  local i
  for i in 1 2 3 4 5 6 7 8 9 10 11 12; do
    if kubectl apply -f "$HELM_DIR/cert-manager/cluster-issuers.yaml"; then
      return 0
    fi
    warn "Webhook aún no responde (intento $i/12). Reintentando en 10 s..."
    sleep 10
  done
  die "No se pudieron aplicar los ClusterIssuers."
}

stage_external_secrets() {
  log "External Secrets Operator ${EXTERNAL_SECRETS_VERSION:-}"
  confirm_prod "instalar External Secrets Operator"
  add_repo external-secrets https://charts.external-secrets.io

  helm_deploy external-secrets external-secrets/external-secrets \
    "$NS_EXTERNAL_SECRETS" "${EXTERNAL_SECRETS_VERSION:-}" \
    --values "$HELM_DIR/external-secrets/values.yaml"
}

stage_traefik() {
  skip_in_kind traefik && return 0
  log "Traefik ${TRAEFIK_CHART_VERSION:-}"

  local rendered
  rendered="$(mktemp)"
  trap 'rm -f "$rendered"' RETURN
  require_vars NLB_NAME NLB_SECURITY_GROUP_ID
  render_template "$HELM_DIR/traefik/values-eks.yaml" "$rendered" NLB_NAME NLB_SECURITY_GROUP_ID

  confirm_prod "instalar Traefik"

  kubectl -n "$NS_LBC" get deployment aws-load-balancer-controller >/dev/null 2>&1 \
    || die "El AWS Load Balancer Controller no está instalado. Ejecuta primero: bootstrap.sh lbc"
  kubectl -n "$NS_LBC" rollout status deployment/aws-load-balancer-controller --timeout=180s

  add_repo traefik https://traefik.github.io/charts
  helm_deploy traefik traefik/traefik \
    "$NS_TRAEFIK" "${TRAEFIK_CHART_VERSION:-}" \
    --values "$rendered"
}

# ------------------------------------------------------------------
# list / versions / all
# ------------------------------------------------------------------
cmd_list() {
  echo "Ambiente: $VOTIUM_ENV ($CLUSTER_TYPE)"
  local s
  for s in $STAGES; do
    case "$s" in
      storage|lbc|traefik)
        if is_kind; then echo "  $s  (omitida en kind)"; else echo "  $s"; fi ;;
      *) echo "  $s" ;;
    esac
  done
}

check_chart_version() {
  local repo_name="$1" repo_url="$2" chart="$3" version="$4"
  if [[ -z "$version" ]]; then
    echo "${C_RED}FAIL${C_RESET}  $chart: versión sin definir"
    return 1
  fi
  add_repo "$repo_name" "$repo_url"
  if helm search repo "$chart" --version "$version" -o json | grep -q '"name"'; then
    ok "$chart $version"
  else
    echo "${C_RED}FAIL${C_RESET}  $chart $version no existe. Versiones disponibles:"
    helm search repo "$chart" --versions | head -n 6
    return 1
  fi
}

cmd_versions() {
  local fails=0
  check_chart_version eks https://aws.github.io/eks-charts eks/aws-load-balancer-controller "${LBC_CHART_VERSION:-}" || fails=$((fails + 1))
  check_chart_version jetstack https://charts.jetstack.io jetstack/cert-manager "${CERT_MANAGER_VERSION:-}" || fails=$((fails + 1))
  check_chart_version external-secrets https://charts.external-secrets.io external-secrets/external-secrets "${EXTERNAL_SECRETS_VERSION:-}" || fails=$((fails + 1))
  check_chart_version traefik https://traefik.github.io/charts traefik/traefik "${TRAEFIK_CHART_VERSION:-}" || fails=$((fails + 1))
  check_chart_version prometheus-community https://prometheus-community.github.io/helm-charts prometheus-community/kube-prometheus-stack "${KPS_CHART_VERSION:-}" || fails=$((fails + 1))
  [[ "$fails" -eq 0 ]] || die "$fails versión(es) no válidas"
}

cmd_all() {
  confirm_prod "ejecutar TODAS las etapas del bootstrap"
  export YES=1
  local s
  for s in $STAGES; do
    "stage_${s//-/_}"
    echo
  done
  ok "Bootstrap completo en '$VOTIUM_ENV'"
}

CMD="${1:-help}"
case "$CMD" in
  help|-h|--help) usage ;;
  list)           cmd_list ;;
  versions)       cmd_versions ;;
  all)            cmd_all ;;
  namespaces|storage|lbc|cert-manager|external-secrets|traefik)
    "stage_${CMD//-/_}" ;;
  *)
    echo "Comando desconocido: $CMD" >&2
    echo >&2
    usage >&2
    exit 1 ;;
esac