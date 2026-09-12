#!/usr/bin/env bash
set -euo pipefail

ENV="${ENV:-development}"

echo "Bootstrapping Argo CD for environment: ${ENV}"

echo "==> Step 1/3: install Argo CD (namespace + CRDs + controller + server + config)"
echo "    kubernetes/argocd kustomization includes the official cluster-install base"
echo "    so this single command deploys Argo CD end-to-end."
kubectl apply -k kubernetes/argocd

echo "==> Waiting for the Argo CD CRDs to be established..."
kubectl wait --for=condition=established \
  crd/applications.argoproj.io crd/appprojects.argoproj.io --timeout=120s

echo "==> Step 2/3: apply AppProject + Applications (kinds definidos por los CRDs de Argo CD)"
echo "    Separado de Step 1: kubectl resuelve todos los kinds antes de aplicar,"
echo "    por lo que hay que esperar a que las CRDs existan primero."
kubectl apply -k kubernetes/argocd/apps

echo "==> Step 3/3: apply the root Application 'votium-argocd' (app-of-apps)"
kubectl apply -k kubernetes/argocd/bootstrap

echo "Bootstrap applied. Next: create the repository Secret with the SSH deploy key"
echo "  kubectl -n argocd create secret generic votium-infrastructure-repo \\"
echo "    --from-file=sshPrivateKey=./deploy-key \\"
echo "    --dry-run=client -o yaml | kubectl apply -f -"
echo "  kubectl -n argocd label secret votium-infrastructure-repo argocd.argoproj.io/secret-type=repository"
echo
echo "Then sync all Applications:"
echo "  make argo-sync"