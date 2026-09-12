# Kubernetes — estructura

Directorio responsable de todos los recursos Kubernetes de Votium, gestionado por
**GitOps con Argo CD** (app-of-apps). Los recursos transversales (namespaces,
policies, quotas, limit-ranges, rbac) son invariantes entre entornos y se aplican
como `Directory` (manifiestos planos). Los componentes con imagen usan
Kustomize `base` + `overlays/` por entorno.

```text
kubernetes/
├── namespaces/                # Manifiestos de namespaces (Directory)
├── network-policies/          # NetworkPolicies, un archivo por namespace (Directory)
├── resource-quotas/           # ResourceQuota, un archivo por namespace (Directory)
├── limit-ranges/              # LimitRange, un archivo por namespace (Directory)
├── rbac/                      # ServiceAccounts y RBAC (Directory)
├── argocd/                    # Argo CD app-of-app-s: namespace, ConfigMaps, AppProject,
│                              #   Applications (votium-base/-backend/-database), bootstrap
├── ingress/                   # Componentes de comunicación de entrada (reservado)
├── frontend/                  # Componentes del frontend (reservado)
├── backend/                   # Backend: Kustomize base + overlays development/production
│   ├── base/                  #   deployment.yaml, service.yaml, kustomization.yaml
│   └── overlays/<env>/        #   kustomization (imagen ECR `votium-{env}-backend`)
├── database/                  # PostgreSQL: Kustomize base + overlays development/production
│   ├── base/                  #   StatefulSet + Service headless + StorageClass
│   └── overlays/<env>/        #   kustomization (imagen ECR `votium-{env}-postgres`)
└── hyperledger-fabric/        # Red Hyperledger Fabric (reservado)
```

Convención de labels en todos los recursos: `app.kubernetes.io/name`,
`app.kubernetes.io/part-of`, `app.kubernetes.io/component`,
`app.kubernetes.io/managed-by` y `app.kubernetes.io/environment`.

> Los recursos transversales se aplican vía la Application `votium-base` (Directory).
> El backend y PostgreSQL se despliegan vía sus Applications Kustomize. La propia
> instalación de Argo CD se gestiona a sí-misma (app-of-apps): el bootstrap inicial
> (`kubernetes/argocd/bootstrap`) solo crea el namespace `argocd` y la Application raíz.
> Los `k8s-apply`/`k8s-delete` mutadores quedan deprecados para estos recursos (ver Makefile).