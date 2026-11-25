#!/usr/bin/env bash
# Uso (desde el bastión, tras `eks-login` y `sync-cluster-env`):
#   ./scripts/cluster-bootstrap.sh [all|namespaces|storage|lbc|cert-manager|traefik|monitoring]
#   ./scripts/cluster-bootstrap.sh monitoring-delete   # ANTES de terraform destroy
#   ./scripts/cluster-bootstrap.sh grafana             # port-forward a localhost:3000
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
K8S="$ROOT/kubernetes"
ENV_FILE="${CLUSTER_ENV_FILE:-$HOME/cluster.env}"

[[ -f "$ENV_FILE" ]] || { echo "Falta $ENV_FILE. Ejecuta: sync-cluster-env"; exit 1; }
set -a; source "$ENV_FILE"; set +a
source "$K8S/helm/versions.env"

version_flag() { if [[ -n "${1:-}" ]]; then echo "--version $1"; fi; }

step_namespaces() {
  kubectl apply -f "$K8S/namespaces/namespaces.yaml"
}

step_storage() {
  envsubst '${KMS_KEY_ARN}' < "$K8S/storage/storageclass.yaml" | kubectl apply -f -
  if kubectl get storageclass gp2 >/dev/null 2>&1; then
    kubectl patch storageclass gp2 \
      -p '{"metadata":{"annotations":{"storageclass.kubernetes.io/is-default-class":"false"}}}'
  fi
  kubectl get storageclass
}

step_lbc() {
  helm repo add eks https://aws.github.io/eks-charts --force-update >/dev/null
  helm repo update eks >/dev/null
  envsubst '${CLUSTER_NAME} ${AWS_REGION} ${VPC_ID}' \
    < "$K8S/helm/aws-load-balancer-controller/values.yaml" > /tmp/lbc-values.yaml
  helm upgrade --install aws-load-balancer-controller eks/aws-load-balancer-controller \
    --namespace kube-system $(version_flag "$LBC_CHART_VERSION") \
    --values /tmp/lbc-values.yaml --wait --timeout 5m
  # Sin el webhook listo, el Service de Traefik falla con "mservice.elbv2.k8s.aws"
  kubectl -n kube-system rollout status deployment/aws-load-balancer-controller --timeout=180s
}

step_cert_manager() {
  helm repo add jetstack https://charts.jetstack.io --force-update >/dev/null
  helm repo update jetstack >/dev/null
  helm upgrade --install cert-manager jetstack/cert-manager \
    --namespace cert-manager --create-namespace \
    --version "$CERT_MANAGER_VERSION" \
    --values "$K8S/helm/cert-manager/values.yaml" --wait --timeout 5m
  kubectl -n cert-manager rollout status deployment/cert-manager-webhook --timeout=180s
  kubectl apply -f "$K8S/helm/cert-manager/cluster-issuers.yaml"
  kubectl -n cert-manager wait --for=condition=Ready certificate/votium-internal-ca --timeout=120s
  kubectl wait --for=condition=Ready clusterissuer/votium-ca --timeout=120s
}

step_traefik() {
  helm repo add traefik https://traefik.github.io/charts --force-update >/dev/null
  helm repo update traefik >/dev/null
  envsubst '${NLB_NAME} ${NLB_SECURITY_GROUP_ID}' \
    < "$K8S/helm/traefik/values-eks.yaml" > /tmp/traefik-values.yaml
  helm upgrade --install traefik traefik/traefik \
    --namespace traefik $(version_flag "$TRAEFIK_CHART_VERSION") \
    --values /tmp/traefik-values.yaml --wait --timeout 10m
  kubectl -n traefik get svc traefik
}

# Contraseña de Grafana: GRAFANA_ADMIN_PASSWORD si está definida; si no, se
# genera una al azar la primera vez y se conserva en las siguientes ejecuciones.
ensure_grafana_secret() {
  if [[ -z "${GRAFANA_ADMIN_PASSWORD:-}" ]] && kubectl -n monitoring get secret grafana-admin >/dev/null 2>&1; then
    return
  fi
  local pass="${GRAFANA_ADMIN_PASSWORD:-$(head -c 24 /dev/urandom | base64 | tr -d '/+=')}"
  kubectl -n monitoring create secret generic grafana-admin \
    --from-literal=admin-user=admin --from-literal=admin-password="$pass" \
    --dry-run=client -o yaml | kubectl apply -f -
}

step_monitoring() {
  helm repo add prometheus-community https://prometheus-community.github.io/helm-charts --force-update >/dev/null
  helm repo update prometheus-community >/dev/null
  kubectl apply -f "$K8S/namespaces/namespaces.yaml"
  kubectl get storageclass gp3 >/dev/null || { echo "Falta la StorageClass gp3. Ejecuta: $0 storage"; exit 1; }
  ensure_grafana_secret
  helm upgrade --install monitoring prometheus-community/kube-prometheus-stack \
    --namespace monitoring $(version_flag "$KPS_CHART_VERSION") \
    --values "$K8S/helm/kube-prometheus-stack/values.yaml" --wait --timeout 10m
  kubectl -n monitoring get pods,pvc
}

# gp3 tiene reclaimPolicy Retain: sin esto el volumen EBS de Prometheus queda
# huérfano (y cobrando) tras el destroy. Los CRDs del operador se quedan.
step_monitoring_delete() {
  helm uninstall monitoring --namespace monitoring --wait 2>/dev/null || true
  local pvs
  pvs=$(kubectl get pv -o jsonpath='{range .items[?(@.spec.claimRef.namespace=="monitoring")]}{.metadata.name}{"\n"}{end}')
  for pv in $pvs; do
    kubectl patch pv "$pv" -p '{"spec":{"persistentVolumeReclaimPolicy":"Delete"}}'
  done
  kubectl -n monitoring delete pvc --all --wait
  for pv in $pvs; do
    kubectl wait --for=delete "pv/$pv" --timeout=180s || true
  done
  kubectl delete namespace monitoring --ignore-not-found
}

step_grafana() {
  echo "Usuario: admin"
  echo "Contraseña: $(kubectl -n monitoring get secret grafana-admin -o jsonpath='{.data.admin-password}' | base64 -d)"
  echo "Grafana en http://localhost:3000 (Ctrl+C para cerrar)"
  kubectl -n monitoring port-forward svc/monitoring-grafana 3000:80
}

case "${1:-all}" in
  namespaces)   step_namespaces ;;
  storage)      step_storage ;;
  lbc)          step_lbc ;;
  cert-manager) step_cert_manager ;;
  traefik)      step_traefik ;;
  monitoring)   step_monitoring ;;
  monitoring-delete) step_monitoring_delete; exit 0 ;;
  grafana)      step_grafana; exit 0 ;;
  all)          step_namespaces; step_storage; step_lbc; step_cert_manager; step_traefik; step_monitoring ;;
  *) echo "Uso: $0 {all|namespaces|storage|lbc|cert-manager|traefik|monitoring|monitoring-delete|grafana}"; exit 1 ;;
esac

echo; helm list -A   # anota aquí las versiones usadas y fíjalas en versions.env