#!/usr/bin/env bash
# Pruebas de carga con K6 (Job en el clúster).
# Uso: scripts/loadtest.sh <comando> [ronda]
source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

LT_DIR="$ROOT_DIR/load-testing"
NS_LT="${NS_LOADTEST:-loadtest}"
JOB_NAME="k6-load"
USED_FILE="${LOADTEST_USED_FILE:-$HOME/.votium/loadtest-used.txt}"
DIST_DIR="$LT_DIR/scripts/dist"

if is_kind; then OVL="kind"; else OVL="eks"; fi

usage() {
  cat <<'EOF'
Uso: loadtest.sh <comando> [ronda]

  build               Empaqueta los scripts de K6 en load-testing/scripts/dist (necesita Node; versiona el resultado)
  csv                 Genera load-testing/data/voters.csv (CSV_ROWS=4000) para cargarlo en la UI de administración
  setup               Aplica namespace, cuota y NetworkPolicies de loadtest
  check               Verifica requisitos antes de lanzar
  render <ronda>      Muestra los manifiestos del Job sin tocar el clúster
  run <ronda>         Lanza el Job, sigue los logs y da el veredicto
  status              Job, pods, cuota y nodos
  logs                Logs del último Job (FOLLOW=1 para seguirlos)
  clean               Borra el Job
  teardown            Borra el Job, la cuota, las políticas y el namespace
  nodegroup up|down   Imprime el comando para subir o bajar el node group (solo prod)
  forget              Olvida los rangos de votantes usados en este ambiente

ronda = 0 | 1 | 2 | custom (custom parte de los valores de la ronda 0)

Variables (todas opcionales; sobrescriben los valores de la ronda)
  ELECTION_ID    Obligatoria en prod (id de la elección de pruebas)
  START_INDEX, COUNT, PEAK_RATE, RAMP, HOLD, READERS
  K6_CPU_REQUEST, K6_CPU_LIMIT, K6_MEM_REQUEST, K6_MEM_LIMIT
  LT_BASE_URL    Cambia la URL objetivo (por defecto la del overlay)
  FORCE=1        Permite repetir un rango de votantes ya usado
  FOLLOW=0       En run, no sigue los logs
  YES=1          Omite la confirmación de prod

Ejemplos
  VOTIUM_ENV=dev  loadtest.sh run 0
  VOTIUM_ENV=prod ELECTION_ID=<uuid> loadtest.sh run 1
  PEAK_RATE=8 START_INDEX=3000 loadtest.sh run custom
EOF
}

need_cluster() {
  require_cmd kubectl
  check_context
}

is_int() { [[ "$1" =~ ^[0-9]+$ ]]; }
is_dur() { [[ "$1" =~ ^[0-9]+[smh]$ ]]; }

to_seconds() {
  local n="${1%[smh]}" u="${1: -1}"
  case "$u" in
    s) echo "$n" ;;
    m) echo $((n * 60)) ;;
    h) echo $((n * 3600)) ;;
  esac
}

