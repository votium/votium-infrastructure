#!/usr/bin/env bash
# Ciclo de vida de backend y frontend (solo prod).
# Uso: scripts/app.sh <comando> [backend|frontend] [version]
source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

require_cmd kubectl
check_context

# La versión desplegada se guarda en el Bastion, fuera del repo
APP_STATE_FILE="${APP_STATE_FILE:-$HOME/.votium/app-versions.env}"
ECR_REPO_PREFIX="${ECR_REPO_PREFIX:-votium}"
MIGRATION_TIMEOUT_S="${MIGRATION_TIMEOUT_S:-300}"
ROLLOUT_TIMEOUT="${ROLLOUT_TIMEOUT:-300s}"

# Manifiestos por app, en orden de aplicación (migration-job se trata aparte)
BACKEND_PRE="limit-range resource-quota service-account configmap rds-ca-configmap service"
BACKEND_POST="deployment hpa ingress"
FRONTEND_PRE="limit-range resource-quota service"
FRONTEND_POST="deployment hpa pdb ingress"

usage() {
  cat <<'EOF'
Uso: app.sh <comando> [app] [version]

  deploy <app> [version]   Aplica manifiestos (backend: migra antes) y espera el rollout.
                           Sin versión usa la guardada en ~/.votium/app-versions.env
  rollback <app>           Vuelve a la versión anterior (no migra ni revierte la BD)
  migrate [version]        Solo el job de migración de Prisma (backend)
  tags <app>               Últimas imágenes en ECR
  versions                 Versión guardada vs versión corriendo en el clúster
  status [app]             Deployments, pods, HPA e ingress
  render <app> [version]   Rinde los manifiestos a un directorio temporal (no toca el clúster)
  delete <app>             Elimina los recursos de la app

app = backend | frontend

Variables
  SKIP_MIGRATION=1         En deploy backend, omite el job de migración
  YES=1                    Omite la confirmación de prod

Ejemplos
  VOTIUM_ENV=prod app.sh deploy backend v1.0.5
  VOTIUM_ENV=prod app.sh rollback frontend
EOF
}

# ------------------------------------------------------------------
# Utilidades
# ------------------------------------------------------------------
validate_app() {
  case "${1:-}" in
    backend|frontend) ;;
    *) die "Indica la app: backend | frontend" ;;
  esac
}

upper() { echo "$1" | tr 'a-z' 'A-Z'; }

state_get() {
  [[ -f "$APP_STATE_FILE" ]] || return 0
  grep -E "^$1=" "$APP_STATE_FILE" | tail -n 1 | cut -d= -f2- || true
}

state_set() {
  local key="$1" val="$2" tmp
  mkdir -p "$(dirname "$APP_STATE_FILE")"
  touch "$APP_STATE_FILE"
  tmp="$(mktemp)"
  { grep -vE "^$key=" "$APP_STATE_FILE" || true; } > "$tmp"
  echo "$key=$val" >> "$tmp"
  mv "$tmp" "$APP_STATE_FILE"
}

resolve_version() {
  local app="$1" arg="${2:-}" version
  if [[ -n "$arg" ]]; then
    version="$arg"
  else
    version="$(state_get "$(upper "$app")_VERSION")"
  fi
  [[ -n "$version" ]] || die "No hay versión guardada para $app. Indícala: app.sh deploy $app v1.0.0"
  [[ "$version" =~ ^[A-Za-z0-9._-]+$ ]] || die "Versión inválida: '$version'"
  echo "$version"
}

check_image() {
  local app="$1" version="$2" err
  if ! command -v aws >/dev/null 2>&1; then
    warn "aws CLI no disponible: no verifico que $app:$version exista en ECR."
    return 0
  fi
  if err="$(aws ecr describe-images --repository-name "$ECR_REPO_PREFIX/$app" \
      --image-ids "imageTag=$version" --region "$AWS_REGION" 2>&1 >/dev/null)"; then
    ok "imagen $ECR_REPO_PREFIX/$app:$version existe en ECR"
  elif [[ "$err" == *ImageNotFound* ]]; then
    die "La imagen $ECR_REPO_PREFIX/$app:$version no existe en ECR. Revisa: app.sh tags $app"
  else
    warn "No pude verificar la imagen en ECR (¿falta ecr:DescribeImages?). Continúo."
  fi
}

require_app_vars() {
  require_vars ECR_REGISTRY ACM_CERT_ARN AWS_REGION
}

