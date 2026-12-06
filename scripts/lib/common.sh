#!/usr/bin/env bash
# Librería común. Se importa con:
#   source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"
# Compatible con bash 3.2 (macOS) y bash 5 (Bastion).

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  echo "Este archivo se importa con 'source', no se ejecuta." >&2
  exit 1
fi

set -euo pipefail

# ------------------------------------------------------------------
# Rutas
# ------------------------------------------------------------------
LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPTS_DIR="$(dirname "$LIB_DIR")"
ROOT_DIR="$(dirname "$SCRIPTS_DIR")"
K8S_DIR="$ROOT_DIR/kubernetes"
HELM_DIR="$K8S_DIR/helm"

# ------------------------------------------------------------------
# Mensajes
# ------------------------------------------------------------------
if [[ -t 1 ]]; then
  C_RED=$'\033[31m'; C_GREEN=$'\033[32m'; C_YELLOW=$'\033[33m'; C_BLUE=$'\033[34m'; C_RESET=$'\033[0m'
else
  C_RED=""; C_GREEN=""; C_YELLOW=""; C_BLUE=""; C_RESET=""
fi

log()  { echo "${C_BLUE}==>${C_RESET} $*"; }
ok()   { echo "${C_GREEN}OK${C_RESET}  $*"; }
warn() { echo "${C_YELLOW}AVISO${C_RESET}  $*" >&2; }
die()  { echo "${C_RED}ERROR${C_RESET}  $*" >&2; exit 1; }

# ------------------------------------------------------------------
# Utilidades
# ------------------------------------------------------------------
require_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "Falta el comando '$1'. Instálalo antes de continuar."
}

confirm() {
  local msg="$1" answer
  if [[ "${YES:-0}" == "1" ]]; then
    return 0
  fi
  read -r -p "$msg [y/N] " answer
  [[ "$answer" == "y" || "$answer" == "Y" ]]
}

# ------------------------------------------------------------------
# Ambiente: VOTIUM_ENV=dev (kind) | prod (EKS). Por defecto dev.
# Orden de carga (el último gana):
#   kubernetes/helm/versiones.env -> scripts/env/<ambiente>.env -> .env en la raíz
# ------------------------------------------------------------------
VOTIUM_ENV="${VOTIUM_ENV:-dev}"

case "$VOTIUM_ENV" in
  dev|prod) ;;
  *) die "VOTIUM_ENV debe ser 'dev' o 'prod' (recibido: '$VOTIUM_ENV')" ;;
esac

is_prod() { [[ "$VOTIUM_ENV" == "prod" ]]; }
is_kind() { [[ "${CLUSTER_TYPE:-}" == "kind" ]]; }

CLUSTER_ENV_FILE="${CLUSTER_ENV_FILE:-$HOME/cluster.env}"

load_config() {
  local file files
  files=("$HELM_DIR/versions.env" "$SCRIPTS_DIR/env/$VOTIUM_ENV.env")
  if is_prod; then
    files+=("$CLUSTER_ENV_FILE")
  fi
  files+=("$ROOT_DIR/.env")

  for file in "${files[@]}"; do
    if [[ -f "$file" ]]; then
      set -a
      # shellcheck disable=SC1090
      source "$file"
      set +a
    fi
  done
}

# require_vars VAR1 VAR2 ... : aborta si falta alguna, indicando cómo obtenerlas
require_vars() {
  local var missing=()
  for var in "$@"; do
    [[ -n "${!var:-}" ]] || missing+=("$var")
  done
  if [[ ${#missing[@]} -gt 0 ]]; then
    die "Faltan variables: ${missing[*]}. En prod vienen de cluster.env (ejecuta sync-cluster-env; ruta esperada: $CLUSTER_ENV_FILE)."
  fi
}

load_config

# ------------------------------------------------------------------
# Guardas de seguridad
# ------------------------------------------------------------------
check_context() {
  local current
  current="$(kubectl config current-context 2>/dev/null)" || die "kubectl no tiene un contexto activo."

  # shellcheck disable=SC2254
  case "$current" in
    $KUBE_CONTEXT_PATTERN) ;;
    *) die "Ambiente '$VOTIUM_ENV' espera un contexto '$KUBE_CONTEXT_PATTERN', pero el activo es '$current'." ;;
  esac

  if is_prod && [[ -n "${CLUSTER_NAME:-}" && "$current" != *"/$CLUSTER_NAME" ]]; then
    die "El contexto activo ('$current') no corresponde al clúster '$CLUSTER_NAME'."
  fi
}

# Acciones que modifican el clúster: en prod piden confirmación (YES=1 la omite)
confirm_prod() {
  if is_prod; then
    local current
    current="$(kubectl config current-context)"
    confirm "PRODUCCIÓN ($current): $1. ¿Continuar?" || die "Cancelado."
  fi
}

# render_template <origen> <destino> VAR1 VAR2 ...
# Sustituye ${VAR} por su valor. Aborta si falta alguna variable
# o si queda algún ${...} sin resolver en el resultado.
render_template() {
  local src="$1" out="$2"
  shift 2
  local expr=() var val
  for var in "$@"; do
    val="${!var:-}"
    [[ -n "$val" ]] || die "Variable $var sin definir (la necesita $(basename "$src"))"
    val="${val//\\/\\\\}"; val="${val//&/\\&}"; val="${val//|/\\|}"
    expr+=(-e "s|\\\${$var}|$val|g")
  done
  sed ${expr[@]+"${expr[@]}"} "$src" > "$out"
  if grep -n '\${' "$out" >&2; then
    die "Quedan variables sin resolver en $(basename "$src") (líneas arriba)"
  fi
}

print_config() {
  echo "Ambiente:          $VOTIUM_ENV ($CLUSTER_TYPE)"
  echo "Contexto esperado: $KUBE_CONTEXT_PATTERN"
  echo "Contexto activo:   $(kubectl config current-context 2>/dev/null || echo '<ninguno>')"
  echo "StorageClass:      $STORAGE_CLASS"
  echo "Región AWS:        ${AWS_REGION:-<sin definir>}"
  echo "ECR:               ${ECR_REGISTRY:-<sin definir>}"
  echo "Versiones:"
  echo "  cert-manager:     ${CERT_MANAGER_VERSION:-<sin definir>}"
  echo "  kube-prom-stack:  ${KPS_CHART_VERSION:-<sin definir>}"
  echo "  lb-controller:    ${LBC_CHART_VERSION:-<sin definir>}"
  echo "  traefik:          ${TRAEFIK_CHART_VERSION:-<sin definir>}"
  echo "  external-secrets: ${EXTERNAL_SECRETS_VERSION:-<sin definir>}"
}