# ------------------------------------------------------------------
# Parámetros de la ronda
# ------------------------------------------------------------------
resolve_params() {
  local r="$1" d_start d_count d_rate d_ramp d_hold d_readers
  local d_cpu_req d_cpu_lim d_mem_req d_mem_lim
  case "$r" in
    0|custom) d_start=0;    d_count=150;  d_rate=2;  d_ramp=20s; d_hold=40s;  d_readers=2
              d_cpu_req=2;  d_cpu_lim=4;  d_mem_req=1Gi; d_mem_lim=3Gi ;;
    1)        d_start=150;  d_count=900;  d_rate=5;  d_ramp=60s; d_hold=120s; d_readers=5
              d_cpu_req=5;  d_cpu_lim=7;  d_mem_req=3Gi; d_mem_lim=6Gi ;;
    2)        d_start=1050; d_count=2100; d_rate=10; d_ramp=60s; d_hold=120s; d_readers=10
              d_cpu_req=10; d_cpu_lim=14; d_mem_req=6Gi; d_mem_lim=10Gi ;;
    *) die "Ronda inválida: usa 0, 1, 2 o custom" ;;
  esac

  # En kind se mantienen los recursos base del Job (la cuota de dev es pequeña)
  if is_kind; then
    d_cpu_req=2; d_cpu_lim=4; d_mem_req=1Gi; d_mem_lim=3Gi
  fi

  ROUND="$r"
  START_INDEX="${START_INDEX:-$d_start}"
  COUNT="${COUNT:-$d_count}"
  PEAK_RATE="${PEAK_RATE:-$d_rate}"
  RAMP="${RAMP:-$d_ramp}"
  HOLD="${HOLD:-$d_hold}"
  READERS="${READERS:-$d_readers}"
  K6_CPU_REQUEST="${K6_CPU_REQUEST:-$d_cpu_req}"
  K6_CPU_LIMIT="${K6_CPU_LIMIT:-$d_cpu_lim}"
  K6_MEM_REQUEST="${K6_MEM_REQUEST:-$d_mem_req}"
  K6_MEM_LIMIT="${K6_MEM_LIMIT:-$d_mem_lim}"

  if is_kind; then
    ELECTION_ID="${ELECTION_ID:-eleccion-2026}"
  else
    require_vars ELECTION_ID
  fi
  END_INDEX=$((START_INDEX + COUNT - 1))
}