# render_app <app> <version> <directorio>
render_app() {
  local app="$1" version="$2" out="$3" f vcap slug
  vcap="$(upper "$app")_VERSION"
  # v1.0.5 -> v1-0-5 (apto para nombres de recursos de Kubernetes)
  slug="$(echo "$version" | tr 'A-Z' 'a-z' | tr -c 'a-z0-9\n' '-' | sed 's/^-*//; s/-*$//')"
  export "$vcap=$version" "${vcap}_SLUG=$slug"
  mkdir -p "$out"
  for f in "$K8S_DIR/$app"/*.yaml; do
    render_template "$f" "$out/$(basename "$f")" ECR_REGISTRY ACM_CERT_ARN "$vcap" "${vcap}_SLUG"
  done
}

# apply_list <directorio> <lista de manifiestos sin .yaml>
apply_list() {
  local dir="$1" name
  shift
  for name in $1; do
    [[ -f "$dir/$name.yaml" ]] || die "Falta el manifiesto $name.yaml"
    kubectl apply -f "$dir/$name.yaml"
  done
}

warn_unlisted() {
  local app="$1" lists="$2" f name
  for f in "$K8S_DIR/$app"/*.yaml; do
    name="$(basename "$f" .yaml)"
    [[ "$name" == "migration-job" ]] && continue
    case " $lists " in
      *" $name "*) ;;
      *) warn "$app/$name.yaml no está en la lista de aplicación y se ignora." ;;
    esac
  done
}

lists_for() {
  if [[ "$1" == "backend" ]]; then
    PRE="$BACKEND_PRE"; POST="$BACKEND_POST"
  else
    PRE="$FRONTEND_PRE"; POST="$FRONTEND_POST"
  fi
}

require_external_secrets_ready() {
  local out
  out="$(kubectl -n backend get externalsecret \
    -o jsonpath='{range .items[*]}{.metadata.name}{" "}{.status.conditions[?(@.type=="Ready")].status}{"\n"}{end}' 2>/dev/null || true)"
  [[ -n "$out" ]] || die "No hay ExternalSecrets en backend. Ejecuta: external-secrets.sh apply"
  if echo "$out" | grep -qv ' True$'; then
    echo "$out" >&2
    die "Hay ExternalSecrets que no están Ready. Revisa: external-secrets.sh status"
  fi
  ok "ExternalSecrets Ready"
}

run_migration() {
  local file="$1/migration-job.yaml" job i done_ok failed old
  [[ -f "$file" ]] || die "Falta migration-job.yaml"
  log "Migración (Prisma)"
  # Si ya existía un Job de esta misma versión, se recrea (los Jobs son inmutables)
  kubectl delete -f "$file" --ignore-not-found --wait >/dev/null
  job="$(kubectl apply -f "$file" -o name)"
  for i in $(seq 1 $((MIGRATION_TIMEOUT_S / 5))); do
    done_ok="$(kubectl -n backend get "$job" -o jsonpath='{.status.conditions[?(@.type=="Complete")].status}' 2>/dev/null || true)"
    failed="$(kubectl -n backend get "$job" -o jsonpath='{.status.conditions[?(@.type=="Failed")].status}' 2>/dev/null || true)"
    if [[ "$done_ok" == "True" ]]; then
      ok "migración completada ($job)"
      # Limpieza de Jobs de migración de versiones anteriores
      for old in $(kubectl -n backend get jobs -l app.kubernetes.io/name=backend-migration -o name); do
        [[ "$old" == "$job" ]] || kubectl -n backend delete "$old" --wait=false >/dev/null
      done
      return 0
    fi
    if [[ "$failed" == "True" ]]; then
      kubectl -n backend logs "$job" --tail=50 || true
      die "La migración falló. No se desplegó el código nuevo."
    fi
    sleep 5
  done
  kubectl -n backend logs "$job" --tail=50 || true
  die "La migración no terminó en ${MIGRATION_TIMEOUT_S}s."
}

# ------------------------------------------------------------------
# Comandos
# ------------------------------------------------------------------
cmd_render() {
  local app="${1:-}" version out
  validate_app "$app"
  require_app_vars
  version="$(resolve_version "$app" "${2:-}")"
  out="$(mktemp -d)"
  render_app "$app" "$version" "$out"
  echo "Manifiestos de $app $version en: $out"
}

cmd_deploy() {
  local app="${1:-}" version prev vkey pkey tmp ns
  validate_app "$app"
  require_app_vars
  version="$(resolve_version "$app" "${2:-}")"
  ns="$app"
  vkey="$(upper "$app")_VERSION"
  pkey="$(upper "$app")_VERSION_PREV"
  prev="$(state_get "$vkey")"

  check_image "$app" "$version"
  kubectl get ns "$ns" >/dev/null 2>&1 || die "No existe el namespace '$ns'. Ejecuta: bootstrap.sh namespaces"
  [[ "$app" != "backend" ]] || require_external_secrets_ready
  confirm_prod "desplegar $app $version (actual: ${prev:-ninguna})"

  tmp="$(mktemp -d)"
  trap 'rm -rf "$tmp"' EXIT
  render_app "$app" "$version" "$tmp"
  lists_for "$app"
  warn_unlisted "$app" "$PRE $POST"

  log "Configuración base de $app"
  apply_list "$tmp" "$PRE"

  if [[ "$app" == "backend" && "${SKIP_MIGRATION:-0}" != "1" ]]; then
    run_migration "$tmp"
  fi

  log "Despliegue de $app $version"
  apply_list "$tmp" "$POST"

  if [[ "$prev" != "$version" ]]; then
    [[ -z "$prev" ]] || state_set "$pkey" "$prev"
    state_set "$vkey" "$version"
  fi

  log "Esperando el rollout"
  kubectl -n "$ns" rollout status "deployment/$app" --timeout="$ROLLOUT_TIMEOUT" \
    || die "El rollout de $app no terminó. Revisa: status.sh pods $ns. Para volver: app.sh rollback $app"
  ok "$app $version desplegado"
}

cmd_rollback() {
  local app="${1:-}" prev
  validate_app "$app"
  prev="$(state_get "$(upper "$app")_VERSION_PREV")"
  [[ -n "$prev" ]] || die "No hay versión anterior guardada para $app."
  warn "El rollback cambia solo la imagen: no revierte la base de datos."
  SKIP_MIGRATION=1 cmd_deploy "$app" "$prev"
}

cmd_migrate() {
  local version tmp
  require_app_vars
  version="$(resolve_version backend "${1:-}")"
  check_image backend "$version"
  require_external_secrets_ready
  confirm_prod "ejecutar la migración con backend:$version"
  tmp="$(mktemp -d)"
  trap 'rm -rf "$tmp"' EXIT
  render_app backend "$version" "$tmp"
  run_migration "$tmp"
}

cmd_tags() {
  local app="${1:-}"
  validate_app "$app"
  require_cmd aws
  require_vars AWS_REGION
  aws ecr describe-images --repository-name "$ECR_REPO_PREFIX/$app" --region "$AWS_REGION" \
    --query 'sort_by(imageDetails,&imagePushedAt)[-10:].[imageTags[0],imagePushedAt]' --output table
}

cmd_versions() {
  local app image
  printf '%-10s %-14s %-14s %s\n' APP GUARDADA ANTERIOR "EN EL CLÚSTER"
  for app in backend frontend; do
    image="$(kubectl -n "$app" get deployment "$app" \
      -o jsonpath='{.spec.template.spec.containers[0].image}' 2>/dev/null || true)"
    printf '%-10s %-14s %-14s %s\n' "$app" \
      "$(state_get "$(upper "$app")_VERSION")" \
      "$(state_get "$(upper "$app")_VERSION_PREV")" \
      "${image:-<no desplegado>}"
  done
}

cmd_status() {
  local app
  for app in ${1:-backend frontend}; do
    validate_app "$app"
    log "$app"
    kubectl -n "$app" get deployment,pods,hpa,ingress 2>/dev/null || warn "namespace $app sin recursos"
    echo
  done
}

cmd_delete() {
  local app="${1:-}" tmp version
  validate_app "$app"
  require_app_vars
  version="$(state_get "$(upper "$app")_VERSION")"
  version="${version:-v0.0.0}"
  confirm_prod "ELIMINAR los recursos de $app (el ingress borra su ALB)"
  tmp="$(mktemp -d)"
  trap 'rm -rf "$tmp"' EXIT
  render_app "$app" "$version" "$tmp"
  if [[ "$app" == "backend" ]]; then
    kubectl -n backend delete jobs -l app.kubernetes.io/name=backend-migration --ignore-not-found
  fi
  kubectl delete -f "$tmp" --ignore-not-found
}

CMD="${1:-help}"
shift || true

# En kind no se despliegan backend ni frontend
if is_kind; then
  case "$CMD" in
    help|-h|--help|render) ;;
    *) warn "backend y frontend no se despliegan en $VOTIUM_ENV (kind). Se omite."; exit 0 ;;
  esac
fi

case "$CMD" in
  help|-h|--help) usage ;;
  deploy)   cmd_deploy "$@" ;;
  rollback) cmd_rollback "$@" ;;
  migrate)  cmd_migrate "$@" ;;
  tags)     cmd_tags "$@" ;;
  versions) cmd_versions ;;
  status)   cmd_status "$@" ;;
  render)   cmd_render "$@" ;;
  delete)   cmd_delete "$@" ;;
  *) echo "Comando desconocido: $CMD" >&2; echo >&2; usage >&2; exit 1 ;;
esac