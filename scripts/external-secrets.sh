#!/usr/bin/env bash
# Gestiona los manifiestos de External Secrets (SecretStore y ExternalSecrets del namespace backend).
# Uso: scripts/external-secrets.sh <check|apply|status|refresh>
source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

require_cmd kubectl
check_context

ES_DIR="$K8S_DIR/external-secrets"
NS_APP="${NS_APP:-backend}"
NS_ES_OPERATOR="${NS_EXTERNAL_SECRETS:-external-secrets}"
STORE_FILE="$ES_DIR/secret-store.yaml"
STORE_NAME="${STORE_NAME:-aws-secretsmanager}"
SECRET_FILES="$ES_DIR/fabric-auditor.yaml $ES_DIR/fabric-writer.yaml $ES_DIR/votium-api-secret.yaml"

usage() {
  cat <<'EOF'
Uso: external-secrets.sh <comando>

  check     Verifica operador, Pod Identity y que los secrets existan en AWS Secrets Manager
  apply     Aplica SecretStore y ExternalSecrets y espera a que sincronicen
  status    Estado de SecretStore, ExternalSecrets y Secrets (solo nombres)
  refresh   Fuerza la sincronización inmediata de todos los ExternalSecrets

Solo aplica en prod (kind no tiene Secrets Manager).
EOF
}

# Nombres de secrets en AWS referenciados por los manifiestos
secret_keys() {
  # shellcheck disable=SC2086
  grep -hE '^[[:space:]]+key:' $SECRET_FILES | awk '{print $2}' | tr -d '"' | sort -u
}

# Propiedades JSON esperadas dentro de un secret
secret_props() {
  # shellcheck disable=SC2086
  awk -v k="$1" '
    /^[[:space:]]+key:/      { cur=$2; gsub(/"/, "", cur) }
    /^[[:space:]]+property:/ { if (cur == k) { p=$2; gsub(/"/, "", p); print p } }
  ' $SECRET_FILES | sort -u
}

skip_if_kind() {
  if is_kind; then
    warn "External Secrets usa AWS Secrets Manager: se omite en $VOTIUM_ENV (kind)."
    exit 0
  fi
}

require_operator() {
  kubectl get crd externalsecrets.external-secrets.io >/dev/null 2>&1 \
    || die "Faltan los CRDs de External Secrets. Ejecuta: bootstrap.sh external-secrets"
  kubectl -n "$NS_ES_OPERATOR" rollout status deployment/external-secrets --timeout=120s >/dev/null 2>&1 \
    || die "El operador no está listo en el namespace '$NS_ES_OPERATOR'."
  kubectl get ns "$NS_APP" >/dev/null 2>&1 \
    || die "No existe el namespace '$NS_APP'. Ejecuta: bootstrap.sh namespaces"
}

cmd_check() {
  skip_if_kind
  require_cmd aws
  require_vars AWS_REGION
  local fails=0 key props json p

  log "Operador"
  if kubectl get crd externalsecrets.external-secrets.io >/dev/null 2>&1; then ok "CRDs instalados"; else echo "${C_RED}FAIL${C_RESET}  faltan CRDs"; fails=$((fails + 1)); fi
  if kubectl -n "$NS_ES_OPERATOR" get deployment external-secrets >/dev/null 2>&1; then ok "deployment external-secrets"; else echo "${C_RED}FAIL${C_RESET}  operador no instalado"; fails=$((fails + 1)); fi

  log "Pod Identity"
  if kubectl -n kube-system get daemonset eks-pod-identity-agent >/dev/null 2>&1; then
    ok "agente eks-pod-identity-agent presente"
  else
    echo "${C_RED}FAIL${C_RESET}  no hay DaemonSet eks-pod-identity-agent (addon de EKS)"; fails=$((fails + 1))
  fi
  if [[ -n "${CLUSTER_NAME:-}" ]] && aws eks list-pod-identity-associations --cluster-name "$CLUSTER_NAME" \
      --namespace "$NS_ES_OPERATOR" --region "$AWS_REGION" --query 'associations[].serviceAccount' --output text 2>/dev/null | grep -q .; then
    ok "asociación de Pod Identity para el namespace $NS_ES_OPERATOR"
  else
    warn "No pude confirmar la asociación de Pod Identity (puede faltar el permiso eks:ListPodIdentityAssociations en el Bastion)."
  fi

  log "Secrets en AWS Secrets Manager ($AWS_REGION)"
  for key in $(secret_keys); do
    if aws secretsmanager describe-secret --secret-id "$key" --region "$AWS_REGION" >/dev/null 2>&1; then
      ok "$key"
    else
      echo "${C_RED}FAIL${C_RESET}  $key no existe o no hay permiso"; fails=$((fails + 1)); continue
    fi

    props="$(secret_props "$key")"
    [[ -n "$props" ]] || continue
    if ! command -v jq >/dev/null 2>&1; then
      warn "jq no instalado: no verifico las propiedades de $key"; continue
    fi
    if ! json="$(aws secretsmanager get-secret-value --secret-id "$key" --region "$AWS_REGION" \
        --query SecretString --output text 2>/dev/null)"; then
      warn "Sin permiso GetSecretValue: no verifico las propiedades de $key"; continue
    fi
    for p in $props; do
      if printf '%s' "$json" | jq -e --arg p "$p" 'has($p)' >/dev/null 2>&1; then
        ok "  propiedad $p"
      else
        echo "${C_RED}FAIL${C_RESET}    propiedad $p ausente en $key"; fails=$((fails + 1))
      fi
    done
  done

  [[ "$fails" -eq 0 ]] || die "$fails comprobación(es) fallaron"
  ok "Todo listo para aplicar"
}

cmd_apply() {
  skip_if_kind
  require_operator
  confirm_prod "aplicar SecretStore y ExternalSecrets en '$NS_APP'"

  log "SecretStore"
  local i
  for i in 1 2 3 4 5 6; do
    if kubectl apply -f "$STORE_FILE"; then break; fi
    warn "Webhook aún no responde (intento $i/6). Reintentando en 10 s..."
    sleep 10
    [[ "$i" -lt 6 ]] || die "No se pudo aplicar el SecretStore."
  done
  kubectl -n "$NS_APP" wait --for=condition=Ready "secretstore/$STORE_NAME" --timeout=120s \
    || die "El SecretStore no quedó Ready. Revisa: kubectl -n $NS_APP describe secretstore $STORE_NAME"

  log "ExternalSecrets"
  local f
  for f in $SECRET_FILES; do
    kubectl apply -f "$f"
  done
  kubectl -n "$NS_APP" wait --for=condition=Ready externalsecret --all --timeout=180s \
    || die "Algún ExternalSecret no sincronizó. Revisa: external-secrets.sh status"

  cmd_status
}

cmd_status() {
  skip_if_kind
  log "SecretStore y ExternalSecrets ($NS_APP)"
  kubectl -n "$NS_APP" get secretstore,externalsecret
  echo
  log "Secrets creados (solo nombres)"
  kubectl -n "$NS_APP" get secrets
}

cmd_refresh() {
  skip_if_kind
  confirm_prod "forzar la sincronización de los ExternalSecrets"
  kubectl -n "$NS_APP" annotate externalsecret --all "force-sync=$(date +%s)" --overwrite
  kubectl -n "$NS_APP" get externalsecret
}

case "${1:-help}" in
  help|-h|--help) usage ;;
  check)   cmd_check ;;
  apply)   cmd_apply ;;
  status)  cmd_status ;;
  refresh) cmd_refresh ;;
  *) echo "Comando desconocido: $1" >&2; echo >&2; usage >&2; exit 1 ;;
esac