validate_params() {
  local v
  for v in START_INDEX COUNT PEAK_RATE READERS; do
    is_int "${!v}" || die "$v debe ser un entero (recibido: '${!v}')"
  done
  for v in RAMP HOLD; do
    is_dur "${!v}" || die "$v debe tener formato <número><s|m|h>, p. ej. 60s (recibido: '${!v}')"
  done
  [[ "$ELECTION_ID" =~ ^[A-Za-z0-9._-]+$ ]] || die "ELECTION_ID con caracteres no válidos"
  [[ "$K6_CPU_REQUEST" =~ ^[0-9]+m?$ && "$K6_CPU_LIMIT" =~ ^[0-9]+m?$ ]] || die "CPU inválida (usa 2 o 500m)"
  [[ "$K6_MEM_REQUEST" =~ ^[0-9]+(Mi|Gi)$ && "$K6_MEM_LIMIT" =~ ^[0-9]+(Mi|Gi)$ ]] || die "Memoria inválida (usa 512Mi o 3Gi)"
  [[ -z "${LT_BASE_URL:-}" || "$LT_BASE_URL" =~ ^https?://[A-Za-z0-9._:/-]+$ ]] || die "LT_BASE_URL inválida"

  # Votos estimados: rampa (triángulo) + meseta + bajada de 10 s, con 10 % de margen
  local ramp_s hold_s est
  ramp_s="$(to_seconds "$RAMP")"
  hold_s="$(to_seconds "$HOLD")"
  est=$(( PEAK_RATE * ramp_s / 2 + PEAK_RATE * hold_s + PEAK_RATE * 5 ))
  est=$(( est * 11 / 10 + 1 ))
  ESTIMATED_VOTES="$est"
  if [[ "$COUNT" -lt "$est" ]]; then
    die "COUNT=$COUNT no alcanza: la prueba consumiría unos $est votantes. Sube COUNT o baja PEAK_RATE/RAMP/HOLD."
  fi
}

print_params() {
  echo "Ronda:            $ROUND"
  echo "Ambiente:         $VOTIUM_ENV (overlay $OVL)"
  echo "Elección:         $ELECTION_ID"
  echo "Votantes:         índices $START_INDEX a $END_INDEX (COUNT=$COUNT, consumo estimado ~$ESTIMATED_VOTES)"
  echo "Carga:            $PEAK_RATE votantes/s | rampa $RAMP | meseta $HOLD | $READERS lectores de /results"
  echo "Recursos del Job: CPU $K6_CPU_REQUEST/$K6_CPU_LIMIT, memoria $K6_MEM_REQUEST/$K6_MEM_LIMIT"
}

# ------------------------------------------------------------------
# Registro de rangos de votantes usados
# ------------------------------------------------------------------
check_overlap() {
  [[ "${FORCE:-0}" == "1" ]] && return 0
  [[ -f "$USED_FILE" ]] || return 0
  local hit
  hit="$(awk -F'|' -v e="$VOTIUM_ENV" -v el="$ELECTION_ID" -v s="$START_INDEX" -v n="$END_INDEX" \
    '$1==e && $2==el && s<=$4+0 && $3+0<=n {print}' "$USED_FILE")"
  if [[ -n "$hit" ]]; then
    echo "$hit" >&2
    die "Esos votantes ya se usaron en esta elección (líneas arriba). Cambia START_INDEX, o usa FORCE=1 si reiniciaste el mock/elección, o 'loadtest.sh forget'."
  fi
}

record_used() {
  mkdir -p "$(dirname "$USED_FILE")"
  echo "$VOTIUM_ENV|$ELECTION_ID|$START_INDEX|$END_INDEX|$ROUND|$(date +%F_%T)" >> "$USED_FILE"
}

cmd_forget() {
  [[ -f "$USED_FILE" ]] || { ok "No hay registro."; return 0; }
  local tmp
  tmp="$(mktemp)"
  { grep -v "^$VOTIUM_ENV|" "$USED_FILE" || true; } > "$tmp"
  mv "$tmp" "$USED_FILE"
  ok "Registro de '$VOTIUM_ENV' borrado"
}

# ------------------------------------------------------------------
# Render del Job (overlay temporal apilado sobre el del ambiente)
# ------------------------------------------------------------------
TMP_OVERLAY=""
RENDERED=""
cleanup() {
  [[ -z "$TMP_OVERLAY" ]] || rm -rf "$TMP_OVERLAY"
  [[ -z "$RENDERED" ]] || rm -f "$RENDERED"
}
trap cleanup EXIT

LITERALS=""
lit() { LITERALS+="      - $1=$2"$'\n'; }

render_run() {
  TMP_OVERLAY="$LT_DIR/k8s/run/overlays/_tmp-$$"
  mkdir -p "$TMP_OVERLAY"
  LITERALS=""
  lit ELECTION_ID "$ELECTION_ID"
  lit START_INDEX "$START_INDEX"
  lit COUNT "$COUNT"
  lit PEAK_RATE "$PEAK_RATE"
  lit RAMP "$RAMP"
  lit HOLD "$HOLD"
  lit READERS "$READERS"
  lit VOTER_OFFSET 0
  [[ -z "${LT_BASE_URL:-}" ]] || lit BASE_URL "$LT_BASE_URL"
  local v
  for v in CODE_START EMAIL_DOMAIN PROGRAM_CODE; do
    if [[ -n "${!v:-}" ]]; then
      [[ "${!v}" =~ ^[A-Za-z0-9._-]+$ ]] || die "$v con caracteres no válidos"
      lit "$v" "${!v}"
    fi
  done

  {
    cat <<EOF
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization

resources:
  - ../$OVL

patches:
  - path: patch-resources.yaml

generatorOptions:
  disableNameSuffixHash: true

configMapGenerator:
  - name: k6-config
    behavior: merge
    literals:
EOF
    printf '%s' "$LITERALS"
  } > "$TMP_OVERLAY/kustomization.yaml"

  cat > "$TMP_OVERLAY/patch-resources.yaml" <<EOF
apiVersion: batch/v1
kind: Job
metadata:
  name: $JOB_NAME
spec:
  template:
    spec:
      containers:
        - name: k6
          resources:
            requests:
              cpu: "$K6_CPU_REQUEST"
              memory: $K6_MEM_REQUEST
            limits:
              cpu: "$K6_CPU_LIMIT"
              memory: $K6_MEM_LIMIT
EOF

  kubectl kustomize --load-restrictor=LoadRestrictionsNone "$TMP_OVERLAY"
}

# ------------------------------------------------------------------
# Comandos
# ------------------------------------------------------------------
cmd_build() {
  require_cmd node
  require_cmd npm
  cd "$LT_DIR/k6"
  if [[ ! -d node_modules ]]; then
    if [[ -f package-lock.json ]]; then npm ci --no-audit --no-fund; else npm install --no-audit --no-fund; fi
  fi
  npm run build
  ok "Bundles en $DIST_DIR"
  echo "El Bastion no tiene Node: versiona el resultado antes de hacer pull allí:"
  echo "  git add load-testing/scripts/dist && git commit -m 'build k6'"
}

cmd_csv() {
  require_cmd node
  cd "$LT_DIR/tools"
  COUNT="${CSV_ROWS:-4000}" node gen-csv.mjs
  echo "Súbelo desde la UI de administración. Los votantes se agregan al padrón de la elección de pruebas a mano."
}

cmd_setup() {
  need_cluster
  confirm_prod "aplicar namespace, cuota y NetworkPolicies de '$NS_LT'"
  kubectl apply -k "$LT_DIR/k8s/overlays/$OVL"
  echo
  kubectl -n "$NS_LT" get resourcequota,networkpolicy,serviceaccount
}

cmd_check() {
  need_cluster
  local fails=0 f n size
  fail() { echo "${C_RED}FAIL${C_RESET}  $*"; fails=$((fails + 1)); }

  log "Archivos empaquetados"
  size=0
  for f in load.js gen-voters.mjs; do
    if [[ -f "$DIST_DIR/$f" ]]; then
      ok "$f"
      size=$((size + $(wc -c < "$DIST_DIR/$f")))
    else
      fail "falta $DIST_DIR/$f (ejecuta 'loadtest.sh build' en tu Mac y versiona scripts/dist)"
    fi
  done
  if [[ "$size" -gt 900000 ]]; then
    fail "load.js + gen-voters.mjs pesan $size bytes: se acercan al límite de 1 MiB de un ConfigMap"
  fi

  log "Namespace y objetivo"
  if kubectl get ns "$NS_LT" >/dev/null 2>&1; then ok "namespace $NS_LT"; else fail "no existe el namespace $NS_LT (ejecuta 'loadtest.sh setup')"; fi
  if kubectl -n "$NS_LT" get serviceaccount k6-runner >/dev/null 2>&1; then ok "serviceaccount k6-runner"; else fail "falta el serviceaccount k6-runner (ejecuta 'loadtest.sh setup')"; fi

  if is_kind; then
    n="$(kubectl -n backend get deployment mock-backend -o jsonpath='{.status.readyReplicas}' 2>/dev/null || true)"
    if [[ -n "$n" && "$n" -ge 1 ]]; then
      ok "mock-backend listo"
    else
      fail "mock-backend no está listo (kubectl scale deployment mock-backend -n backend --replicas=1; un pod nuevo parte con estado limpio)"
    fi
  else
    n="$(kubectl -n backend get endpoints backend -o jsonpath='{.subsets[*].addresses[*].ip}' 2>/dev/null || true)"
    if [[ -n "$n" ]]; then ok "Service backend con endpoints"; else fail "el Service backend no tiene endpoints (¿backend desplegado?)"; fi

    n="$(kubectl get nodes -l workload=loadtest --no-headers 2>/dev/null | awk '$2=="Ready"' | wc -l | tr -d ' ')"
    if [[ "$n" -ge 1 ]]; then
      ok "$n nodo(s) loadtest Ready"
    else
      fail "no hay nodos loadtest Ready: el Job quedaría Pending (ejecuta 'loadtest.sh nodegroup up')"
    fi
  fi

  if kubectl -n "$NS_LT" get job "$JOB_NAME" >/dev/null 2>&1; then
    warn "Existe un Job $JOB_NAME anterior: 'run' lo reemplazará."
  fi

  [[ "$fails" -eq 0 ]] || die "$fails comprobación(es) fallaron"
  ok "Todo listo"
}

cmd_render() {
  require_cmd kubectl
  resolve_params "${1:-0}"
  validate_params
  render_run
}

wait_for_pod() {
  local i
  for i in $(seq 1 30); do
    [[ -z "$(kubectl -n "$NS_LT" get pod -l "job-name=$JOB_NAME" --no-headers 2>/dev/null)" ]] || return 0
    sleep 2
  done
  die "El Job no creó ningún pod. Revisa: kubectl -n $NS_LT describe job $JOB_NAME"
}

follow_k6_logs() {
  local i
  for i in $(seq 1 30); do
    if kubectl -n "$NS_LT" logs -f "job/$JOB_NAME" -c k6; then
      return 0
    fi
    sleep 2
  done
  warn "No pude leer los logs de K6. Revisa: loadtest.sh status"
}

job_verdict() {
  local i c f code reason
  for i in $(seq 1 30); do
    c="$(kubectl -n "$NS_LT" get job "$JOB_NAME" -o jsonpath='{.status.conditions[?(@.type=="Complete")].status}' 2>/dev/null || true)"
    f="$(kubectl -n "$NS_LT" get job "$JOB_NAME" -o jsonpath='{.status.conditions[?(@.type=="Failed")].status}' 2>/dev/null || true)"
    [[ "$c" == "True" || "$f" == "True" ]] && break
    sleep 2
  done
  echo
  if [[ "$c" == "True" ]]; then
    ok "PRUEBA SUPERADA: todos los thresholds en verde."
    return 0
  fi
  code="$(kubectl -n "$NS_LT" get pod -l "job-name=$JOB_NAME" -o jsonpath='{.items[0].status.containerStatuses[?(@.name=="k6")].state.terminated.exitCode}' 2>/dev/null || true)"
  reason="$(kubectl -n "$NS_LT" get pod -l "job-name=$JOB_NAME" -o jsonpath='{.items[0].status.containerStatuses[?(@.name=="k6")].state.terminated.reason}' 2>/dev/null || true)"
  if [[ "$code" == "99" ]]; then
    echo "${C_YELLOW}PRUEBA NO SUPERADA${C_RESET}: K6 terminó con thresholds cruzados (código 99). Es un resultado de la prueba, no un fallo de despliegue."
    echo "Mira cuáles en el resumen de arriba; si es dropped_iterations, el generador no sostuvo la tasa."
  elif [[ "$reason" == "OOMKilled" ]]; then
    echo "${C_RED}FALLO${C_RESET}: K6 murió por memoria (OOMKilled). Sube K6_MEM_LIMIT o baja PEAK_RATE."
  else
    echo "${C_RED}FALLO${C_RESET}: el Job no completó (código '${code:-?}', motivo '${reason:-?}'). Revisa: loadtest.sh logs"
  fi
  return 1
}

cmd_run() {
  need_cluster
  resolve_params "${1:-0}"
  validate_params
  print_params
  echo
  check_overlap
  cmd_check
  echo

  confirm_prod "lanzar la ronda $ROUND contra la elección $ELECTION_ID (cada voto se escribe en el ledger)"

  RENDERED="$(mktemp)"
  render_run > "$RENDERED"

  kubectl -n "$NS_LT" delete job "$JOB_NAME" --ignore-not-found --wait >/dev/null
  kubectl apply -f "$RENDERED"
  record_used

  local timeout=180
  is_prod && timeout=600
  wait_for_pod
  log "Esperando al initContainer (genera los votantes; en prod incluye el arranque del nodo y la descarga de imágenes)"
  if ! kubectl -n "$NS_LT" wait --for=condition=Initialized pod -l "job-name=$JOB_NAME" --timeout="${timeout}s"; then
    kubectl -n "$NS_LT" get events --sort-by=.lastTimestamp | tail -n 15
    die "El pod no inicializó. Revisa los eventos de arriba (nodo, imagen, cuota o gen-voters)."
  fi
  kubectl -n "$NS_LT" logs "job/$JOB_NAME" -c gen-voters --tail=3 || true
  echo

  if [[ "${FOLLOW:-1}" == "0" ]]; then
    ok "Job lanzado. Sigue con: loadtest.sh logs"
    return 0
  fi
  follow_k6_logs
  job_verdict
}

cmd_status() {
  need_cluster
  log "Job y pods"
  kubectl -n "$NS_LT" get job,pods -o wide 2>/dev/null || warn "namespace $NS_LT sin recursos"
  echo
  log "Cuota"
  kubectl -n "$NS_LT" get resourcequota 2>/dev/null || true
  if is_prod; then
    echo
    log "Nodos loadtest"
    kubectl get nodes -l workload=loadtest 2>/dev/null || true
  fi
}

cmd_logs() {
  need_cluster
  log "gen-voters"
  kubectl -n "$NS_LT" logs "job/$JOB_NAME" -c gen-voters || true
  echo
  log "k6"
  if [[ "${FOLLOW:-0}" == "1" ]]; then
    kubectl -n "$NS_LT" logs -f "job/$JOB_NAME" -c k6
  else
    kubectl -n "$NS_LT" logs "job/$JOB_NAME" -c k6
  fi
}

cmd_clean() {
  need_cluster
  kubectl -n "$NS_LT" delete job "$JOB_NAME" --ignore-not-found
  ok "Job eliminado (se borra solo 1 h después de terminar: guarda los logs antes si los necesitas)"
}

cmd_teardown() {
  need_cluster
  confirm_prod "eliminar el Job, la cuota, las políticas y el namespace '$NS_LT'"
  kubectl -n "$NS_LT" delete job "$JOB_NAME" --ignore-not-found || true
  kubectl delete -k "$LT_DIR/k8s/overlays/$OVL" --ignore-not-found
  ok "loadtest eliminado"
  is_prod && echo "Recuerda bajar el node group: loadtest.sh nodegroup down"
  return 0
}

cmd_nodegroup() {
  is_prod || die "El node group loadtest solo existe en prod."
  require_vars CLUSTER_NAME AWS_REGION
  local action="${1:-}" size ng="${CLUSTER_NAME}-loadtest"
  case "$action" in
    up)   size="${2:-1}" ;;
    down) size=0 ;;
    *)    die "Uso: loadtest.sh nodegroup up [1|2] | down" ;;
  esac
  [[ "$size" =~ ^[0-2]$ ]] || die "El máximo del grupo es 2 nodos."
  echo "Ejecuta esto donde tengas credenciales con eks:UpdateNodegroupConfig"
  echo "(tu PC; el Bastion probablemente no las tiene):"
  echo
  echo "  aws eks update-nodegroup-config --cluster-name $CLUSTER_NAME --nodegroup-name $ng \\"
  echo "    --scaling-config minSize=0,maxSize=2,desiredSize=$size --region $AWS_REGION"
  echo
  echo "Estado del grupo:"
  echo "  aws eks describe-nodegroup --cluster-name $CLUSTER_NAME --nodegroup-name $ng --region $AWS_REGION --query nodegroup.status"
  echo
  echo "Desde el Bastion, cuando el nodo esté Ready: loadtest.sh status"
  echo "Terraform ignora los cambios de desired_size, así que este ajuste no se revierte solo."
}

CMD="${1:-help}"
shift || true

case "$CMD" in
  help|-h|--help) usage ;;
  build)     cmd_build ;;
  csv)       cmd_csv ;;
  setup)     cmd_setup ;;
  check)     cmd_check ;;
  render)    cmd_render "$@" ;;
  run)       cmd_run "$@" ;;
  status)    cmd_status ;;
  logs)      cmd_logs ;;
  clean)     cmd_clean ;;
  teardown)  cmd_teardown ;;
  nodegroup) cmd_nodegroup "$@" ;;
  forget)    cmd_forget ;;
  *) echo "Comando desconocido: $CMD" >&2; echo >&2; usage >&2; exit 1 ;;
esac