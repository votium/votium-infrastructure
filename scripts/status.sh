#!/usr/bin/env bash
# Consultas rápidas del clúster del ambiente activo.
# Uso: scripts/status.sh <comando> [namespace]
#      scripts/status.sh logs <deployment|pod> <namespace>
# El namespace también se puede pasar con la variable NS.
source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

require_cmd kubectl
check_context

usage() {
  cat <<'EOF'
Uso: status.sh <comando> [namespace]

Resumen
  summary            Nodos, pods con problemas y deployments (por defecto)
  nodes              Nodos con arquitectura y tipo de instancia
  top                Consumo de CPU/memoria (requiere metrics-server)
  ns                 Namespaces

Recursos (sin namespace = todos)
  pods               Pods con nodo e IP
  bad                Pods que no están Running ni Completed
  restarts           Pods con su número de reinicios
  deploy             Deployments
  svc                Services
  ing                Ingress
  hpa                HorizontalPodAutoscalers
  jobs               Jobs
  pvc                PersistentVolumeClaims
  pv                 PersistentVolumes
  sc                 StorageClasses
  cm                 ConfigMaps
  secrets            Secrets (solo nombres y tipo, nunca valores)
  sa                 ServiceAccounts
  netpol             NetworkPolicies
  images             Imágenes que corre cada pod
  events             Últimos 30 eventos (WARN=1 para solo Warning)

Pods
  logs <nombre> <ns>       Logs de un deployment o pod (TAIL=100, FOLLOW=1)
  describe <tipo> <nombre> <ns>   Describe un recurso (ej.: describe pod mi-pod backend)

Ejemplos
  status.sh pods backend
  NS=fabric status.sh pods
  FOLLOW=1 status.sh logs backend backend
  VOTIUM_ENV=prod status.sh summary
EOF
}

CMD="${1:-summary}"
shift || true

# Argumentos de namespace para los comandos de recursos
set_ns() {
  local ns="${1:-${NS:-}}"
  if [[ -n "$ns" ]]; then
    NS_ARGS=(-n "$ns")
  else
    NS_ARGS=(-A)
  fi
}

get() {
  local resource="$1"
  shift
  kubectl get "$resource" "${NS_ARGS[@]}" "$@"
}

cmd_nodes() {
  kubectl get nodes -o wide -L kubernetes.io/arch,node.kubernetes.io/instance-type
}

cmd_bad() {
  local out
  out="$(kubectl get pods "${NS_ARGS[@]}" --no-headers \
    --field-selector=status.phase!=Running,status.phase!=Succeeded 2>/dev/null || true)"
  if [[ -z "$out" ]]; then
    ok "No hay pods en estado distinto de Running/Completed"
  else
    kubectl get pods "${NS_ARGS[@]}" --field-selector=status.phase!=Running,status.phase!=Succeeded
  fi
  echo
  log "Pods Running pero no Ready (ej.: 2/3)"
  kubectl get pods "${NS_ARGS[@]}" --no-headers --field-selector=status.phase=Running \
    | awk '{split($2, r, "/"); if (r[1] != r[2]) print}' || true
}

cmd_top() {
  if ! kubectl top nodes 2>/dev/null; then
    warn "metrics-server no responde (en kind no viene instalado)."
    return 0
  fi
  echo
  kubectl top pods "${NS_ARGS[@]}" --sort-by=cpu | head -n 21
}

cmd_events() {
  if [[ "${WARN:-0}" == "1" ]]; then
    kubectl get events "${NS_ARGS[@]}" --field-selector=type=Warning --sort-by=.lastTimestamp | tail -n 30
  else
    kubectl get events "${NS_ARGS[@]}" --sort-by=.lastTimestamp | tail -n 30
  fi
}

cmd_images() {
  kubectl get pods "${NS_ARGS[@]}" \
    -o custom-columns='NS:.metadata.namespace,POD:.metadata.name,IMAGES:.spec.containers[*].image'
}

cmd_restarts() {
  kubectl get pods "${NS_ARGS[@]}" \
    -o custom-columns='NS:.metadata.namespace,POD:.metadata.name,FASE:.status.phase,REINICIOS:.status.containerStatuses[*].restartCount'
}

cmd_logs() {
  local name="${1:-}" ns="${2:-${NS:-}}" target
  [[ -n "$name" ]] || die "Uso: status.sh logs <deployment|pod> <namespace>"
  [[ -n "$ns" ]] || die "Indica el namespace: status.sh logs $name <namespace>"

  if kubectl get deployment "$name" -n "$ns" >/dev/null 2>&1; then
    target="deploy/$name"
  else
    target="pod/$name"
  fi

  local args=(--tail="${TAIL:-100}" --all-containers --prefix)
  if [[ "${FOLLOW:-0}" == "1" ]]; then
    args+=(-f)
  fi
  kubectl logs -n "$ns" "$target" "${args[@]}"
}

cmd_describe() {
  local kind="${1:-}" name="${2:-}" ns="${3:-${NS:-}}"
  [[ -n "$kind" && -n "$name" ]] || die "Uso: status.sh describe <tipo> <nombre> <namespace>"
  if [[ -n "$ns" ]]; then
    kubectl describe "$kind" "$name" -n "$ns"
  else
    kubectl describe "$kind" "$name"
  fi
}

cmd_summary() {
  log "Ambiente: $VOTIUM_ENV | contexto: $(kubectl config current-context)"
  echo
  log "Nodos"
  cmd_nodes
  echo
  log "Pods con problemas"
  cmd_bad
  echo
  log "Deployments"
  get deployments
}

case "$CMD" in
  help|-h|--help) usage ;;
  logs)           cmd_logs "$@" ;;
  describe)       cmd_describe "$@" ;;
  nodes)          cmd_nodes ;;
  ns)             kubectl get namespaces ;;
  pv)             kubectl get pv ;;
  sc)             kubectl get storageclass ;;
  summary|bad|top|events|images|restarts|pods|deploy|svc|ing|hpa|jobs|pvc|cm|secrets|sa|netpol)
    set_ns "${1:-}"
    case "$CMD" in
      summary)  cmd_summary ;;
      bad)      cmd_bad ;;
      top)      cmd_top ;;
      events)   cmd_events ;;
      images)   cmd_images ;;
      restarts) cmd_restarts ;;
      pods)     get pods -o wide ;;
      deploy)   get deployments ;;
      svc)      get services ;;
      ing)      get ingress ;;
      hpa)      get hpa ;;
      jobs)     get jobs ;;
      pvc)      get pvc ;;
      cm)       get configmaps ;;
      secrets)  get secrets ;;
      sa)       get serviceaccounts ;;
      netpol)   get networkpolicy ;;
    esac
    ;;
  *)
    echo "Comando desconocido: $CMD" >&2
    echo >&2
    usage >&2
    exit 1
    ;;
esac