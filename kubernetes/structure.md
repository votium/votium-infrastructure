# Kubernetes — estructura

Directorio responsable de todos los recursos Kubernetes de Votium.
Organización por componente (con manifiestos planos) + directorios transversales
para recursos namespace-scoped o cross-cutting.

```text
kubernetes/
├── namespaces/                # Manifiestos de namespaces
├── network-policies/          # NetworkPolicies (un archivo por namespace)
├── resource-quotas/           # ResourceQuota (un archivo por namespace)
├── limit-ranges/              # LimitRange (un archivo por namespace)
├── rbac/                      # ServiceAccounts y RBAC
├── ingress/                   # Componentes de comunicación de entrada (reservado)
├── frontend/                  # Componentes del frontend (reservado)
├── backend/                   # Componentes del backend (reservado)
├── database/                  # PostgreSQL: StatefulSet + Service headless
└── hyperledger-fabric/        # Red Hyperledger Fabric (reservado)
```

Convención de labels en todos los recursos: `app.kubernetes.io/name`,
`app.kubernetes.io/part-of`, `app.kubernetes.io/component`,
`app.kubernetes.io/managed-by` y `app.kubernetes.io/environment`.
